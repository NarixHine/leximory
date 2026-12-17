import SwiftUI
import LeximoryCore

@MainActor struct ArticleMarkdownDocument {
    enum Typography { case editorial, system, shortcut }
    struct Block: Identifiable {
        let id: Int
        let kind: PresentationIntent.Kind
        let indentation: Int
        let quoted: Bool
        let isList: Bool
        let marker: String?
        var text = AttributedString()
        var cells: [Int: [Int: AttributedString]] = [:]
        var columns: [PresentationIntent.TableColumn] = []
        var containsImage = false
    }
    let blocks: [Block]

    static func strippingLinks(_ content: String) -> String {
        content.replacingOccurrences(of: #"(?<!!)\[([^\[]+)\]\(([^)]+)\)"#, with: "$1", options: .regularExpression)
    }

    init(content: String, size: CGFloat, language: String, typography: Typography = .editorial, bracketsInlineCode: Bool = false) {
        let source = Self.strippingLinks(content)
        let parsed = (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .full))) ?? AttributedString(source)
        var output: [Block] = []
        var markedItems: Set<Int> = []
        for run in parsed.runs {
            var inline = run.inlinePresentationIntent ?? []
            if inline.contains(.inlineHTML) { continue }
            let intents = run.presentationIntent?.components ?? []
            let table = intents.first { if case .table = $0.kind { return true }; return false }
            let leaf = table ?? intents.first
            let identity = leaf?.identity ?? 0
            let kind = leaf?.kind ?? .paragraph
            if output.last?.id != identity {
                let lists = intents.filter { $0.kind == .orderedList || $0.kind == .unorderedList }
                var marker: String?
                if let itemIndex = intents.firstIndex(where: { if case .listItem = $0.kind { return true }; return false }),
                   markedItems.insert(intents[itemIndex].identity).inserted,
                   case .listItem(let ordinal) = intents[itemIndex].kind {
                    let ordered = intents.dropFirst(itemIndex + 1).first?.kind == .orderedList
                    marker = ordered ? "\(ordinal)." : "–"
                }
                var block = Block(id: identity, kind: kind, indentation: max(0, lists.count - 1), quoted: intents.contains { $0.kind == .blockQuote }, isList: !lists.isEmpty, marker: marker)
                if case .table(let columns) = kind { block.columns = columns }
                output.append(block)
            }
            let last = output.count - 1
            if intents.contains(where: { $0.kind == .tableHeaderRow }) { inline.insert(.stronglyEmphasized) }
            let text = String(parsed[run.range].characters)
            let displayed = bracketsInlineCode && inline.contains(.code) ? "[\(text)]" : text
            var rendered = AttributedString(displayed)
            switch typography {
            case .editorial:
                rendered.font = Font(Self.font(kind: kind, inline: inline, size: size, language: language))
            case .system:
                rendered.font = Self.systemFont(kind: kind, inline: inline, size: size)
            case .shortcut:
                let font = Self.font(kind: kind, inline: inline, size: size, language: language, annotation: true)
                rendered = Self.shortcutText(displayed, size: font.pointSize, language: language, inline: inline, baseFont: Font(font))
            }
            rendered.inlinePresentationIntent = inline
            // Build new runs without link or image URL attributes. Nothing in this view navigates or fetches remote content.
            if table != nil {
                let row = intents.compactMap { component -> Int? in
                    switch component.kind { case .tableHeaderRow: return 0; case .tableRow(let index): return index; default: return nil }
                }.first ?? 0
                let column = intents.compactMap { component -> Int? in
                    if case .tableCell(let index) = component.kind { return index }; return nil
                }.first ?? 0
                output[last].cells[row, default: [:]][column, default: AttributedString()] += rendered
            } else {
                output[last].text += rendered
                output[last].containsImage = output[last].containsImage || run.imageURL != nil
            }
        }
        blocks = output
    }

    // Shortcuts may resolve a UIKit cascade to the system font. Give each CJK text run its own face.
    static func shortcutText(_ text: String, size: CGFloat, language: String,
                             inline: InlinePresentationIntent = [], baseFont: Font? = nil) -> AttributedString {
        let japanese = language == "Japanese"
        let bold = inline.contains(.stronglyEmphasized)
        let name = japanese ? (bold ? LeximoryTypography.japaneseBoldFace : "LeximorySongJP-Regular")
            : bold ? "ChillDuanHeiSongBold" : "ChillDuanHeiSongRegular"
        var cjkFont = Font.custom(name, fixedSize: size)
        if japanese && bold && name == "LeximorySongJP-Regular" { cjkFont = cjkFont.bold() }
        if inline.contains(.emphasized) { cjkFont = cjkFont.italic() }
        var result = AttributedString()
        for segment in AnnotationMarkdownLayout.scriptSegments(text) {
            var run = AttributedString(segment.text)
            run.font = segment.cjk ? cjkFont : baseFont
            result += run
        }
        return result
    }

    private static func systemFont(kind: PresentationIntent.Kind, inline: InlinePresentationIntent, size: CGFloat) -> Font {
        var font = Font.system(size: size)
        switch kind {
        case .header(let level): font = .system(size: size * (level == 1 ? 1.4 : 1.2), weight: .semibold)
        case .codeBlock: font = .system(size: size * 0.9, design: .monospaced)
        default: break
        }
        if inline.contains(.code) { font = .system(size: size * 0.9, design: .monospaced) }
        if inline.contains(.stronglyEmphasized) { font = font.bold() }
        if inline.contains(.emphasized) { font = font.italic() }
        return font
    }

    /// Article previews use prose and display type; Shortcuts annotations keep the annotation faces.
    private static func font(kind: PresentationIntent.Kind, inline: InlinePresentationIntent, size: CGFloat, language: String, annotation: Bool = false) -> UIFont {
        let codeBlock: Bool = { if case .codeBlock = kind { return true }; return false }()
        if codeBlock || inline.contains(.code) {
            let font = LeximoryTypography.face("SourceCodePro-Medium", size: size * 0.85)
            return UIFont(descriptor: font.fontDescriptor.addingAttributes([.cascadeList: [UIFontDescriptor(name: "ChillDuanHeiSongRegular", size: size * 0.85)]]), size: size * 0.85)
        }
        var font: UIFont
        if case .header(let level) = kind {
            let baseSize: CGFloat
            switch level {
            case 1: baseSize = 24
            case 2: baseSize = 22
            case 3: baseSize = 20
            case 4: baseSize = 19
            case 5: baseSize = 18
            default: baseSize = 17
            }
            let headingSize = baseSize * size / 17
            font = LeximoryTypography.displayUI(headingSize, language: language)
        } else if annotation {
            font = LeximoryTypography.annotationUI(size, language: language, bold: inline.contains(.stronglyEmphasized))
        } else {
            return LeximoryTypography.proseUI(size, language: language, bold: inline.contains(.stronglyEmphasized), italic: inline.contains(.emphasized))
        }
        if inline.contains(.emphasized), let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            font = UIFont(descriptor: descriptor, size: font.pointSize)
        }
        return font
    }
}
