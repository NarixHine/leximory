import SwiftUI

enum LeximoryPalette {
    static let sage = Color(uiColor: adaptive(light: 0x5A715A, dark: 0xA1A1AA))
    /// Leximory's own feature tile in 设定. Like Apple's app tiles it keeps one color in both appearances.
    static let brandTile = Color(red: 0x5A / 255, green: 0x71 / 255, blue: 0x5A / 255)
    static let quotaDefinitions = Color(uiColor: adaptive(light: 0xBDD981, dark: 0x7BBF63))
    static let quotaAudio = Color(uiColor: adaptive(light: 0x80BFFF, dark: 0x80BFFF))
    static let paperUI = adaptive(light: 0xFFFFFF, dark: 0x100F0F)
    static let paper = Color(uiColor: paperUI)
    static let ink = Color(uiColor: .label)
    /// Opaque ink for filled buttons. Unlike the semantic label color, glass never renders it with vibrancy.
    static let actionFill = Color(uiColor: adaptive(light: 0x000000, dark: 0xFFFFFF))
    static let muted = Color(uiColor: .secondaryLabel)
    static let border = Color(uiColor: adaptive(light: 0xD9E8BF, dark: 0x3F3F46))
    static let secondaryBorder = Color(uiColor: adaptive(light: 0xD0D6D8, dark: 0x3F3F46))
    static let secondaryLabel = Color(uiColor: .secondaryLabel)
    static let cover = Color(uiColor: adaptive(light: 0xF1F5F1, dark: 0x27272A))
    static let shell = Color(uiColor: adaptive(light: 0xF8FAF8, dark: 0x18181B))
    static let illustration = Color(uiColor: adaptive(light: 0x9CAEA1, dark: 0x878580))

    /// Light paper softens the lime so marks recede behind the text; dark paper keeps 3:1 against its grayest paper.
    static let annotationUnderlineUI = adaptive(light: 0x9DB840, dark: 0x8E9A62, lightAlpha: 0.72, darkAlpha: 0.75)
    static let annotationPressUI = adaptive(light: 0x5A715A, dark: 0xA1A1AA, lightAlpha: 0.15, darkAlpha: 0.24)
    static let evaluationPraiseUI = adaptive(light: 0xE0EADC, dark: 0x344238)
    static let evaluationCorrectionUI = adaptive(light: 0xF0E5C5, dark: 0x4B4330)

    static let readingInkUI = adaptive(light: 0x434943, dark: 0xCECDC3)
    /// EPUB's Latin print ink on white paper: the paper ink deepened 55% toward black.
    static let latinReadingInkUI = adaptive(light: 0x030405, dark: 0xCECDC3)

    static var readingFont: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: LeximoryTypography.proseUI(20))
    }

    static func ebookAnnotationTheme(dark: Bool) -> [String: String] {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        return ["annotationUnderline": annotationUnderlineUI, "annotationPress": annotationPressUI].mapValues { color in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return "rgba(\(Int((red * 255).rounded())),\(Int((green * 255).rounded())),\(Int((blue * 255).rounded())),\(alpha))"
        }
    }

    private static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> UIColor {
        UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: traits.userInterfaceStyle == .dark ? darkAlpha : lightAlpha)
        }
    }
}

/// Interface steps mirror the iOS text styles. See DESIGN.md › Typography.
enum InterfaceRole: CaseIterable {
    case body, callout, subheadline, footnote, caption, caption2

    var size: CGFloat {
        switch self {
        case .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        }
    }

    var textStyle: UIFont.TextStyle {
        switch self {
        case .body: .body
        case .callout: .callout
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        }
    }
}

/// Display steps. 吉祥宋 sets at 120% so Han meets Garamond's capitals, and the
/// headline step matches the interface body; larger steps lead the page.
enum DisplayRole: CaseIterable {
    case hero, largeTitle, title, title2, title3, headline

    var size: CGFloat {
        switch self {
        case .hero: 40
        case .largeTitle: 34
        case .title: 28
        case .title2: 24
        case .title3: 22
        case .headline: 17
        }
    }

    var textStyle: UIFont.TextStyle {
        switch self {
        case .hero, .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        }
    }
}

enum LeximoryTypography {
    static let chineseDisplayScale: CGFloat = 1.2
    /// Prose bold and print-ink weights on the variable EB Garamond axis.
    static let proseBoldWeight: CGFloat = 600
    static let printInkWeight: CGFloat = 440

    static func face(_ name: String, size: CGFloat) -> UIFont {
        // Bundled faces are verified by the native test target.
        UIFont(name: name, size: size)!
    }

    /// A Japanese interface sets its Han and kana in Japanese faces: Leximory Hei's forms are mainland Chinese.
    /// iOS relaunches the app when its language changes, so this is read once. Extensions that do not bundle
    /// the Japanese faces (the widgets) keep the Chinese ones.
    static let japaneseInterface = Bundle.main.preferredLocalizations.first == "ja"
        && UIFont(name: "LeximoryRoundedJP-Regular", size: 12) != nil

    /// Leximory Display JP (Corporate Mincho) where it is bundled; Leximory Song JP otherwise.
    private static let japaneseDisplayFace = UIFont(name: "LeximoryDisplayJP-Regular", size: 12) != nil
        ? "LeximoryDisplayJP-Regular" : "LeximorySongJP-Regular"
    /// Bold Japanese serif; Leximory Song JP has only a Regular.
    static let japaneseBoldFace = UIFont(name: "LeximorySerifJP-Bold", size: 12) != nil
        ? "LeximorySerifJP-Bold" : "LeximorySongJP-Regular"

    private static func cascade(_ font: UIFont, _ names: [String], size: CGFloat) -> UIFont {
        UIFont(descriptor: font.fontDescriptor.addingAttributes([
            .cascadeList: [UIFontDescriptor(name: "AppleColorEmoji", size: size)] + names.map { UIFontDescriptor(name: $0, size: size) }
        ]), size: size)
    }

    // MARK: Interface — Urbanist with Leximory Hei (方润黑体), or Leximory Rounded JP in Japanese

    static func interfaceUI(_ size: CGFloat, semibold: Bool = false, japanese: Bool = japaneseInterface) -> UIFont {
        let cjk = japanese
            ? [semibold ? "LeximoryRoundedJP-Medium" : "LeximoryRoundedJP-Regular", "HiraMaruProN-W4"]
            : [semibold ? "LeximoryHei-Medium" : "LeximoryHei-Regular"]
        return cascade(face(semibold ? "Urbanist-SemiBold" : "Urbanist-Regular", size: size), cjk, size: size)
    }

    static func interfaceUI(_ role: InterfaceRole, semibold: Bool = false, compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        UIFontMetrics(forTextStyle: role.textStyle).scaledFont(for: interfaceUI(role.size, semibold: semibold), compatibleWith: traits)
    }

    // MARK: Display — EB Garamond with 欣意吉祥宋

    /// Japanese display copy, and interface display copy in a Japanese interface, uses Leximory Display JP
    /// (Corporate Mincho): 吉祥宋 has no kana and draws mainland forms. Rare kanji fall back to Hiragino Mincho.
    /// Characters outside 吉祥宋's GB 2312 set fall back to 寒蝉端黑宋, keeping serif with serif.
    /// `chill` sets all Chinese and Japanese in 寒蝉端黑宋 when a title would otherwise mix faces.
    static func displayUI(_ size: CGFloat, language: String? = nil, italic: Bool = false, chill: Bool = false,
                          japaneseInterface: Bool = japaneseInterface) -> UIFont {
        let garamond = face(italic ? "EBGaramondItalic-Italic" : "EBGaramond-Regular", size: size)
        var cascade = [UIFontDescriptor(name: "AppleColorEmoji", size: size)]
        if language == "Japanese" || (language == nil && japaneseInterface && !chill) {
            cascade += [japaneseDisplayFace, "HiraMinProN-W3", "LeximorySongJP-Regular"].map { UIFontDescriptor(name: $0, size: size) }
        } else {
            if !chill {
                cascade.append(UIFontDescriptor(name: "Fontquan-XinYiJiXiangSong-Regular", size: size)
                    .addingAttributes([.matrix: NSValue(cgAffineTransform: CGAffineTransform(scaleX: chineseDisplayScale, y: chineseDisplayScale))]))
            }
            cascade += ["ChillDuanHeiSongRegular", "LeximorySongJP-Regular"].map { UIFontDescriptor(name: $0, size: size) }
        }
        return UIFont(descriptor: garamond.fontDescriptor.addingAttributes([.cascadeList: cascade]), size: size)
    }

    static func displayUI(_ role: DisplayRole, language: String? = nil, compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        UIFontMetrics(forTextStyle: role.textStyle).scaledFont(for: displayUI(role.size, language: language), compatibleWith: traits)
    }

    /// Display tightens by 1.5% from 28 pt up.
    static func displayTracking(_ size: CGFloat) -> CGFloat {
        size >= 28 ? -0.015 * size : 0
    }

    // MARK: Prose — EB Garamond, 寒蝉端黑宋 and 寒蝉端黑宋 JP

    /// Latin-script languages lead with Garamond. Chinese and Japanese lead with
    /// 寒蝉端黑宋 so CJK punctuation keeps its full width, matching EPUB.
    static func proseUI(_ size: CGFloat, language: String? = nil, bold: Bool = false, italic: Bool = false, printInk: Bool = false) -> UIFont {
        switch language {
        case "Chinese":
            return cascade(face(bold ? "ChillDuanHeiSongBold" : "ChillDuanHeiSongRegular", size: size),
                           ["LeximorySongJP-Regular"], size: size)
        case "Japanese":
            return cascade(face(bold ? japaneseBoldFace : "LeximorySongJP-Regular", size: size), ["ChillDuanHeiSongRegular"], size: size)
        default:
            let cjk = [bold ? "ChillDuanHeiSongBold" : "ChillDuanHeiSongRegular", "LeximorySongJP-Regular"]
            if italic { return cascade(face("EBGaramondItalic-Italic", size: size), cjk, size: size) }
            var font = face("EBGaramond-Regular", size: size)
            let weight = bold ? proseBoldWeight : printInk ? printInkWeight : nil
            if let weight {
                let axis = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
                font = UIFont(descriptor: font.fontDescriptor.addingAttributes([axis: [0x7767_6874: weight]]), size: size)
            }
            return cascade(font, cjk, size: size)
        }
    }

    static func prose(_ size: CGFloat, language: String? = nil, bold: Bool = false, relativeTo style: UIFont.TextStyle = .body) -> Font {
        Font(UIFontMetrics(forTextStyle: style).scaledFont(for: proseUI(size, language: language, bold: bold)))
    }

    // MARK: Annotation — unchanged by the three families

    /// Definitions and headwords keep Libre Baskerville with the Chill serifs.
    static func annotationUI(_ size: CGFloat, language: String? = nil, bold: Bool = false) -> UIFont {
        let name = language == "Japanese" ? (bold ? japaneseBoldFace : "LeximorySongJP-Regular") : language == "Chinese" ? (bold ? "ChillDuanHeiSongBold" : "ChillDuanHeiSongRegular") : "LibreBaskerville-Regular"
        var font = face(name, size: size)
        if bold, language != "Chinese", name != "LeximorySerifJP-Bold",
           let descriptor = font.fontDescriptor.withSymbolicTraits(.traitBold) {
            font = UIFont(descriptor: descriptor, size: size)
        }
        return cascade(font, [bold ? "ChillDuanHeiSongBold" : "ChillDuanHeiSongRegular"], size: size)
    }

    static func annotation(_ size: CGFloat, language: String? = nil, bold: Bool = false) -> Font {
        Font(UIFontMetrics(forTextStyle: .body).scaledFont(for: annotationUI(size, language: language, bold: bold)))
    }

    // MARK: Address bar

    /// The address bar sets its label, placeholder, input and autocomplete in Garamond with the Chill serifs.
    /// Han, CJK punctuation and full-width forms set at 85% so they share Garamond's optical size; text with
    /// kana uses the Japanese serif, and its kana shrink as well except in autocomplete.
    static let addressSize: CGFloat = 18
    static let addressGlyphScale: CGFloat = 0.85

    static func addressFace(_ size: CGFloat, japanese: Bool = false) -> UIFont {
        let fallbacks = japanese
            ? ["LeximorySongJP-Regular", "ChillDuanHeiSongRegular"]
            : ["ChillDuanHeiSongRegular", "LeximorySongJP-Regular"]
        return cascade(face("EBGaramond-Regular", size: size), fallbacks, size: size)
    }

    /// The address field's base font, scaled with Dynamic Type.
    static var addressUI: UIFont {
        UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: addressFace(addressSize))
    }

    /// Address labels and committed input: kana shrink with Han when the string is Japanese.
    static func addressText(_ string: String, size: CGFloat) -> AttributedString {
        scaledAddressText(string, size: size, japanese: containsKana(string), scalesKana: true)
    }

    private static func scaledAddressText(_ string: String, size: CGFloat, japanese: Bool, scalesKana: Bool) -> AttributedString {
        var text = AttributedString(string)
        text.font = Font(addressFace(size, japanese: japanese))
        let cjk = Font(addressCJK(size, japanese: japanese))
        for index in text.characters.indices where usesReducedSize(text.characters[index], kana: japanese && scalesKana) {
            text[index..<text.characters.index(after: index)].font = cjk
        }
        return text
    }

    static func addressInput(_ string: String, size: CGFloat) -> NSAttributedString {
        let japanese = containsKana(string)
        let text = NSMutableAttributedString(string: string, attributes: [.font: addressFace(size, japanese: japanese)])
        let cjk = addressCJK(size, japanese: japanese)
        var offset = 0
        for character in string {
            let length = String(character).utf16.count
            if usesReducedSize(character, kana: japanese) {
                text.addAttribute(.font, value: cjk, range: NSRange(location: offset, length: length))
            }
            offset += length
        }
        return text
    }

    private static func addressCJK(_ size: CGFloat, japanese: Bool) -> UIFont {
        let scaled = size * addressGlyphScale
        return japanese
            ? cascade(face("LeximorySongJP-Regular", size: scaled), ["ChillDuanHeiSongRegular"], size: scaled)
            : cascade(face("ChillDuanHeiSongRegular", size: scaled), ["LeximorySongJP-Regular"], size: scaled)
    }

    private static func containsKana(_ string: String) -> Bool {
        string.contains(#/[\p{sc=Hiragana}\p{sc=Katakana}]/#)
    }

    private static func usesReducedSize(_ character: Character, kana: Bool) -> Bool {
        if kana && String(character).contains(#/[\p{scx=Hiragana}\p{scx=Katakana}]/#) { return true }
        return character.unicodeScalars.contains {
            (0x3400...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value)
                || (0x20000...0x323AF).contains($0.value) || (0x3000...0x303F).contains($0.value)
                || (0xFF01...0xFF60).contains($0.value)
        }
    }

    static func textStyle(_ style: UIFont.TextStyle) -> Font.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title1: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption1: .caption
        case .caption2: .caption2
        default: .body
        }
    }
}

private struct InterfaceTypography: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let semibold: Bool

    init(size: CGFloat, semibold: Bool, style: UIFont.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: LeximoryTypography.textStyle(style))
        self.semibold = semibold
    }

    func body(content: Content) -> some View {
        content.font(Font(LeximoryTypography.interfaceUI(size, semibold: semibold)))
    }
}

private struct DisplayTypography: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let language: String?
    let leading: Font.Leading
    let chill: Bool

    init(size: CGFloat, style: UIFont.TextStyle, language: String?, leading: Font.Leading, chill: Bool = false) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: LeximoryTypography.textStyle(style))
        self.language = language
        self.leading = leading
        self.chill = chill
    }

    func body(content: Content) -> some View {
        content.font(Font(LeximoryTypography.displayUI(size, language: language, chill: chill)).leading(leading))
            .tracking(LeximoryTypography.displayTracking(size))
    }
}

private struct AddressTypography: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size = LeximoryTypography.addressSize

    func body(content: Content) -> some View {
        content.font(Font(LeximoryTypography.addressFace(size)))
    }
}

private struct ProseTypography: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let language: String?
    let bold: Bool

    init(size: CGFloat, style: UIFont.TextStyle, language: String?, bold: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: LeximoryTypography.textStyle(style))
        self.language = language
        self.bold = bold
    }

    func body(content: Content) -> some View {
        content.font(Font(LeximoryTypography.proseUI(size, language: language, bold: bold)))
    }
}

extension View {
    /// Copy you operate or scan: rows, controls, captions, metadata.
    func interfaceFont(_ role: InterfaceRole = .body, semibold: Bool = false) -> some View {
        modifier(InterfaceTypography(size: role.size, semibold: semibold, style: role.textStyle))
    }

    /// An off-step interface size, scaled with the given role's text style.
    func interfaceFont(size: CGFloat, relativeTo role: InterfaceRole, semibold: Bool = false) -> some View {
        modifier(InterfaceTypography(size: size, semibold: semibold, style: role.textStyle))
    }

    /// Copy you look at: titles, headings, slogans, hero numerals. Pass the
    /// library language for content titles.
    func displayFont(_ role: DisplayRole, language: String? = nil, leading: Font.Leading = .standard, chill: Bool = false) -> some View {
        modifier(DisplayTypography(size: role.size, style: role.textStyle, language: language, leading: leading, chill: chill))
    }

    /// An off-step display size, scaled with the given role's text style.
    func displayFont(size: CGFloat, relativeTo role: DisplayRole, language: String? = nil, leading: Font.Leading = .standard, chill: Bool = false) -> some View {
        modifier(DisplayTypography(size: size, style: role.textStyle, language: language, leading: leading, chill: chill))
    }

    /// The address bar's Garamond and Chill serif base; per-character sizing comes from `addressText`.
    func addressFont() -> some View {
        modifier(AddressTypography())
    }

    /// Copy you read: passages, saved words, the learner's writing.
    func proseFont(_ size: CGFloat, language: String?, bold: Bool = false, relativeTo style: UIFont.TextStyle = .body) -> some View {
        modifier(ProseTypography(size: size, style: style, language: language, bold: bold))
    }
}

/// Settings-style group titles stay subordinate to the 17-point row labels.
struct LeximorySectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title)
            .interfaceFont(.subheadline, semibold: true)
            .foregroundStyle(.secondary)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Shared by the Home activity panel and both widget sizes.
struct WordActivityPalette {
    let dark: Bool

    func fill(for count: Int) -> Color {
        guard count > 0 else { return .primary.opacity(0.075) }
        // Fresh spring growth: from new shoots to young leaves, near the annotation underline's green.
        let lowActivity = dark ? Color(red: 0.27, green: 0.36, blue: 0.15)
            : Color(red: 0.89, green: 0.94, blue: 0.71)
        let highActivity = dark ? Color(red: 0.76, green: 0.88, blue: 0.40)
            : Color(red: 0.58, green: 0.74, blue: 0.19)
        let additionalSaves = Double(count - 1)
        return lowActivity.mix(with: highActivity, by: additionalSaves / (additionalSaves + 4))
    }
}
