import SwiftUI
import CoreText

/// The website's typefaces, bundled (SIL Open Font License, see Daily/Resources/Fonts):
/// Bricolage Grotesque for headings and big numbers, Atkinson Hyperlegible for everything else.
enum AppFont {
    static let display = "Bricolage Grotesque"
    static let text = "Atkinson Hyperlegible"

    /// Registers the bundled fonts for this process. Call once at launch.
    static func register(bundle: Bundle = .main) {
        let urls = bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        for url in urls where url.lastPathComponent.hasPrefix("BricolageGrotesque")
            || url.lastPathComponent.hasPrefix("AtkinsonHyperlegible") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        #if os(iOS)
        // Navigation titles are drawn by UIKit, so they need the fonts set there too.
        if let large = UIFont(name: "BricolageGrotesque-ExtraBold", size: 34),
           let inline = UIFont(name: "BricolageGrotesque-Bold", size: 17) {
            let bar = UINavigationBar.appearance()
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline)]
        }
        #endif
    }

    /// Headings use the display face; reading text uses the text face.
    static func usesDisplay(_ style: Font.TextStyle) -> Bool {
        switch style {
        case .largeTitle, .title, .title2, .title3, .headline: return true
        default: return false
        }
    }

    /// Point sizes matching the system text styles at the default size (they still scale with
    /// Dynamic Type through `relativeTo`).
    static func size(_ style: Font.TextStyle) -> CGFloat {
        #if os(macOS)
        switch style {
        case .largeTitle: return 26
        case .title: return 22
        case .title2: return 17
        case .title3: return 15
        case .headline, .body: return 13
        case .callout: return 12
        case .subheadline: return 11
        case .footnote, .caption, .caption2: return 10
        @unknown default: return 13
        }
        #else
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
        #endif
    }

    /// Big numbers and short labels at 20 pt and up read as headings.
    static func family(forSize size: CGFloat) -> String { size >= 20 ? display : text }
}

extension Font {
    /// A text style in Daily's typefaces (use instead of `.headline`, `.caption`…).
    static func daily(_ style: Font.TextStyle) -> Font {
        let font = Font.custom(AppFont.usesDisplay(style) ? AppFont.display : AppFont.text,
                               size: AppFont.size(style), relativeTo: style)
        // The system headline is semibold; keep that.
        return style == .headline ? font.weight(.semibold) : font
    }

    /// A fixed size in Daily's typefaces (use instead of `.system(size:weight:)`).
    static func daily(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        Font.custom(AppFont.family(forSize: size), size: size).weight(weight)
    }
}
