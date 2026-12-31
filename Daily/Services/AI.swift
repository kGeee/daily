import Foundation
import Security
import Vision
import CoreGraphics

/// Stores the Anthropic API key in the iPhone's Keychain (never in plain settings).
enum Keychain {
    private static let service = "daily.anthropic"
    static let anthropic = "apiKey"
    static let fiveOneOne = "511Key"

    static func read(_ account: String = anthropic) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ value: String, account: String = anthropic) {
        delete(account)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(_ account: String = anthropic) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// True when this build can run AI features at all (own key, the Daily server, or a tester key).
    /// Whether this person may use them right now (Pro, consent) is decided per call by `AIAccess`.
    static var hasKey: Bool { AIAccess.isConfigured }
}

/// The address of the Daily server that calls Claude for subscribers (see `server/`), bundled from
/// `Daily/Secrets/AIProxy.txt` (gitignored): the https URL on the first line, the app token on the second.
struct ProxyConfig: Equatable {
    var url: URL
    var token: String

    static let resource = "AIProxy"

    static func parse(_ text: String) -> ProxyConfig? {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard lines.count >= 2, let url = URL(string: lines[0]), url.scheme == "https", url.host != nil,
              !lines[1].contains(" ") else { return nil }
        return ProxyConfig(url: url, token: lines[1])
    }

    static let bundled: ProxyConfig? = {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return parse(text)
    }()

    /// Where the request goes: the server's /v1/messages.
    var messagesURL: URL { url.appendingPathComponent("v1").appendingPathComponent("messages") }
}

/// The one-time "Turn on AI features?" answer (Apple guideline 5.1.2(i): ask before sending anything to
/// a third-party AI). Withdrawn from Settings → AI.
enum AIConsent {
    static let key = "pref.aiConsent"

    static var given: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// Who may use the Claude features right now, and how the call is made.
enum AIAccess {
    enum Route: Equatable {
        /// Straight to Anthropic with a key (your own, or the TestFlight tester key).
        case direct(key: String)
        /// Through the Daily server, which holds the key and checks the subscription.
        case proxy(ProxyConfig)
    }

    enum Decision: Equatable {
        case allowed(Route)
        /// Show the paywall.
        case needsPro
        /// Show the consent sheet.
        case needsConsent
        /// This build has no way to reach Claude.
        case unavailable
    }

    /// Your own key skips Pro (you're paying Anthropic yourself) but still needs consent. Otherwise
    /// AI is a Pro feature, then needs consent, then goes through the server (or the tester key).
    static func decide(ownKey: String?, testerKey: String?, proxy: ProxyConfig?, isPro: Bool,
                       consented: Bool) -> Decision {
        if let own = AIKey.cleaned(ownKey) {
            return consented ? .allowed(.direct(key: own)) : .needsConsent
        }
        let tester = AIKey.cleaned(testerKey)
        guard proxy != nil || tester != nil else { return .unavailable }
        guard isPro else { return .needsPro }
        guard consented else { return .needsConsent }
        if let proxy { return .allowed(.proxy(proxy)) }
        if let tester { return .allowed(.direct(key: tester)) }
        return .unavailable
    }

    static var current: Decision {
        let channel = BuildChannel.current
        return decide(ownKey: channel.allowsOwnKey ? Keychain.read() : nil,
                      testerKey: channel.allowsTesterKey ? AIKey.tester : nil,
                      proxy: ProxyConfig.bundled, isPro: Pro.isActive, consented: AIConsent.given)
    }

    static var isConfigured: Bool { current != .unavailable }
}

extension Notification.Name {
    /// An AI feature was tapped without Pro: the root view shows the paywall.
    static let aiNeedsPro = Notification.Name("daily.aiNeedsPro")
    /// An AI feature was tapped before consent: the root view shows the consent sheet.
    static let aiNeedsConsent = Notification.Name("daily.aiNeedsConsent")
}

/// Whether this build offers Daily Pro and its AI features at all. They show only when the build
/// bundles a way to reach Claude: the Daily server (`Secrets/AIProxy.txt`) or the tester key
/// (`Secrets/TesterKey.txt`). With neither, Daily is a free app with no paywall and no AI buttons,
/// which is how 1.0 ships before the Paid Apps Agreement and the server are set up. This can't use
/// `BuildChannel`: App Review's copy carries a sandbox receipt, so it looks like TestFlight.
enum AIOffer {
    static func shows(hasProxy: Bool, hasTesterKey: Bool) -> Bool {
        hasProxy || hasTesterKey
    }

    static let isShown: Bool = shows(hasProxy: ProxyConfig.bundled != nil, hasTesterKey: AIKey.tester != nil)
}

/// Where this copy of the app came from. App Store builds never use a typed or bundled Anthropic
/// key: AI there is Daily Pro through the Daily server only (App Review guideline 3.1.1).
enum BuildChannel: Equatable {
    case development, testFlight, appStore

    static func from(isDebug: Bool, receiptName: String?) -> BuildChannel {
        if isDebug { return .development }
        return receiptName == "sandboxReceipt" ? .testFlight : .appStore
    }

    static let current: BuildChannel = {
        #if DEBUG
        let debug = true
        #else
        let debug = false
        #endif
        // TestFlight (and Xcode) builds carry a sandbox receipt; App Store builds a production one.
        return from(isDebug: debug, receiptName: Bundle.main.appStoreReceiptURL?.lastPathComponent)
    }()

    /// The "your own Anthropic key" option and the shared tester key are for testing only.
    var allowsOwnKey: Bool { self != .appStore }
    var allowsTesterKey: Bool { self != .appStore }
}

/// Which Anthropic key the app uses. The user's own key (Keychain) always wins; otherwise a shared
/// tester key bundled into the build from `Daily/Secrets/TesterKey.txt` (gitignored, so it never
/// reaches the repo). No file = no shared key, exactly as before.
enum AIKey {
    static let testerResource = "TesterKey"

    static var current: String? {
        choose(own: Keychain.read(), tester: tester)
    }

    /// True when the app is running on the shared tester key rather than the user's own.
    static var usingTesterKey: Bool {
        AIKey.cleaned(Keychain.read()) == nil && tester != nil
    }

    static let tester: String? = {
        guard let url = Bundle.main.url(forResource: testerResource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return cleaned(text)
    }()

    static func choose(own: String?, tester: String?) -> String? {
        cleaned(own) ?? cleaned(tester)
    }

    /// Trims whitespace and ignores anything that isn't shaped like an Anthropic key
    /// (an empty file or the placeholder text).
    static func cleaned(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.hasPrefix("sk-ant-") else { return nil }
        return value
    }
}

enum AIError: LocalizedError {
    case noKey
    case needsPro
    case needsConsent
    case server(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .noKey: return AIOffer.isShown ? "Add your Anthropic API key in Settings → AI to use this." : "This isn't available in this version of Daily."
        case .needsPro: return "This is part of Daily Pro."
        case .needsConsent: return "Turn on AI features to use this, then try again."
        case .server(let message): return message
        case .badResponse: return "Couldn't read the response. Try again."
        }
    }
}

/// Calls the Claude API and forces a structured (tool) answer that decodes into `T`.
enum AIClient {
    static let model = "claude-haiku-4-5-20251001"

    static func structured<T: Decodable>(prompt: String, toolName: String, toolDescription: String,
                                         schema: [String: Any], as type: T.Type,
                                         images: [Data] = [],
                                         maxTokens: Int = 4096) async throws -> T {
        let route: AIAccess.Route
        switch AIAccess.current {
        case .allowed(let r):
            route = r
        case .needsPro:
            await MainActor.run { NotificationCenter.default.post(name: .aiNeedsPro, object: nil) }
            throw AIError.needsPro
        case .needsConsent:
            await MainActor.run { NotificationCenter.default.post(name: .aiNeedsConsent, object: nil) }
            throw AIError.needsConsent
        case .unavailable:
            throw AIError.noKey
        }

        var request: URLRequest
        switch route {
        case .direct(let key):
            guard let url = URL(string: "https://api.anthropic.com/v1/messages") else { throw AIError.badResponse }
            request = URLRequest(url: url)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .proxy(let proxy):
            request = URLRequest(url: proxy.messagesURL)
            request.setValue(proxy.token, forHTTPHeaderField: "x-daily-app-token")
            if let id = Pro.originalTransactionID {
                request.setValue(id, forHTTPHeaderField: "x-daily-transaction-id")
            }
        }
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "tools": [[
                "name": toolName,
                "description": toolDescription,
                "input_schema": schema
            ] as [String: Any]],
            "tool_choice": ["type": "tool", "name": toolName],
            "messages": [["role": "user", "content": messageContent(prompt: prompt, images: images)]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let message = (json?["error"] as? [String: Any])?["message"] as? String
            if http.statusCode == 402, case .proxy = route {
                // The server says the subscription lapsed: re-check with StoreKit and offer Pro again.
                await Store.shared.refresh()
                await MainActor.run { NotificationCenter.default.post(name: .aiNeedsPro, object: nil) }
            }
            throw AIError.server(message ?? "The request failed (\(http.statusCode)).")
        }

        guard let content = json?["content"] as? [[String: Any]],
              let toolUse = content.first(where: { ($0["type"] as? String) == "tool_use" }),
              let input = toolUse["input"] else { throw AIError.badResponse }

        let inputData = try JSONSerialization.data(withJSONObject: input)
        return try JSONDecoder().decode(T.self, from: inputData)
    }

    /// Plain text, or JPEG image blocks followed by the text (images first works best).
    static func messageContent(prompt: String, images: [Data]) -> Any {
        guard !images.isEmpty else { return prompt }
        var blocks: [[String: Any]] = images.map { data in
            ["type": "image",
             "source": ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]]
        }
        blocks.append(["type": "text", "text": prompt])
        return blocks
    }
}

// MARK: - Recipe and nutrition helpers

struct ParsedRecipe: Decodable {
    var name: String
    var servings: Double?
    var ingredients: [String]
    var steps: [String]
    var calories: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var note: String?
    var yieldUnit: String?
    var unitsPerMeal: Double?
    /// Who made it, if the text says: "@handle" or a name.
    var creator: String?
}

struct MacroEstimate: Decodable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var note: String?
    /// Only asked for when estimating from a photo with no name typed.
    var name: String?
}

enum RecipeAI {
    private static let macroProperties: [String: Any] = [
        "calories": ["type": "number", "description": "kcal per serving"],
        "protein": ["type": "number", "description": "grams of protein per serving"],
        "carbs": ["type": "number", "description": "grams of carbohydrate per serving"],
        "fat": ["type": "number", "description": "grams of fat per serving"]
    ]

    /// Pull a full recipe (and per-serving nutrition) out of a caption or pasted text.
    static func parseRecipe(from text: String) async throws -> ParsedRecipe {
        var properties = macroProperties
        properties["name"] = ["type": "string", "description": "Short recipe name"]
        properties["servings"] = ["type": "number",
                                  "description": "How many the recipe makes, counted in yieldUnit (e.g. 30 for '30 nuggets', or 4 servings)"]
        properties["yieldUnit"] = ["type": "string",
                                   "description": "What servings counts: 'servings' normally, or the piece if the recipe makes pieces, e.g. 'nuggets', 'cookies', 'egg bites'"]
        properties["unitsPerMeal"] = ["type": "number",
                                      "description": "How many of yieldUnit one adult eats as a meal (1 for servings, e.g. 6 for nuggets)"]
        properties["ingredients"] = ["type": "array", "items": ["type": "string"],
                                     "description": "One ingredient per item with quantity first, e.g. '2 lb chicken thighs'"] as [String: Any]
        properties["steps"] = ["type": "array", "items": ["type": "string"],
                               "description": "Clear cooking steps in order, one action each, with times and temperatures"] as [String: Any]
        properties["note"] = ["type": "string", "description": "Short tip, e.g. 'Reheats well' or 'Best fresh'"]
        properties["creator"] = ["type": "string",
                                 "description": "Who made the recipe if the text says: their @handle if shown (e.g. '@chefjohn'), else their name. Omit if unknown."]

        let schema: [String: Any] = [
            "type": "object",
            "properties": properties,
            "required": ["name", "servings", "ingredients", "steps", "calories", "protein", "carbs", "fat"]
        ]

        let prompt = """
        Below is the text of a recipe post (for example an Instagram reel caption), which may include hashtags, \
        emojis and chatter. Extract the recipe. If quantities or steps are missing, infer reasonable ones from the dish. \
        Estimate nutrition per one unit of the yield from the ingredients using standard nutrition values \
        (per serving, or per piece when the recipe makes pieces like 30 nuggets). \
        Also say in the note whether it reheats well for meal prep.

        Post text:
        \(text)
        """
        return try await AIClient.structured(prompt: prompt, toolName: "save_recipe",
                                             toolDescription: "Save the extracted recipe",
                                             schema: schema, as: ParsedRecipe.self)
    }

    /// Estimate per-serving nutrition for a recipe you already have.
    static func estimate(recipe name: String, servings: Int, ingredients: [String]) async throws -> MacroEstimate {
        let prompt = """
        Estimate nutrition per serving for this recipe using standard nutrition values.
        Recipe: \(name)
        Makes \(servings) servings.
        Ingredients:
        \(ingredients.joined(separator: "\n"))
        """
        return try await estimate(prompt: prompt)
    }

    /// Estimate nutrition for a meal described in words, e.g. "Chipotle chicken burrito bowl with guac",
    /// and/or shown in a photo (a JPEG, already shrunk). `place` is the restaurant, if picked.
    static func estimate(meal description: String, photo: Data? = nil, place: String? = nil) async throws -> MacroEstimate {
        let prompt = mealPrompt(description: description, hasPhoto: photo != nil, place: place)
        return try await estimate(prompt: prompt, images: photo.map { [$0] } ?? [],
                                  wantsName: photo != nil && description.isEmpty)
    }

    static func mealPrompt(description: String, hasPhoto: Bool, place: String?) -> String {
        var lines: [String] = []
        if hasPhoto {
            lines.append("Estimate the calories and macros of the meal in this photo. Identify the foods and judge "
                         + "the portion from the plate, bowl, packaging or hands for scale. Count only what's shown.")
            if !description.isEmpty {
                lines.append("The person describes it as: \(description). Trust their description for what it is "
                             + "and use the photo for how much.")
            }
            if description.isEmpty {
                lines.append("Also give it a short name, e.g. \"Chicken burrito bowl\".")
            }
        } else {
            lines.append("Estimate the calories and macros of this meal as typically served (one person's portion).")
            lines.append("Meal: \(description)")
        }
        if let place, !place.isEmpty {
            lines.append("It's from \(place); use that restaurant's typical recipe and portion if you know it.")
        } else if !hasPhoto {
            lines.append("If it names a restaurant, use that restaurant's typical portion.")
        }
        if hasPhoto {
            lines.append("In the note, say in a few words what you saw and assumed about the portion.")
        }
        return lines.joined(separator: "\n")
    }

    private static func estimate(prompt: String, images: [Data] = [], wantsName: Bool = false) async throws -> MacroEstimate {
        var properties = macroProperties
        properties["note"] = ["type": "string", "description": "One short line on assumptions"]
        if wantsName {
            properties["name"] = ["type": "string", "description": "Short name for the meal"]
        }
        let schema: [String: Any] = [
            "type": "object",
            "properties": properties,
            "required": ["calories", "protein", "carbs", "fat"]
        ]
        return try await AIClient.structured(prompt: prompt, toolName: "nutrition",
                                             toolDescription: "Report the nutrition estimate",
                                             schema: schema, as: MacroEstimate.self, images: images)
    }
}

// MARK: - Instagram

enum InstagramFetcher {
    /// Finds the first link in some text (e.g. a pasted share message).
    static func firstURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url
    }

    /// Best-effort caption lookup: first the public embed page (full caption),
    /// then the post page's preview tags (often shortened). Returns nil if Instagram blocks both.
    static func caption(for url: URL) async -> String? {
        await post(for: url)?.caption
    }

    /// The caption and, when the page shows it, the account that posted it.
    static func post(for url: URL) async -> (caption: String, handle: String?)? {
        if let code = shortcode(in: url), let html = await embedHTML(code: code), let embedded = embedCaption(in: html) {
            return (embedded, embedUsername(in: html))
        }
        guard let preview = await previewCaption(for: url) else { return nil }
        return (preview, RecipeCredits.handle(inPreview: preview))
    }

    /// The account name on the embed page.
    static func embedUsername(in html: String) -> String? {
        for pattern in ["class=\"CaptionUsername\"[^>]*>([^<]+)<", "class=\"UsernameText\"[^>]*>([^<]+)<"] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html) else { continue }
            let name = html[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return nil
    }

    private static func embedHTML(code: String) async -> String? {
        guard let url = URL(string: "https://www.instagram.com/p/\(code)/embed/captioned/") else { return nil }
        return await fetch(url)
    }

    /// The post ID in links like instagram.com/reel/ABC123/ or /p/ABC123/.
    static func shortcode(in url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let index = parts.firstIndex(where: { ["p", "reel", "reels", "tv"].contains($0) }),
              index + 1 < parts.count else { return nil }
        return parts[index + 1]
    }

    static func embedCaption(in html: String) -> String? {
        let patterns = [
            "class=\"Caption\"[^>]*>([\\s\\S]*?)<div class=\"CaptionComments",
            "class=\"Caption\"[^>]*>([\\s\\S]*?)</div>"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            guard let match = regex.firstMatch(in: html, options: [], range: range),
                  let inner = Range(match.range(at: 1), in: html) else { continue }
            let text = plainText(fromHTML: String(html[inner]))
            if text.count > 30 { return text }
        }
        return nil
    }

    private static func plainText(fromHTML html: String) -> String {
        var text = html
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br>", with: "\n")
        if let tags = try? NSRegularExpression(pattern: "<[^>]+>") {
            text = tags.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        return decodeEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fetch(_ url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        guard let result = try? await URLSession.shared.data(for: request) else { return nil }
        return String(data: result.0, encoding: .utf8)
    }

    private static func previewCaption(for url: URL) async -> String? {
        guard let html = await fetch(url) else { return nil }

        for property in ["og:description", "description", "twitter:description"] {
            if let value = metaContent(in: html, key: property), value.count > 40 {
                return decodeEntities(value)
            }
        }
        return nil
    }

    private static func metaContent(in html: String, key: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: key)
        let patterns = [
            "<meta[^>]+(?:property|name)=\"\(escaped)\"[^>]+content=\"([^\"]*)\"",
            "<meta[^>]+content=\"([^\"]*)\"[^>]+(?:property|name)=\"\(escaped)\""
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, options: [], range: range),
               let valueRange = Range(match.range(at: 1), in: html) {
                return String(html[valueRange])
            }
        }
        return nil
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#10;", with: "\n")
        // Numeric entities like &#x1f525; or &#128293;
        if let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = result as NSString
            var output = ""
            var last = 0
            for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
                output += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                let isHex = ns.substring(with: match.range(at: 1)) == "x"
                let digits = ns.substring(with: match.range(at: 2))
                if let code = UInt32(digits, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                    output.append(Character(scalar))
                }
                last = match.range.location + match.range.length
            }
            output += ns.substring(from: last)
            result = output
        }
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }
}

// MARK: - Reading text from screenshots (on device)

enum ScreenshotText {
    /// Reads all the text in an image with Apple's on-device text recognition.
    static func recognize(in image: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
                try? handler.perform([request])
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
        }
    }
}
