import SwiftUI
import UIKit

struct AnnotationMarkdownText: View {
    let content: String
    let size: CGFloat
    let language: String
    var blockFormatting = false
    /// Plain runs set after the content in the same paragraph, such as an exercise's instruction.
    var trailing: [AnnotationTrailingRun] = []
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    var body: some View {
        RubyAnnotationText(content: content, size: size * scale, language: language, blockFormatting: blockFormatting, trailing: trailing)
    }
}

struct AnnotationTrailingRun: Equatable {
    let text: String
    let language: String
    /// Supporting copy takes the secondary label color; otherwise the run keeps the reading ink.
    var secondary = false
}

@MainActor struct AnnotationMarkdownLayout {
    struct Ruby { let range: NSRange; let text: String }
    let attributed: NSAttributedString
    let rubies: [Ruby]

    init(content: String, size: CGFloat, language: String, blockFormatting: Bool = false, trailing: [AnnotationTrailingRun] = []) {
        let pattern = #"<ruby\b[^>]*>([\s\S]*?)<rt\b[^>]*>([\s\S]*?)</rt>([\s\S]*?)</ruby>"#
        let regex = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        let source = content as NSString
        var masked = content
        var tokens: [(String, String, String)] = []
        for (index, match) in regex.matches(in: content, range: NSRange(location: 0, length: source.length)).enumerated().reversed() {
            var token = "LEXIMORYRUBY\(index)TOKEN"
            while content.contains(token) { token += "X" }
            let base = Self.plain(source.substring(with: match.range(at: 1)) + source.substring(with: match.range(at: 3)))
            let pronunciation = Self.plain(source.substring(with: match.range(at: 2)))
            tokens.append((token, base, pronunciation))
            masked = (masked as NSString).replacingCharacters(in: match.range, with: token)
        }
        if blockFormatting {
            masked = masked.replacingOccurrences(of: #"(?m)^\s*[-*+] +"#, with: "• ", options: .regularExpression)
                .replacingOccurrences(of: #"\n[ \t]*\n+"#, with: "\n", options: .regularExpression)
        }
        let parsed = (try? AttributedString(markdown: masked, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(masked)
        let output = NSMutableAttributedString()
        let baseFont = LeximoryTypography.annotationUI(size, language: language)
        // Han in a Japanese annotation takes the Japanese face even when the text being read is English or
        // French. Japanese annotations always contain kana; Chinese ones never do.
        let japanese = language == "Japanese" || content.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            let text = String(parsed[run.range].characters)
            let displayed = intent.contains(.code) ? "[\(text)]" : text
            for segment in Self.scriptSegments(displayed) {
                // Bold Han and kana use a real bold face: 寒蝉端黑宋 Bold, or Leximory Serif JP Bold beside kana.
                let cjkBold = segment.cjk && intent.contains(.stronglyEmphasized)
                    && (!japanese || LeximoryTypography.japaneseBoldFace == "LeximorySerifJP-Bold")
                var font = segment.cjk ? LeximoryTypography.annotationUI(size, language: japanese ? "Japanese" : "Chinese", bold: cjkBold) : baseFont
                var traits: UIFontDescriptor.SymbolicTraits = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
                if intent.contains(.emphasized) { traits.insert(.traitItalic) }
                // CJK variants are separate families; keep explicit faces during matching.
                if !font.fontName.hasPrefix("ChillDuanHeiSong"), !font.fontName.hasPrefix("LeximorySerifJP"),
                   let descriptor = font.fontDescriptor.withSymbolicTraits(traits), !traits.isEmpty {
                    font = UIFont(descriptor: descriptor, size: size)
                }
                if intent.contains(.code) { font = LeximoryTypography.face("SourceCodePro-Medium", size: size * 0.85) }
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: LeximoryPalette.readingInkUI]
                if intent.contains(.stronglyEmphasized), !cjkBold, !font.fontDescriptor.symbolicTraits.contains(.traitBold) {
                    attributes[.strokeWidth] = -2.5
                }
                if intent.contains(.emphasized), !font.fontDescriptor.symbolicTraits.contains(.traitItalic) {
                    attributes[.obliqueness] = 0.15
                }
                if let link = run.link { attributes[.link] = link }
                output.append(NSAttributedString(string: segment.text, attributes: attributes))
            }
        }
        var rubies: [Ruby] = []
        // Replace in document order so canonical ranges include only baseline text.
        while let next = tokens.compactMap({ token, base, reading -> (NSRange, String, String)? in
            let range = (output.string as NSString).range(of: token)
            return range.location == NSNotFound ? nil : (range, base, reading)
        }).min(by: { $0.0.location < $1.0.location }) {
            output.replaceCharacters(in: next.0, with: next.1)
            rubies.append(Ruby(range: NSRange(location: next.0.location, length: next.1.utf16.count), text: next.2))
        }
        for run in trailing {
            let color: UIColor = run.secondary ? .secondaryLabel : LeximoryPalette.readingInkUI
            for segment in Self.scriptSegments(run.text) {
                let face = segment.cjk && run.language != "Japanese" ? "Chinese" : run.language
                output.append(NSAttributedString(string: segment.text, attributes: [
                    .font: LeximoryTypography.annotationUI(size, language: face), .foregroundColor: color
                ]))
            }
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = rubies.isEmpty ? 3 : size * 0.65
        output.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: output.length))
        if blockFormatting {
            let text = output.string as NSString
            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byParagraphs) { line, range, _, _ in
                let style = NSMutableParagraphStyle()
                style.lineSpacing = 3
                style.paragraphSpacing = 8
                if line?.hasPrefix("• ") == true {
                    style.headIndent = size * 0.9
                    style.tabStops = [NSTextTab(textAlignment: .left, location: size * 0.9)]
                }
                output.addAttribute(.paragraphStyle, value: style, range: range)
            }
        }
        self.attributed = output; self.rubies = rubies
    }

    static func scriptSegments(_ text: String) -> [(text: String, cjk: Bool)] {
        var result: [(text: String, cjk: Bool)] = []
        for character in text {
            let cjk = character.unicodeScalars.contains {
                (0x2E80...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) ||
                (0xFF00...0xFFEF).contains($0.value) || (0x20000...0x323AF).contains($0.value)
            }
            if let last = result.indices.last, result[last].cjk == cjk { result[last].text.append(character) }
            else { result.append((String(character), cjk)) }
        }
        return result
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"<rp\b[^>]*>[\s\S]*?</rp>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
    }
}

private struct RubyAnnotationText: UIViewRepresentable {
    let content: String
    let size: CGFloat
    let language: String
    let blockFormatting: Bool
    let trailing: [AnnotationTrailingRun]
    @Environment(\.browserWorkspace) private var workspace

    func makeUIView(context: Context) -> AnnotationRubyTextView {
        let view = AnnotationRubyTextView()
        view.tintColor = .systemBlue
        view.delegate = view
        view.isEditable = false; view.isScrollEnabled = false; view.backgroundColor = .clear
        view.textContainer.lineFragmentPadding = 0
        view.accessibilityIdentifier = "annotation-markdown-ruby"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }
    func updateUIView(_ view: AnnotationRubyTextView, context: Context) {
        view.workspace = workspace
        let layout = AnnotationMarkdownLayout(content: content, size: size, language: language, blockFormatting: blockFormatting, trailing: trailing)
        view.rubies = layout.rubies
        view.rubyFont = LeximoryTypography.annotationUI(size * 0.48, language: "Japanese")
        view.textContainerInset = UIEdgeInsets(top: layout.rubies.isEmpty ? 0 : view.rubyFont.lineHeight, left: 0, bottom: 0, right: 0)
        view.accessibilityIdentifier = layout.rubies.isEmpty ? "annotation-markdown" : "annotation-markdown-ruby"
        if !view.attributedText.isEqual(to: layout.attributed) { view.attributedText = layout.attributed }
        view.setNeedsLayout()
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AnnotationRubyTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}

private final class AnnotationRubyTextView: UITextView, UITextViewDelegate {
    weak var workspace: BrowserWorkspaceModel?
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        ReadingSelectionMenu.removeUnrelatedActions(from: builder)
    }
    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        let text = (textView.text ?? "") as NSString
        let native = ReadingSelectionMenu.copyAndLookupActions(suggestedActions)
        guard range.location <= text.length, range.length <= text.length - range.location else { return ReadingSelectionMenu.menu(children: native) }
        let search = ReadingSelectionMenu.searchAction(query: text.substring(with: range), perform: workspace.map { workspace in
            { [weak workspace] query in workspace?.search(query) }
        })
        return ReadingGlassMenu.present(from: textView, rect: textView.selectedTextRange.map { textView.firstRect(for: $0) } ?? .zero, elements: native + [search])
    }
    var rubies: [AnnotationMarkdownLayout.Ruby] = []
    var rubyFont = UIFont.systemFont(ofSize: 9)
    private var labels: [UILabel] = []
    override func layoutSubviews() {
        super.layoutSubviews()
        while labels.count < rubies.count {
            let label = UILabel(); label.isUserInteractionEnabled = false; label.isAccessibilityElement = false
            label.textAlignment = .center; label.textColor = .secondaryLabel
            addSubview(label); labels.append(label)
        }
        for (index, label) in labels.enumerated() {
            guard index < rubies.count else { label.isHidden = true; continue }
            let ruby = rubies[index]
            guard let start = position(from: beginningOfDocument, offset: ruby.range.location),
                  let end = position(from: start, offset: ruby.range.length), let range = textRange(from: start, to: end) else { label.isHidden = true; continue }
            let base = firstRect(for: range)
            label.isHidden = base.isEmpty
            label.text = ruby.text; label.font = rubyFont
            let width = max(base.width, label.sizeThatFits(.zero).width)
            label.frame = CGRect(x: base.midX - width / 2, y: base.minY - rubyFont.lineHeight,
                                 width: width, height: rubyFont.lineHeight)
        }
    }
}
