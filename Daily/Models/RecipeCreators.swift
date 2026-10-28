import Foundation

/// Where an imported recipe came from.
enum CreatorPlatform: String, CaseIterable, Identifiable {
    case instagram, tiktok, youtube, web
    var id: String { rawValue }

    var title: String {
        switch self {
        case .instagram: return "Instagram"
        case .tiktok: return "TikTok"
        case .youtube: return "YouTube"
        case .web: return "Website"
        }
    }

    var symbol: String {
        switch self {
        case .instagram: return "camera"
        case .tiktok: return "music.note"
        case .youtube: return "play.rectangle"
        case .web: return "globe"
        }
    }

    static func from(url: URL) -> CreatorPlatform {
        let host = (url.host ?? "").lowercased()
        if host.hasSuffix("instagram.com") || host == "instagr.am" { return .instagram }
        if host.hasSuffix("tiktok.com") { return .tiktok }
        if host.hasSuffix("youtube.com") || host == "youtu.be" { return .youtube }
        return .web
    }
}

/// Who made a recipe: shown as a credit on the recipe and used to group recipes into creator pages.
struct RecipeCredit: Equatable, Hashable {
    var name: String
    /// Without the "@" (or the site's host for a website).
    var handle: String
    var platform: CreatorPlatform

    var isEmpty: Bool { name.isEmpty && handle.isEmpty }

    /// "@handle", or the name, or the site.
    var display: String {
        if !handle.isEmpty { return platform == .web ? handle : "@" + handle }
        return name
    }

    /// Groups recipes by creator: the same handle on the same platform (or the same name if there's no handle).
    var key: String {
        handle.isEmpty ? "name:" + name.lowercased() : platform.rawValue + ":" + handle.lowercased()
    }

    var profileURL: URL? {
        guard !handle.isEmpty else { return nil }
        switch platform {
        case .instagram: return URL(string: "https://www.instagram.com/\(handle)/")
        case .tiktok: return URL(string: "https://www.tiktok.com/@\(handle)")
        case .youtube: return URL(string: "https://www.youtube.com/@\(handle)")
        case .web: return URL(string: "https://\(handle)")
        }
    }

    /// Initials for the avatar circle.
    var initials: String {
        let source = name.isEmpty ? handle : name
        let words = source.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(2)
        let letters = words.compactMap(\.first).map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "?" : letters
    }
}

enum RecipeCredits {
    /// Cleans "@Some.Handle " → "some.handle"-style input (keeps case for display).
    static func cleanHandle(_ raw: String) -> String {
        var h = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while h.hasPrefix("@") { h.removeFirst() }
        if let url = URL(string: h), url.host != nil, let fromURL = handle(in: url) { return fromURL }
        return h.components(separatedBy: .whitespaces).first ?? h
    }

    /// The account in a link, when the link says (TikTok and YouTube links usually do; Instagram reel links don't).
    static func handle(in url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        switch CreatorPlatform.from(url: url) {
        case .tiktok, .youtube:
            return parts.first(where: { $0.hasPrefix("@") && $0.count > 1 }).map { String($0.dropFirst()) }
        case .instagram:
            // instagram.com/<user>/ or instagram.com/<user>/reel/<id>/
            guard let first = parts.first,
                  !["p", "reel", "reels", "tv", "stories", "explore", "accounts"].contains(first.lowercased()) else { return nil }
            return first
        case .web:
            guard var host = url.host?.lowercased() else { return nil }
            if host.hasPrefix("www.") { host.removeFirst(4) }
            return host
        }
    }

    /// The account in an Instagram preview description: "1,234 likes, 5 comments - handle on June 1, 2025: …".
    static func handle(inPreview text: String) -> String? {
        let pattern = "(?:comments?|likes?)\\s+-\\s+([A-Za-z0-9._]{2,30})\\s+on\\s"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    /// The best credit we can find from the link, the account the page names and the AI's read of the caption.
    static func credit(link: String, pageHandle: String?, aiCreator: String?) -> RecipeCredit? {
        let url = URL(string: link.trimmingCharacters(in: .whitespaces))
        let ai = (aiCreator ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Pasted captions with no link are almost always from Instagram.
        let platform = url.map(CreatorPlatform.from(url:)) ?? (ai.hasPrefix("@") ? .instagram : .web)
        var handle = url.flatMap(handle(in:)) ?? pageHandle ?? ""
        var name = ""
        if ai.hasPrefix("@") {
            if handle.isEmpty || platform == .web { handle = cleanHandle(ai) }
        } else if !ai.isEmpty {
            name = ai
        }
        if url == nil && handle.isEmpty && name.isEmpty { return nil }
        let credit = RecipeCredit(name: name, handle: handle, platform: platform)
        return credit.isEmpty ? nil : credit
    }
}

/// One creator and the recipes you've saved from them.
struct CreatorGroup: Identifiable {
    var credit: RecipeCredit
    var recipes: [Recipe]
    var id: String { credit.key }
}

extension Recipe {
    var credit: RecipeCredit? {
        get {
            let c = RecipeCredit(name: creatorName, handle: creatorHandle,
                                 platform: CreatorPlatform(rawValue: creatorPlatform) ?? .web)
            return c.isEmpty ? nil : c
        }
        set {
            creatorName = newValue?.name ?? ""
            creatorHandle = newValue?.handle ?? ""
            creatorPlatform = newValue?.platform.rawValue ?? ""
        }
    }
}

enum Creators {
    /// Creators with the most recipes first (then by name). Recipes without a credit are left out.
    static func groups(_ recipes: [Recipe]) -> [CreatorGroup] {
        var order: [String] = []
        var map: [String: CreatorGroup] = [:]
        for recipe in recipes {
            guard let credit = recipe.credit else { continue }
            if var group = map[credit.key] {
                group.recipes.append(recipe)
                // Keep the fullest version of the credit (a name and a handle beat either alone).
                if group.credit.name.isEmpty && !credit.name.isEmpty { group.credit.name = credit.name }
                map[credit.key] = group
            } else {
                order.append(credit.key)
                map[credit.key] = CreatorGroup(credit: credit, recipes: [recipe])
            }
        }
        return order.compactMap { map[$0] }.sorted {
            $0.recipes.count == $1.recipes.count
                ? $0.credit.display.lowercased() < $1.credit.display.lowercased()
                : $0.recipes.count > $1.recipes.count
        }
    }

    /// Other recipes by the same creator.
    static func others(of recipe: Recipe, in all: [Recipe]) -> [Recipe] {
        guard let key = recipe.credit?.key else { return [] }
        return all.filter { $0.credit?.key == key && $0.persistentModelID != recipe.persistentModelID }
    }

    /// "Recipe by @handle (Instagram)" for shared text.
    static func creditLine(_ credit: RecipeCredit) -> String {
        var line = "Recipe by " + credit.display
        if !credit.name.isEmpty && !credit.handle.isEmpty && credit.platform != .web { line = "Recipe by \(credit.name) (@\(credit.handle))" }
        if credit.platform != .web { line += " on " + credit.platform.title }
        return line
    }

    /// A short thank-you to send the creator.
    static func thanks(credit: RecipeCredit, recipeNames: [String]) -> String {
        let who = credit.handle.isEmpty || credit.platform == .web ? (credit.name.isEmpty ? credit.display : credit.name) : "@" + credit.handle
        let names = recipeNames.prefix(3)
        var dishes = names.joined(separator: ", ")
        if recipeNames.count > 3 { dishes += " and \(recipeNames.count - 3) more" }
        let count = recipeNames.count
        return "Hi \(who)! I've saved \(count) of your recipe\(count == 1 ? "" : "s") (\(dishes)) and I've been cooking them on repeat. Thank you for sharing them!"
    }
}
