import SwiftUI
import Observation
import Auth
import Foundation
import Testing
import UIKit
import WebKit
import CoreText
import LeximoryCore
@testable import Leximory

@MainActor @Suite(.serialized) struct AnnotationPopoverInteractionTests {
    @Test func articleScrollDismissesTheAnchoredDefinition() async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: ReadingTextView(document: document, textID: article.id, jumpToEnd: false, onDefine: { _, _, _ in }))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await wait { reader(in: host.view)?.annotations.isEmpty == false }
        let view = try #require(reader(in: host.view))
        let word = try #require(view.annotations.first)
        let segment = try #require(view.segments(for: word.range).first)
        view.activateAnnotation(at: CGPoint(x: segment.midX, y: segment.midY))
        try await wait { host.presentedViewController?.isBeingPresented == false }
        let closing = try #require(host.presentedViewController as? AnnotationPopoverController)

        #expect(view.accessibilityScroll(.down))
        try await wait { host.presentedViewController == nil }
        #expect(closing.isClosing)
    }

    enum SnapshotChange: CaseIterable { case annotations, prose, proseAndHeader }

    @Test(arguments: SnapshotChange.allCases) func annotationSnapshotKeepsTheViewportAndRevealsEachNewRangeOnce(change: SnapshotChange) async throws {
        let article = FixtureArticle.samples[0], annotated = try article.document()
        let rewritten = change != .annotations
        let originalHeader = change == .proseAndHeader ? article : nil
        let updatedHeader = originalHeader.map { article in
            FixtureArticle(id: article.id, title: "Noticing the small things", subtitle: article.subtitle,
                           resource: article.resource, topics: ["观察", "语言"])
        }
        var plain = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(annotated)) as? [String: Any])
        let blocks = try #require(plain["blocks"] as? [[String: Any]])
        plain["revision"] = String(repeating: "1", count: 64)
        plain["blocks"] = blocks.map { row in
            var block = row
            if rewritten, block["displayText"] as? String == "A quiet page, a little time, and a word that stays with you." {
                block["displayText"] = "A quiet page — a little time, and a word that stays with you."
            }
            if let id = block["id"] as? String { block["id"] = "pending-" + id }
            block["spans"] = (block["spans"] as? [[String: Any]])?.filter { $0["kind"] as? String != "definition" }
            return block
        }
        let pending = try JSONDecoder().decode(ReadingDocument.self, from: JSONSerialization.data(withJSONObject: plain))
        func root(_ document: ReadingDocument, header: FixtureArticle?, bottomObstruction: CGFloat = 0) -> some View {
            ReadingTextView(document: document, article: header, textID: article.id, jumpToEnd: false,
                            bottomObstruction: bottomObstruction, onDefine: { _, _, _ in })
                .environment(\.scenePhase, .active)
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: root(pending, header: originalHeader))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 560)
        window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await wait { (reader(in: host.view)?.textStorage.length ?? 0) > 0 }
        let view = try #require(reader(in: host.view))
        let bank = (view.text as NSString).range(of: "bank")
        view.selectedRange = bank
        let bankRect = try #require(view.segments(for: bank).first)
        view.setContentOffset(CGPoint(x: 0, y: bankRect.minY), animated: false)
        let offset = view.contentOffset
        let originalText = view.attributedText.copy() as? NSAttributedString
        let edits = TextStorageEditProbe(view: view)
        let observation = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                                  object: view.textStorage, queue: .main) { _ in
            MainActor.assumeIsolated { edits.record() }
        }
        defer { NotificationCenter.default.removeObserver(observation) }

        host.rootView = root(annotated, header: updatedHeader)
        try await wait { !view.annotations.isEmpty }
        view.layoutIfNeeded()
        #expect(reader(in: host.view) === view)
        let expected = ReaderLayout(document: annotated, openingTitleInHeader: updatedHeader?.title, showsNotices: false).text
        let updatedBank = (expected as NSString).range(of: "bank")
        #expect(view.text == expected)
        #expect(view.selectedRange == updatedBank)
        if rewritten {
            #expect(!edits.ranges.isEmpty)
            #expect(edits.ranges.allSatisfy { NSMaxRange($0) <= updatedBank.location })
        } else {
            #expect(view.attributedText == originalText)
            #expect(edits.ranges.isEmpty)
        }
        let rect = try #require(view.segments(for: updatedBank).first)
        #expect(abs((rect.minY - view.contentOffset.y) - (bankRect.minY - offset.y)) < 2)
        let hit = try #require(view.annotation(at: CGPoint(x: rect.midX, y: rect.midY)))
        #expect(hit.occurrence.range == updatedBank)
        #expect(hit.occurrence.selection.revision == annotated.revision)
        #expect(hit.occurrence.definition.definition == "The land beside a river.")
        #expect(hit.rect == rect)
        let updatedOffset = view.contentOffset
        let firstReveal = view.layer.sublayers?.filter { $0.animation(forKey: "reveal") != nil } ?? []
        if !UIAccessibility.isReduceMotionEnabled {
            #expect(!firstReveal.isEmpty)
            let color = LeximoryPalette.annotationUnderlineUI.resolvedColor(with: view.traitCollection).cgColor
            #expect(firstReveal.allSatisfy { $0.bounds.height == 2 && ($0 as? CAShapeLayer)?.fillColor == color })
        }

        host.rootView = root(annotated, header: updatedHeader, bottomObstruction: 40)
        try await wait { view.contentInset.bottom == 40 }
        #expect(view.layer.sublayers?.filter { $0.animation(forKey: "reveal") != nil } == firstReveal)
        #expect(view.contentOffset == updatedOffset)
    }

    @MainActor private final class TextStorageEditProbe {
        weak var view: RubyTextView?
        var ranges: [NSRange] = []

        init(view: RubyTextView) { self.view = view }

        func record() {
            if let view { ranges.append(view.textStorage.editedRange) }
        }
    }

    private func reader(in view: UIView) -> RubyTextView? {
        (view as? RubyTextView) ?? view.subviews.lazy.compactMap { reader(in: $0) }.first
    }

    @Test func clearingEbookSelectionAnimatesTheDismissal() async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: article.id)
        let state = AnnotationPopoverProbe(item: DefinitionPresentation(source: .article(selection), definition: Definition(lemma: "word", definition: "Saved meaning")))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: AnnotationPopoverProbeView(state: state))
        window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await wait { host.presentedViewController?.isBeingPresented == false }
        let closing = try #require(host.presentedViewController as? AnnotationPopoverController)
        state.item = nil
        if !UIAccessibility.isReduceMotionEnabled {
            try await wait { closing.isBeingDismissed }
            #expect(closing.transitionCoordinator?.isAnimated == true)
        }
        try await wait { host.presentedViewController == nil }
    }
    private func wait(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !predicate(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(predicate())
    }
    @Test func nativeEntranceStartsImmediatelyAndAcceptsDismissalWhileOpening() async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: article.id)
        let meaning = Definition(lemma: "word", definition: "The saved meaning")
        let state = AnnotationPopoverProbe(item: DefinitionPresentation(source: .article(selection), definition: meaning))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: AnnotationPopoverProbeView(state: state))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844); window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await wait { host.presentedViewController?.view.window === window }
        let opening = try #require(host.presentedViewController as? AnnotationPopoverController)
        if !UIAccessibility.isReduceMotionEnabled {
            #expect(opening.isBeingPresented)
            #expect(opening.transitionCoordinator?.isAnimated == true)
        }
        var dismissed = false
        opening.dismiss(animated: true) { dismissed = true }
        state.item = DefinitionPresentation(source: .article(selection), definition: meaning)
        try await wait { dismissed }
        try await wait { host.presentedViewController !== opening && host.presentedViewController?.view.window === window }
        #expect(state.item != nil)
        host.presentedViewController?.dismiss(animated: false)
    }
    @Test(arguments: [false, true]) func articleTapDuringDismissalOpensTheLatestWord(sameWord: Bool) async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: ReadingTextView(document: document, textID: article.id, jumpToEnd: false, onDefine: { _, _, _ in }))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844); window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(150)); host.view.layoutIfNeeded()
        func reader(in view: UIView) -> RubyTextView? { (view as? RubyTextView) ?? view.subviews.lazy.compactMap { reader(in: $0) }.first }
        let view = try #require(reader(in: host.view))
        let first = try #require(view.annotations.first)
        let next = sameWord ? first : try #require(view.annotations.dropFirst().first)
        let initial = try #require(view.segments(for: first.range).first)
        let target = try #require(view.segments(for: next.range).first)
        view.activateAnnotation(at: CGPoint(x: initial.midX, y: initial.midY))
        try await Task.sleep(for: .milliseconds(100))
        try await wait { host.presentedViewController?.isBeingPresented == false }
        let closing = try #require(host.presentedViewController as? AnnotationPopoverController)
        var dismissed = false
        closing.dismiss(animated: true) { dismissed = true }
        #expect(closing.isBeingDismissed)
        view.activateAnnotation(at: CGPoint(x: initial.midX, y: initial.midY))
        view.activateAnnotation(at: CGPoint(x: target.midX, y: target.midY))
        try await wait { dismissed }
        try await wait { host.presentedViewController !== closing && host.presentedViewController?.view.window === window }
        let reopened = try #require(host.presentedViewController as? AnnotationPopoverController)
        #expect(reopened !== closing)
        #expect(reopened.view.window === window)
        func text(in view: UIView) -> [String] { (view as? UITextView).map { [$0.text ?? ""] } ?? view.subviews.flatMap { text(in: $0) } }
        #expect(text(in: reopened.view).contains(next.definition.definition))
        reopened.dismiss(animated: false)
    }

    @Test(arguments: [false, true]) func ebookRetapDuringDismissalSurvivesTheOldDismissalCallback(cancelled: Bool) async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: article.id)
        let definition = Definition(lemma: "word", definition: "The saved meaning")
        func item() -> DefinitionPresentation { DefinitionPresentation(source: .article(selection), definition: definition) }
        let state = AnnotationPopoverProbe(item: item())
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: AnnotationPopoverProbeView(state: state))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844); window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(200))
        try await wait { host.presentedViewController?.isBeingPresented == false }
        let closing = try #require(host.presentedViewController as? AnnotationPopoverController)
        var dismissed = false
        closing.dismiss(animated: true) { dismissed = true }
        #expect(closing.isBeingDismissed)
        state.item = item()
        if cancelled {
            try await Task.sleep(for: .milliseconds(20))
            state.item = nil
        }
        try await wait { dismissed }
        if cancelled {
            try await wait { host.presentedViewController == nil }
            #expect(state.item == nil)
            return
        }
        try await wait { host.presentedViewController !== closing && host.presentedViewController?.view.window === window }
        #expect(state.item != nil)
        let reopened = try #require(host.presentedViewController as? AnnotationPopoverController)
        #expect(reopened !== closing)
        #expect(reopened.view.window === window)
        reopened.dismiss(animated: false)
    }
}

@MainActor @Observable private final class AnnotationPopoverProbe {
    var item: DefinitionPresentation?
    init(item: DefinitionPresentation) { self.item = item }
}

private struct AnnotationPopoverProbeView: View {
    @Bindable var state: AnnotationPopoverProbe
    var body: some View {
        Color.white.background {
            AnnotationPopover(item: $state.item, anchor: CGRect(x: 150, y: 300, width: 40, height: 22), client: nil, language: "English")
        }
    }
}

@MainActor @Suite(.serialized) struct NativeTextSelectionTests {
    @Test(arguments: [DynamicTypeSize.large, .accessibility3], [false, true])
    func definitionBodyMatchesStandaloneAnnotationScaling(typeSize: DynamicTypeSize, topTray: Bool) async throws {
        let document = try FixtureArticle.samples[0].document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document,
                                                                     textID: TextID(rawValue: "scaling-test"))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let host = UIHostingController(rootView: VStack {
            DefinitionView(item: DefinitionPresentation(source: .article(selection),
                                                       definition: Definition(lemma: "word", definition: "Reader definition")),
                           client: nil, language: "English", isPopover: false, topTrayHeight: topTray ? 500 : nil)
                .frame(height: 500)
            AnnotationMarkdownText(content: "Standalone definition", size: topTray ? 16 : 17, language: "English")
        }.environment(\.horizontalSizeClass, .compact).environment(\.dynamicTypeSize, typeSize))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(250))
        host.view.layoutIfNeeded()
        func textViews(in view: UIView) -> [UITextView] {
            (view as? UITextView).map { [$0] } ?? view.subviews.flatMap { textViews(in: $0) }
        }
        let views = textViews(in: host.view)
        func font(for text: String) throws -> UIFont {
            let view = try #require(views.first { $0.attributedText.string == text })
            return try #require(view.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        }
        let reader = try font(for: "Reader definition")
        let standalone = try font(for: "Standalone definition")
        #expect(abs(reader.pointSize - standalone.pointSize) < 0.01)
        if typeSize.isAccessibilitySize { #expect(reader.pointSize > 30) }
    }

    @Test(arguments: [false, true])
    func dictionaryIconStaysInNativeMenuAndOutOfCustomRail(command: Bool) async throws {
        let dictionary: UIMenuElement = command
            ? UICommand(title: "Look Up", action: NSSelectorFromString("_define:"))
            : UIAction(title: "Look Up") { _ in }
        let elements = ReadingSelectionMenu.copyAndLookupActions([UIMenu(children: [dictionary])])
        #expect(elements.first === dictionary)
        #expect(dictionary.title == "辞典")
        #expect(dictionary.image != nil)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        let source = controller.view!
        defer {
            ReadingGlassMenu.dismiss(from: source)
            window.isHidden = true
            previous?.makeKey()
        }
        ReadingGlassMenu.present(from: source, rect: CGRect(x: 100, y: 300, width: 60, height: 24), elements: elements)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        window.layoutIfNeeded()
        func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
        let button = try #require(descendants(window).first { $0.accessibilityIdentifier == "reading-selection-辞典" } as? UIButton)
        #expect(button.accessibilityLabel == "辞典")
        #expect(descendants(button).compactMap { $0 as? UIImageView }.allSatisfy { $0.image == nil })
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func selectionStaysBlueInsideNeutralSheets(appearance: UIUserInterfaceStyle) async throws {
        let document = try FixtureArticle.samples[0].document()
        let editor = BrowserAddressEditor()
        let content = VStack {
            TextField("标题", text: .constant("Field notes")).tint(.blue)
            BrowserAddressField(address: "猫 A", editor: editor, submit: {}).frame(height: 48)
            ReadingTextView(document: document, textID: TextID(rawValue: "selection-test"), jumpToEnd: false, onDefine: { _, _, _ in })
                .frame(height: 300)
            AnnotationMarkdownText(content: "A quiet forest", size: 17, language: "English")
        }.leximorySheetStyle()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = appearance
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let host = UIHostingController(rootView: content)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            editor.field?.wantsFocus = false
            editor.field?.resignFirstResponder()
            window.isHidden = true
            previous?.makeKey()
        }
        try await Task.sleep(for: .milliseconds(200))
        host.view.layoutIfNeeded()
        func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
        let textControls = descendants(host.view).filter { $0 is UITextField || $0 is UITextView }
        #expect(textControls.count >= 4)
        for view in textControls {
            let actual = view.tintColor.resolvedColor(with: view.traitCollection)
            let expected = UIColor.systemBlue.resolvedColor(with: view.traitCollection)
            func components(_ color: UIColor) -> [CGFloat] {
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                #expect(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
                return [red, green, blue, alpha]
            }
            #expect(zip(components(actual), components(expected)).allSatisfy { abs($0 - $1) < 0.001 },
                    "Native selection tint for \(type(of: view))")
        }
    }
}

@MainActor struct ReaderNativeTests {
    @Test func underlineBreaksAtDescendersEvenWhenAGapCrossesItsEnds() {
        let span: ClosedRange<CGFloat> = 11...91
        // A descender just left of the first letter used to make an inverted range and crash.
        #expect(EbookPDFPreannotation.underlinePieces(span, around: [8...14, 40...44, 88...95]) == [14...40, 44...88])
        #expect(EbookPDFPreannotation.underlinePieces(span, around: [5...100]).isEmpty)
        #expect(EbookPDFPreannotation.underlinePieces(span, around: [11.1...20, 90.9...93]) == [20...90.9])
        #expect(EbookPDFPreannotation.underlinePieces(span, around: []) == [span])
    }
    @Test func articleMarksRefreshForDarkAppearanceWithoutScrolling() async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: ReadingTextView(document: document, textID: article.id, jumpToEnd: false, onDefine: { _, _, _ in }))
        window.overrideUserInterfaceStyle = .light
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844); window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(150)); host.view.layoutIfNeeded()
        func reader(in view: UIView) -> RubyTextView? { (view as? RubyTextView) ?? view.subviews.lazy.compactMap { reader(in: $0) }.first }
        let view = try #require(reader(in: host.view))
        let marker = try #require(view.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first { $0.path != nil })
        let light = try #require(marker.fillColor), path = marker.path?.boundingBox, offset = view.contentOffset
        #expect(light == LeximoryPalette.annotationUnderlineUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).cgColor)
        window.overrideUserInterfaceStyle = .dark
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while marker.fillColor == light, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        let dark = UIColor(cgColor: try #require(marker.fillColor))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #expect(dark.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(abs(red - 142.0 / 255) < 0.001)
        #expect(abs(green - 154.0 / 255) < 0.001)
        #expect(abs(blue - 98.0 / 255) < 0.001)
        #expect(abs(alpha - 0.75) < 0.001)
        #expect(marker.path?.boundingBox == path)
        #expect(view.contentOffset == offset)
        let word = try #require(view.annotations.first)
        let segment = try #require(view.segments(for: word.range).first)
        let outline = try #require(marker.path)
        #expect(outline.contains(CGPoint(x: segment.midX, y: segment.maxY - 2)))
        #expect(!outline.contains(CGPoint(x: segment.midX, y: segment.maxY - 3.5)))
        #expect(!outline.contains(CGPoint(x: segment.midX, y: segment.maxY - 0.5)))
        view.highlightAnnotation(word.tag)
        let press = view.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first { $0 !== marker && $0.path != nil }
        #expect(abs((press?.fillColor?.alpha ?? 0) - 0.24) < 0.001)
        window.overrideUserInterfaceStyle = .light
        try await Task.sleep(for: .milliseconds(30))
        #expect(marker.fillColor == light)
    }

    @Test func staticAnnotationUsesNativeAnchoredPopoverOnPhone() async throws {
        let article = FixtureArticle.samples[0], document = try article.document()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: ReadingTextView(document: document, textID: article.id, jumpToEnd: false, onDefine: { _, _, _ in
            Issue.record("Static definitions should open locally through the native popover")
        }))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(150)); host.view.layoutIfNeeded()
        func reader(in view: UIView) -> RubyTextView? { (view as? RubyTextView) ?? view.subviews.lazy.compactMap { reader(in: $0) }.first }
        let view = try #require(reader(in: host.view)), occurrence = try #require(view.annotations.first)
        let segment = try #require(view.segments(for: occurrence.range).first)
        view.scrollRectToVisible(segment.insetBy(dx: 0, dy: -100), animated: false)
        view.activateAnnotation(at: CGPoint(x: segment.midX, y: segment.midY))
        let opening = try #require(host.presentedViewController as? AnnotationPopoverController)
        if !UIAccessibility.isReduceMotionEnabled { #expect(opening.transitionCoordinator?.isAnimated == true) }
        try await Task.sleep(for: .milliseconds(250))
        let controller = try #require(host.presentedViewController as? AnnotationPopoverController)
        let popover = try #require(controller.popoverPresentationController)
        #expect(popover.sourceView === view)
        #expect(popover.sourceRect == segment)
        #expect(popover.popoverBackgroundViewClass == nil)
        #expect(controller.adaptivePresentationStyle(for: popover, traitCollection: view.traitCollection) == .none)
        let bubble = controller.view.convert(controller.view.bounds, to: window)
        let word = view.convert(segment, to: window)
        #expect(!bubble.intersects(word), "bubble=\(bubble), word=\(word), intersection=\(bubble.intersection(word)), preferred=\(controller.preferredContentSize), arrow=\(popover.arrowDirection.rawValue), style=\(popover.presentationStyle.rawValue)")
        #expect(controller.preferredContentSize.height > 120)
        #expect(controller.preferredContentSize.width <= 400)
        controller.dismiss(animated: false)
    }

    @Test func fittedAnnotationUsesAvailableHeightBeforeScrolling() async throws {
        let document = try FixtureArticle.samples[0].document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: TextID(rawValue: "fit"))
        let definition = Definition(lemma: "word", definition: String(repeating: "One compact line.\n", count: 16))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: DefinitionView(item: DefinitionPresentation(source: .article(selection), definition: definition), client: nil, language: "English", isPopover: true)
            .frame(width: 400, height: 720, alignment: .top))
        window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        try await Task.sleep(for: .milliseconds(200)); host.view.layoutIfNeeded()
        func scrolling(in view: UIView) -> [UIScrollView] {
            (view as? UIScrollView).map { $0.isScrollEnabled ? [$0] : [] } ?? view.subviews.flatMap { scrolling(in: $0) }
        }
        #expect(scrolling(in: host.view).isEmpty)
    }

    @Test(arguments: [180.0, 650.0]) func nativeAnnotationChoosesTheSideThatFitsWithoutScrolling(anchorY: Double) async throws {
        let document = try FixtureArticle.samples[0].document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: TextID(rawValue: "fit"))
        let definition = Definition(lemma: "word", definition: String(repeating: "One compact line.\n", count: 12))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844); window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        host.view.layoutIfNeeded()
        let controller = AnnotationPopoverController(rootView: AnyView(EmptyView()))
        controller.setContent(AnyView(DefinitionView(item: DefinitionPresentation(source: .article(selection), definition: definition), client: nil, language: "English", isPopover: true)),
                              sourceView: host.view, sourceRect: CGRect(x: 170, y: anchorY, width: 40, height: 22))
        host.present(controller, animated: false)
        try await Task.sleep(for: .milliseconds(200)); controller.view.layoutIfNeeded()
        let popover = try #require(controller.popoverPresentationController)
        #expect(popover.arrowDirection == (anchorY < 400 ? .up : .down))
        func scrolling(in view: UIView) -> [UIScrollView] {
            (view as? UIScrollView).map { $0.isScrollEnabled ? [$0] : [] } ?? view.subviews.flatMap { scrolling(in: $0) }
        }
        #expect(scrolling(in: controller.view).isEmpty)
        controller.dismiss(animated: false)
    }

    @Test func metadataEditsRefreshTheExistingReaderHeader() async throws {
        let document = try FixtureArticle.samples[0].document()
        let original = FixtureArticle(id: TextID(rawValue: "metadata-test"), title: "Original title", subtitle: "", resource: "reader", topics: ["Before"], coverEmoji: "🌿")
        let edited = FixtureArticle(id: original.id, title: "Updated title", subtitle: "", resource: "reader", topics: ["After"], coverEmoji: "📖")
        func reader(_ article: FixtureArticle) -> ReadingTextView {
            ReadingTextView(document: document, article: article, textID: article.id, jumpToEnd: false, onDefine: { _, _, _ in })
        }
        func textView(in view: UIView) -> RubyTextView? {
            if let reader = view as? RubyTextView { return reader }
            return view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; previous?.makeKey() }
        let host = UIHostingController(rootView: reader(original))
        window.rootViewController = host
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        let view = try #require(textView(in: host.view))
        let header = try #require(view.headerView)
        let before = tapPixels(header)
        let body = view.attributedText.string
        view.selectedRange = NSRange(location: 10, length: 4)
        view.setContentOffset(CGPoint(x: 0, y: 500), animated: false)
        let offset = view.contentOffset
        host.rootView = reader(edited)
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        #expect(textView(in: host.view) === view)
        #expect(view.headerView === header)
        #expect(pixelDifference(before, tapPixels(header)) > 0.005)
        #expect(view.attributedText.string == body)
        #expect(view.selectedRange == NSRange(location: 10, length: 4))
        #expect(abs(view.contentOffset.y - offset.y) < 1)
    }

    @Test func reviewCatKeepsItsLeftwardPoseAfterStoppingResizingAndNearbyTaps() throws {
        let driver = ReviewCatDriver()
        driver.resize(CGSize(width: 800, height: 600), lawn: CGRect(x: 0, y: 0, width: 800, height: 600))
        driver.move(to: CGPoint(x: 300, y: 360), reduceMotion: false)
        driver.finish(try #require(driver.journey?.id))
        driver.resize(CGSize(width: 600, height: 400), lawn: CGRect(x: 0, y: 0, width: 600, height: 400))
        driver.move(to: CGPoint(x: 226, y: 241), reduceMotion: false)
        let resting = driver.sample(at: Date())
        #expect(driver.journey == nil)
        #expect(resting.position == CGPoint(x: 225, y: 240))
        #expect(resting.facingLeft)
        let nose = CGPoint(x: 1, y: 0).applying(resting.spriteTransform)
        #expect(nose.x < 0 && nose.y > 0)
        driver.move(to: CGPoint(x: 200, y: 180), reduceMotion: true)
        let instant = driver.sample(at: Date())
        #expect(instant.position == CGPoint(x: 200, y: 180))
        #expect(instant.facingLeft)
        #expect(CGPoint(x: 1, y: 0).applying(instant.spriteTransform).y < 0)
    }

    private func tapFrame(_ view: UIView) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { view.layer.render(in: $0.cgContext) }
    }

    private func tapPixels(_ view: UIView) -> [UInt8] {
        let image = tapFrame(view).cgImage!
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return pixels
    }

    private func pixelDifference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) / 255
    }

    @Test func compactTapBurstsPreserveBookEdgeSemantics() async throws {
        let url = try #require(Bundle.main.url(forResource: "ebook-reader", withExtension: "html"))
        let html = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(html.range(of: "function compactTapActions("))
        let end = try #require(html.range(of: "// A tap burst advances"))
        let web = WKWebView()
        let navigation = EbookTestNavigation(); web.navigationDelegate = navigation
        try await navigation.load(web, html: "<html><head><script>let rendition;" + html[start.lowerBound..<end.lowerBound] + "</script></head><body></body></html>")
        let checked = try await web.callAsyncJavaScript("""
            let checked = 0;
            for (let total = 1; total <= 7; total++) for (let page = 0; page < total; page++) {
              for (let back = 0; back <= page; back++) for (let ahead = 0; ahead < total - page; ahead++) {
                rendition = {manager: {settings:{axis:'vertical'}, layout:{divisor:1},
                  views:{first:()=>({section:{prev:()=>null}}),last:()=>({section:{next:()=>null}})}}};
                const location = {start:{displayed:{page:back+1,total:back+ahead+1}},end:{displayed:{page:back+1,total:back+ahead+1}}};
                for (let bits = 0; bits < 256; bits++) {
                  const actions = Array.from({length:8}, (_,i)=>bits & (1<<i) ? 'next' : 'previous');
                  const apply = sequence => sequence.reduce((p,action)=>Math.max(0,Math.min(total-1,p+(action==='next'?1:-1))),page);
                  const compacted = compactTapActions(actions,location);
                  if (apply(actions) !== apply(compacted)) throw Error(JSON.stringify({total,page,back,ahead,actions,compacted}));
                  checked++;
                }
              }
            }
            return checked;
            """, arguments: [:], in: nil, contentWorld: .page) as? Int
        #expect(try #require(checked) > 50000)
    }

    @Test func diagnosticNoticesCanBeHiddenWithoutLosingFallbackText() throws {
        let document = try FixtureArticle.samples[0].document()
        let layout = ReaderLayout(document: document, showsNotices: false)
        #expect(layout.notices.isEmpty)
        #expect(!layout.text.contains("Malformed definition shown as plain text"))
        #expect(layout.text.contains("unfinished"))
        for entry in layout.entries {
            #expect((layout.text as NSString).substring(with: entry.documentRange) == entry.block.displayText)
        }
    }
    @Test func wrappedAnnotationUsesSeparateTightSegmentsAndReflows() throws {
        let text = "Before we walked along the winding river bank together after the rain."
        let marked = "walked along the winding river bank together"
        let local = (text as NSString).range(of: marked)
        let payload: [String: Any] = ["version": 1, "revision": String(repeating: "0", count: 64), "source": text,
            "blocks": [["id": "wrapped", "kind": "paragraph", "sourceRange": ["location": 0, "length": text.utf16.count],
                "displayText": text, "spans": [["kind": "definition", "range": ["location": local.location, "length": local.length],
                    "lemma": "walk", "definition": "沿着河岸走。"]]]]]
        let document = try JSONDecoder().decode(ReadingDocument.self, from: JSONSerialization.data(withJSONObject: payload))
        try document.validate()
        let layout = ReaderLayout(document: document)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIViewController()
        let view = RubyTextView(frame: CGRect(x: 0, y: 0, width: 220, height: 600), textContainer: nil)
        window.rootViewController?.view.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        view.textContainer.lineFragmentPadding = 0
        view.readingLayout = layout
        view.annotations = layout.annotations(textID: TextID(rawValue: "fixture"), revision: document.revision)
        view.attributedText = ReaderAttributes.build(layout: layout)
        view.invalidateReaderGeometry(); view.layoutIfNeeded()
        let occurrence = try #require(view.annotations.first)
        let segments = view.segments(for: occurrence.range)
        #expect(segments.count >= 2)
        #expect(Set(segments.map(\.minY)).count == segments.count)
        for segment in segments {
            #expect(segment.minX >= view.textContainerInset.left - 1)
            #expect(segment.maxX <= view.bounds.width - view.textContainerInset.right + 1)
            #expect(segment.height > 0 && segment.height < 60)
        }
        #expect(try #require(segments.last).width < view.bounds.width - 44)
        #expect(view.annotation(tag: occurrence.tag)?.selection.text == marked)
        let secondLine = try #require(segments.dropFirst().first)
        let point = CGPoint(x: secondLine.midX, y: secondLine.midY)
        let hit = try #require(view.annotation(at: point))
        #expect(hit.occurrence.selection == occurrence.selection)
        #expect(hit.rect == secondLine)
        var presented: CGRect?
        view.openAnnotation = { _, rect in presented = rect }
        view.activateAnnotation(at: point)
        #expect(presented == secondLine) // Activation must be synchronous and retain the tapped line.

        view.frame.size.width = 420; view.setNeedsLayout(); view.layoutIfNeeded()
        let wider = view.segments(for: occurrence.range)
        #expect(wider.count < segments.count)
        #expect(view.annotation(tag: occurrence.tag)?.selection == occurrence.selection)
    }
    @Test func ebookSanitizerRemovesExecutableContentAndPreservesProse() async throws {
        let url = try #require(Bundle.main.url(forResource: "ebook-reader", withExtension: "html"))
        let html = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(html.range(of: "function sanitizeDocument("))
        let end = try #require(html.range(of: "function proseCSS("))
        let web = WKWebView()
        let navigation = EbookTestNavigation()
        web.navigationDelegate = navigation
        try await navigation.load(web, html: "<html><head><script>" + html[start.lowerBound..<end.lowerBound] + "</script></head><body></body></html>")
        let source = "<html xmlns='http://www.w3.org/1999/xhtml'><body onload='alert(1)'><script>alert(1)</script><iframe srcdoc='unsafe'/><p><em>Keep this prose</em><a href='java&#10;script:alert(1)'>link</a></p></body></html>"
        let result = try await web.callAsyncJavaScript("return sanitizeDocument(source)", arguments: ["source": source], in: nil, contentWorld: .page) as? String
        let sanitized = try #require(result)
        #expect(sanitized.contains("<em>Keep this prose</em>"))
        #expect(!sanitized.contains("script"))
        #expect(!sanitized.contains("onload"))
        #expect(!sanitized.contains("iframe"))
        #expect(!sanitized.contains("href="))
        let svg = try await web.callAsyncJavaScript("return sanitizeDocument(source, true)", arguments: ["source": "<svg xmlns='http://www.w3.org/2000/svg' onload='alert(1)'><script>alert(1)</script><circle r='12'/></svg>"], in: nil, contentWorld: .page) as? String
        #expect(svg?.contains("circle") == true)
        #expect(svg?.contains("script") == false)
        #expect(svg?.contains("onload") == false)
    }
    @Test func darkReadingInkAndEbookPaperRetainTheirAuthoredColors() throws {
        let traits = UITraitCollection(userInterfaceStyle: .dark)
        let surfaces: [(UIColor, UInt32)] = [
            (LeximoryPalette.readingInkUI, 0xCECDC3)
        ]
        for (color, expected) in surfaces {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            #expect(color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha))
            let actual = UInt32((red * 255).rounded()) << 16 | UInt32((green * 255).rounded()) << 8 | UInt32((blue * 255).rounded())
            #expect(actual == expected)
        }
        #expect(EbookAppearance.paper.colors(dark: true).ink == "#cecdc3")
        #expect(EbookAppearance.paper.colors(dark: true).paper == "#100f0f")
        #expect(ReadingSelectionMenu.lookupImage != nil)
    }
    @Test(arguments: [(CGPoint(x: -12, y: 10), true), (CGPoint(x: 12, y: -10), true),
                      (CGPoint(x: -10, y: 12), false), (CGPoint.zero, false)])
    func pageDragUsesTheFingerTravelForDirection(translation: CGPoint, expected: Bool) {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let reader = EbookReaderState(); reader.ready = true; reader.atStart = false; reader.atEnd = false
        let turns = EPUBPageTurn(web: web, reader: reader)
        defer { turns.stop() }
        let begins = turns.claimDrag(translation: translation, velocity: .zero)
        #expect(begins == expected)
    }

    @Test(.serialized, arguments: [false, true].flatMap { advancing in
        [false, true].flatMap { rtl in
            ([nil, 1.5, -2] as [Double?]).map { (advancing, rtl, $0) }
        }
    })
    func swipeTracksSmallDragsBeforeDestinationRendering(advancing: Bool, rightToLeft: Bool, releaseVelocity: Double?) async throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene); window.frame = host.bounds
        let controller = UIViewController(); window.rootViewController = controller
        controller.view.addSubview(host); window.makeKeyAndVisible()
        let web = WKWebView(frame: host.bounds); host.addSubview(web)
        let reader = EbookReaderState(); reader.ready = true; reader.rightToLeft = rightToLeft; reader.location = "origin"
        let turns = EPUBPageTurn(web: web, reader: reader)
        defer { turns.stop(); window.isHidden = true }
        let navigation = EbookTestNavigation(); web.navigationDelegate = navigation
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".html")
        defer { try? FileManager.default.removeItem(at: fixture) }
        try await navigation.load(web, file: fixture, html: """
            <html><body style="margin:0;background:#d07050;color:#192024;font:24px serif">
            <script>
            const paintPage = action => {
                document.body.style.background = action === 'next' ? '#2060d0' : action === 'previous' ? '#207040' : '#d07050';
                document.querySelector('p').textContent = action === 'next' ? 'The actual next page.' : action === 'previous' ? 'The actual previous page.' : 'Rendered prose stays visible while the next page is delayed.';
            };
            window.readerPreviewLocation = () => 'origin';
            window.readerPreloadConfiguration = () => ({base64:'', location:'origin', fonts:{}, theme:{}, bookmarks:[]});
            window.openBook = async () => {};
            let pageIndex = 0;
            window.readerPreloadState = () => ({});
            window.readerPreloadRestore = async () => { pageIndex = 0; paintPage('origin'); };
            window.readerPreloadStep = async advancing => {
                pageIndex += advancing ? 1 : -1;
                paintPage(advancing ? 'next' : 'previous');
                await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
                return String(pageIndex);
            };
            window.readerTurn = async action => { if (action === 'next' || action === 'previous') { await new Promise(resolve => { window.releaseSwipe = resolve; }); paintPage(action); } };
            </script>
            <p>Rendered prose stays visible while the next page is delayed.</p>
            </body></html>
            """)
        _ = try await web.callAsyncJavaScript("await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))", arguments: [:], in: nil, contentWorld: .page)
        await turns.prime()
        let forward = rightToLeft ? !advancing : advancing
        let sign: CGFloat = forward ? -1 : 1
        turns.beginTurn(advancing: advancing, forward: forward, translation: sign * 8)
        let sheets = host.subviews.filter { $0.subviews.first is UIImageView }
        #expect(sheets.count == 2, "Install rendered source sheets before any asynchronous destination work")
        let outgoing = try #require(advancing ? sheets.last : sheets.first)
        let incoming = try #require(advancing ? sheets.first : sheets.last)
        #expect((outgoing.subviews.first as? UIImageView)?.image != nil)
        let pinned = try #require((incoming.subviews.first as? UIImageView)?.image)
        #expect(pinned.pngData() != (outgoing.subviews.first as? UIImageView)?.image?.pngData(), "The incoming page must be the actual neighbor, never a duplicate of the current page")
        for distance in [CGFloat(8), 12, 24, 48] {
            turns.updateDrag(translation: sign * distance)
            let progress = distance / 400
            #expect(abs(outgoing.transform.tx - PageSlide.outgoingOffset(progress: progress, width: 400, forward: forward, advances: advancing)) < 0.00001)
            #expect(abs(incoming.transform.tx - PageSlide.incomingOffset(progress: progress, width: 400, forward: forward, advances: advancing)) < 0.00001)
        }
        // Let the renderer start but hold its result. The visible displacement
        // must already follow the finger while the preview promise is pending.
        var waiting = false
        for _ in 0..<50 {
            waiting = try await web.callAsyncJavaScript("return typeof window.releaseSwipe === 'function'", arguments: [:], in: nil, contentWorld: .page) as? Bool ?? false
            if waiting { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(waiting)
        if let releaseVelocity {
            let offset = outgoing.transform.tx
            turns.releaseDrag(velocity: CGFloat(releaseVelocity))
            try await Task.sleep(for: .milliseconds(80))
            #expect(abs(outgoing.transform.tx - offset) > 1, "Release motion must start while destination rendering is still blocked")
            #expect((incoming.subviews.first as? UIImageView)?.image === pinned)
            try await Task.sleep(for: .milliseconds(650))
            let committed = releaseVelocity > 0
            let endpoint = PageSlide.outgoingOffset(progress: committed ? 1 : 0, width: 400, forward: forward, advances: advancing)
            #expect(abs(outgoing.transform.tx - endpoint) < 0.001, "The slide must finish without waiting for WebKit")
            #expect(turns.claimDrag(translation: CGPoint(x: sign * 12, y: 10), velocity: .zero),
                "The page must remain grabbable while destination rendering is pending")
            turns.updateDrag(translation: sign * 48)
            turns.releaseDrag(velocity: CGFloat(releaseVelocity))
            _ = try await web.callAsyncJavaScript("window.releaseSwipe(true)", arguments: [:], in: nil, contentWorld: .page)
            for _ in 0..<100 {
                if host.subviews.allSatisfy({ $0 is WKWebView }) { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(host.subviews.allSatisfy { $0 is WKWebView }, "Remove the sheets once both motion and rendering have finished")
            return
        }
        let before = tapPixels(host)
        let offset = outgoing.transform.tx
        _ = try await web.callAsyncJavaScript("window.releaseSwipe(true)", arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .milliseconds(150))
        #expect((incoming.subviews.first as? UIImageView)?.image === pinned, "Incoming prose must remain pinned even when a different renderer result arrives")
        #expect(outgoing.transform.tx == offset, "Preview arrival must never catch up by jumping the page")
        #expect(pixelDifference(before, tapPixels(host)) < 0.002)
    }

    @Test func pageSlideLeafTravelsFullAndTheRevealedPageParallaxesShort() {
        let width: CGFloat = 400
        let inset = PageSlide.incomingInset * width
        #expect(PageSlide.progress(travel: 0, width: width) == 0)
        #expect(PageSlide.progress(travel: 100, width: width) == 0.25)
        // Going forward in an LTR book: the current page is the leaf and exits fully.
        #expect(PageSlide.outgoingOffset(progress: 0.5, width: width, forward: true, advances: true) == -200)
        // Its destination enters from the right but only ever travels the short inset.
        #expect(PageSlide.incomingOffset(progress: 0, width: width, forward: true, advances: true) == inset)
        #expect(abs(PageSlide.incomingOffset(progress: 1, width: width, forward: true, advances: true)) < 0.000001)
        // Going back in an LTR book: the previous page sweeps in fully from the left...
        #expect(PageSlide.incomingOffset(progress: 0, width: width, forward: false, advances: false) == -width)
        #expect(abs(PageSlide.incomingOffset(progress: 1, width: width, forward: false, advances: false)) < 0.000001)
        // ...while the current page underneath only parallaxes the short inset.
        #expect(PageSlide.outgoingOffset(progress: 0, width: width, forward: false, advances: false) == 0)
        #expect(abs(PageSlide.outgoingOffset(progress: 1, width: width, forward: false, advances: false) - inset) < 0.000001)
        for step in 0...10 {
            let p = CGFloat(step) / 10
            let reveal = abs(PageSlide.incomingOffset(progress: p, width: width, forward: true, advances: true))
            #expect(reveal <= inset + 0.000001)
            let parallax = abs(PageSlide.outgoingOffset(progress: p, width: width, forward: false, advances: false))
            #expect(parallax <= inset + 0.000001)
        }
    }
    @Test func pageSlideBrightnessRampsWithForwardShift() {
        let width: CGFloat = 400
        // At center there is no veil; the ramp is symmetric about center.
        #expect(PageSlide.veilAlpha(forwardOffset: 0, width: width) == 0)
        #expect(abs(PageSlide.veilAlpha(forwardOffset: width * PageSlide.incomingInset, width: width) - PageSlide.veilStrength) < 0.000001)
        #expect(abs(PageSlide.veilAlpha(forwardOffset: -width * PageSlide.incomingInset, width: width) - PageSlide.veilStrength) < 0.000001)
        #expect(PageSlide.veilAlpha(forwardOffset: width, width: width) == PageSlide.veilStrength)
        var previous: CGFloat = -1
        for step in 0...10 {
            let alpha = PageSlide.veilAlpha(forwardOffset: width * CGFloat(step) / 10, width: width)
            #expect(alpha >= previous)
            previous = alpha
        }
        #expect(PageSlide.veilDarkens(forwardOffset: 10))
        #expect(!PageSlide.veilDarkens(forwardOffset: -10))
    }
    @Test func pageSlideCommitsPastTheThresholdAndCancelsOnReverseRelease() {
        #expect(PageSlide.commits(progress: 0.5, velocity: 0))
        #expect(!PageSlide.commits(progress: 0.2, velocity: 0))
        #expect(PageSlide.commits(progress: 0.06, velocity: 0.5))
        #expect(!PageSlide.commits(progress: 0.85, velocity: -6))
    }
    @Test func readingMenuRemovesSelectAllAndKeepsCopy() {
        let select = UICommand(title: "全选", action: #selector(UIResponderStandardEditActions.selectAll(_:)))
        let copy = UICommand(title: "拷贝", action: #selector(UIResponderStandardEditActions.copy(_:)))
        let paste = UICommand(title: "粘贴", action: #selector(UIResponderStandardEditActions.paste(_:)))
        let children = ReadingSelectionMenu.copyAndLookupActions([select, paste, UIMenu(title: "", children: [select, copy])])
        #expect(children.count == 1)
        #expect((children.first as? UICommand)?.action == copy.action)
        #expect(children.first?.title == "复制")
        #expect(children.first?.accessibilityLabel == "复制")
    }
    @Test func sessionExpiryDoesNotTreatNetworkFailuresAsSignout() {
        #expect(AccountSession.requiresSignIn(AuthError.sessionMissing))
        #expect(!AccountSession.requiresSignIn(URLError(.notConnectedToInternet)))
        #expect(!AccountSession.requiresSignIn(CancellationError()))
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TEST_RUNNER_LEXIMORY_TEST_WRITE"] == "1" || ProcessInfo.processInfo.environment["LEXIMORY_TEST_WRITE"] == "1"))
    func liveGeneratedDefinitionAndOneVocabularySave() async throws {
        let environment = ProcessInfo.processInfo.environment
        let email = try #require(environment["LEXIMORY_TEST_EMAIL"] ?? environment["TEST_RUNNER_LEXIMORY_TEST_EMAIL"])
        let password = try #require(environment["LEXIMORY_TEST_PASSWORD"] ?? environment["TEST_RUNNER_LEXIMORY_TEST_PASSWORD"])
        let configuration = try #require(AppConfiguration.bundled)
        let session = AccountSession(configuration: configuration)
        try await session.signIn(email: email, password: password)
        let libraries = try await session.client.libraries().items
        let library = try #require(libraries.first(where: { $0.name.contains("AI,") }))
        let texts = try await session.client.texts(libraryID: library.id).items
        let article = try #require(texts.first(where: { $0.format == "article" }))
        let document = try await session.client.document(textID: article.id)
        let words = try NSRegularExpression(pattern: "[A-Za-z]{7,}")
        var selection: ReadingSelection?
        for block in document.blocks where block.kind == .paragraph {
            for word in words.matches(in: block.displayText, range: NSRange(location: 0, length: block.displayText.utf16.count)) {
                let embedded = block.spans.contains { span in
                    if case .definition = span.style { return NSIntersectionRange(span.range.nsRange, word.range).length > 0 }
                    return false
                }
                if !embedded {
                    selection = try document.selection(textID: TextID(rawValue: article.id), blockID: block.id,
                        range: UTF16Range(location: word.range.location, length: word.range.length))
                    break
                }
            }
            if selection != nil { break }
        }
        let occurrence = try #require(selection)
        var completion: (String, Definition)?
        for try await event in session.client.definitions(selection: occurrence) {
            switch event {
            case .completed(let id, let definition): completion = (id, definition)
            case .failed(_, let error): Issue.record("Live definition failed: \(error.message)")
            default: break
            }
        }
        let generated = try #require(completion)
        #expect(!generated.1.definition.isEmpty)
        let saved = try await session.client.save(selection: occurrence, completionID: generated.0)
        #expect(!saved.id.isEmpty && !saved.libraryId.isEmpty)
        print("Live learning flow confirmed: \(generated.1.lemma), vocabulary \(saved.id), destination \(saved.libraryId)")
    }
    @Test func libraryArchiveGroupingMatchesWeb() {
        let active = FixtureLibrary.samples[0]
        var archived = active; archived.archived = true
        var shadow = active; shadow.shadow = true
        #expect(!active.isCompact)
        #expect(archived.isCompact)
        #expect(shadow.isCompact)
    }
    @Test func boldChineseDefinitionPreservesTheBundledSerifInEnglishLibraries() throws {
        let layout = AnnotationMarkdownLayout(content: "**河岸**，bank。", size: 17, language: "English")
        for index in [0, 1] {
            let font = try #require(layout.attributed.attribute(.font, at: index, effectiveRange: nil) as? UIFont)
            #expect(font.fontName == "ChillDuanHeiSongBold")
            #expect(layout.attributed.attribute(.strokeWidth, at: index, effectiveRange: nil) == nil)
        }
        let chinese = layout.attributed.attributedSubstring(from: NSRange(location: 0, length: 2))
        let line = CTLineCreateWithAttributedString(chinese)
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let value = try #require(attributes[kCTFontAttributeName])
            let font = value as! CTFont
            #expect(CTFontCopyPostScriptName(font) as String == "ChillDuanHeiSongBold")
        }
        #expect(LeximoryTypography.interfaceUI(17).fontName == "Urbanist-Regular")
        #expect(LeximoryTypography.interfaceUI(17, semibold: true).fontName == "Urbanist-SemiBold")
    }
    @Test func definitionRubyPreservesBaselineMarkdownAndCanonicalText() throws {
        let layout = AnnotationMarkdownLayout(content: "**［名］（<ruby>かいしょ<rt>楷書</rt></ruby>／楷书）** 漢字の書体。", size: 17, language: "Japanese")
        #expect(layout.attributed.string == "［名］（かいしょ／楷书） 漢字の書体。")
        let ruby = try #require(layout.rubies.first)
        #expect((layout.attributed.string as NSString).substring(with: ruby.range) == "かいしょ")
        #expect(ruby.text == "楷書")
        let font = try #require(layout.attributed.attribute(.font, at: ruby.range.location, effectiveRange: nil) as? UIFont)
        #expect(font.fontDescriptor.symbolicTraits.contains(.traitBold) || (layout.attributed.attribute(.strokeWidth, at: ruby.range.location, effectiveRange: nil) as? Double ?? 0) < 0)
        let repeated = AnnotationMarkdownLayout(content: "<ruby>おうかく<rt>横画</rt></ruby>・<ruby>よこかく<rt>横画</rt></ruby>", size: 24, language: "Japanese")
        #expect(repeated.attributed.string == "おうかく・よこかく")
        #expect(repeated.rubies.count == 2)
        #expect(repeated.rubies[1].range.location == 5)
    }
    @Test func cachedDefinitionRubyRecoversFromSourceWithoutChangingSelection() throws {
        let source = "{{楷書||楷書||**［名］（<ruby>かいしょ<rt>楷書</rt></ruby>／楷书）** 漢字の書体。||漢語}}では。"
        let payload: [String: Any] = ["version": 1, "revision": String(repeating: "0", count: 64), "source": source,
            "blocks": [["id": "ruby", "kind": "paragraph", "sourceRange": ["location": 0, "length": source.utf16.count],
                        "displayText": "楷書では。", "spans": [["kind": "definition", "range": ["location": 0, "length": 2],
                        "lemma": "楷書", "definition": "**［名］（\u{E000}\u{E000}／楷书）** 漢字の書体。", "etymology": "漢語"]]]]
        ]
        let doc = try JSONDecoder().decode(ReadingDocument.self, from: JSONSerialization.data(withJSONObject: payload))
        let layout = ReaderLayout(document: doc)
        let annotation = try #require(layout.annotations(textID: TextID(rawValue: "ruby"), revision: doc.revision).first)
        #expect(annotation.definition.definition.contains("<ruby>かいしょ<rt>楷書</rt></ruby>"))
        #expect(annotation.selection.text == "楷書")
        #expect(annotation.selection.range == UTF16Range(location: 0, length: 2))
    }
    @Test func coverEmojiUsesBundledMonochromeGlyphsIncludingSequences() throws {
        let font = try #require(UIFont(name: "LeximoryNotoEmoji", size: 60))
        #expect(CTFontCopyTable(font as CTFont, CTFontTableTag(0x73626978), []) == nil)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120), format: format).image { _ in
            NSAttributedString(string: "📖", attributes: [.font: font, .foregroundColor: UIColor.red]).draw(at: CGPoint(x: 10, y: 10))
        }
        let pixels = try #require(image.cgImage?.dataProvider?.data) as Data
        #expect(pixels.count > 100)
        var tintedPixels = 0
        for offset in stride(from: 0, to: pixels.count - 3, by: 4) where pixels[offset + 3] > 0 {
            if pixels[offset] > pixels[offset + 1] && pixels[offset] > pixels[offset + 2] { tintedPixels += 1 }
        }
        #expect(tintedPixels > 100, "The bundled emoji must draw monochrome artwork in the foreground tint")
        for emoji in ["📖", "🧬", "☀️", "☀", "🇯🇵", "👩🏽‍💻", "1️⃣", "🐈‍⬛"] {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.font: font]))
            let runs = CTLineGetGlyphRuns(line) as! [CTRun]
            #expect(!runs.isEmpty)
            for run in runs {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let usedFont = try #require(attributes[kCTFontAttributeName] as? UIFont)
                #expect(usedFont.fontName == font.fontName, "Unexpected fallback for \(emoji)")
                var glyphs = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
                #expect(!glyphs.contains(0), "Missing glyph for \(emoji)")
            }
        }
    }
    @Test func coverEmojiInkVariesWithinTheCoverChromaticFamily() {
        func channels(_ color: Color) -> (CGFloat, CGFloat, CGFloat) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            return (r, g, b)
        }
        let first = channels(CoverPalette.emojiInk(identity: "alpha", dark: false))
        let second = channels(CoverPalette.emojiInk(identity: "omega", dark: false))
        #expect(first != second, "Light emoji ink should vary subtly with each cover identity")
        #expect(first.1 > first.0 && first.1 > first.2, "Light emoji ink stays in the cover's green family")
        let darkFirst = channels(CoverPalette.emojiInk(identity: "alpha", dark: true))
        let darkSecond = channels(CoverPalette.emojiInk(identity: "omega", dark: true))
        #expect(abs(darkFirst.0 - darkFirst.1) < 0.001 && abs(darkFirst.1 - darkFirst.2) < 0.001, "Dark emoji ink stays neutral")
        #expect(darkFirst != darkSecond, "Dark emoji ink still varies subtly by identity")
    }
    @Test func editorialFontsAreBundled() {
        #expect(UIFont(name: "LibreBaskerville-Regular", size: 20) != nil)
        #expect(UIFont(name: "LibreBaskerville-Italic", size: 20) != nil)
        #expect(LeximoryTypography.annotationUI(20).fontName == "LibreBaskerville-Regular")
        #expect(LeximoryTypography.proseUI(20).fontName == "EBGaramond-Regular")
        #expect(LeximoryTypography.proseUI(20, italic: true).fontName == "EBGaramondItalic-Italic")
        #expect(UIFont(name: "LeximoryHei-Regular", size: 17) != nil)
        #expect(UIFont(name: "LeximoryHei-Medium", size: 17) != nil)
        #expect(UIFont(name: "SourceCodePro-Medium", size: 17) != nil)
        #expect(UIFont(name: "Urbanist-Regular", size: 17) != nil)
        #expect(UIFont(name: "Urbanist-SemiBold", size: 17) != nil)
        #expect(UIFont(name: "EBGaramond-Regular", size: 36) != nil)
        #expect(LeximoryTypography.displayUI(38).fontName == "EBGaramond-Regular")
        #expect(UIFont(name: "EBGaramondItalic-Italic", size: 20) != nil)
        #expect(UIFont(name: "LeximorySongJP-Regular", size: 29) != nil)
        for name in ["LeximoryRoundedJP-Regular", "LeximoryRoundedJP-Medium", "LeximoryDisplayJP-Regular", "LeximorySerifJP-Bold"] {
            #expect(UIFont(name: name, size: 17) != nil, "\(name) is bundled")
        }
        #expect(UIFont(name: "ChillDuanHeiSongRegular", size: 18) != nil)
        #expect(UIFont(name: "ChillDuanHeiSongBold", size: 18) != nil)
        #expect(LeximoryTypography.proseUI(18, language: "Chinese", bold: true).fontName == "ChillDuanHeiSongBold")
        #expect(LeximoryTypography.proseUI(18, language: "Chinese").fontName == "ChillDuanHeiSongRegular")
        #expect(LeximoryTypography.proseUI(18, language: "Japanese").fontName == "LeximorySongJP-Regular")
    }

    @Test func attributedTextKeepsCanonicalOffsetsAndEmbeddedDefinitions() throws {
        let document = try FixtureArticle.samples[0].document()
        let layout = ReaderLayout(document: document)
        let attributed = ReaderAttributes.build(layout: layout)
        #expect(attributed.string == layout.text)
        for entry in layout.entries {
            #expect(attributed.attributedSubstring(from: entry.documentRange).string == entry.block.displayText)
            for span in entry.block.spans {
                guard case .definition(let definition) = span.style else { continue }
                let global = entry.documentRange.location + span.range.location
                let annotation = try #require(layout.annotations(textID: TextID(rawValue: "fixture"), revision: document.revision).first { $0.range.location == global })
                #expect(annotation.selection.text == (entry.block.displayText as NSString).substring(with: NSRange(location: span.range.location, length: span.range.length)))
                #expect(annotation.definition == definition)
            }
        }
    }
    @Test func longAttributedDocumentPreservesEveryBlock() throws {
        let start = ContinuousClock.now
        let document = try FixtureArticle.samples[1].document()
        let validated = start.duration(to: .now)
        let layout = ReaderLayout(document: document)
        let attributed = ReaderAttributes.build(layout: layout)
        #expect(attributed.string == layout.text)
        #expect(document.blocks.count == 1603)
        let last = try #require(layout.entries.last)
        #expect(attributed.attributedSubstring(from: last.documentRange).string == "The final sentence of the long fixture.")
        print("Long fixture measurement: decode/validate \(validated), total attributed build \(start.duration(to: .now)), \(document.blocks.count) blocks, \(attributed.length) UTF-16 units")
    }
    @Test func nativeSelectionIdentifiesSecondMarkedOccurrence() throws {
        let document = try FixtureArticle.samples[0].document()
        let layout = ReaderLayout(document: document)
        let view = RubyTextView(frame: .zero, textContainer: nil)
        #expect(view.textLayoutManager != nil)
        view.attributedText = ReaderAttributes.build(layout: layout)
        let entry = try #require(layout.entries.first(where: { $0.block.displayText.contains("We walked") }))
        let span = try #require(entry.block.spans.last)
        let range = NSRange(location: entry.documentRange.location + span.range.location, length: span.range.length)
        view.selectedRange = range
        let selection = try layout.selection(view.selectedRange, document: document, textID: TextID(rawValue: "fixture"))
        let presentation = DefinitionPresentation(source: .article(selection), definition: nil)
        #expect(presentation.source.text == "bank")
        #expect(view.selectedRange == range)
    }
    @Test func tallAnnotationScrollViewFitsConstrainedPopoverAndKeepsOffset() async throws {
        let document = try FixtureArticle.samples[0].document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: TextID(rawValue: "fixture"))
        let definition = Definition(lemma: "word", definition: String(repeating: "A long annotation must remain reachable.\n", count: 80))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView:
            DefinitionView(item: DefinitionPresentation(source: .article(selection), definition: definition),
                           client: nil, language: "English", isPopover: true)
                .frame(width: 400, height: 180, alignment: .top))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        host.view.layoutIfNeeded()
        func scrollView(in view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView { return scroll }
            return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }
        let scroll = try #require(scrollView(in: host.view))
        #expect(scroll.bounds.height <= 181)
        #expect(scroll.contentSize.height > scroll.bounds.height)
        #expect(abs(scroll.contentOffset.y + scroll.adjustedContentInset.top) < 1)
        scroll.setContentOffset(CGPoint(x: 0, y: 240), animated: false)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        #expect(abs(scroll.contentOffset.y - 240) < 1)
    }
    @Test func cappedAnnotationReservesUpwardSwipesForScrollingUntilTheBottom() async throws {
        let document = try FixtureArticle.samples[0].document()
        let selection = try ReaderLayout(document: document).selection(NSRange(location: 0, length: 4), document: document, textID: TextID(rawValue: "fixture"))
        let definition = Definition(lemma: "word", definition: String(repeating: "A long annotation must remain reachable.\n", count: 80))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        var canDismiss = true
        let host = UIHostingController(rootView:
            DefinitionView(item: DefinitionPresentation(source: .article(selection), definition: definition),
                           client: nil, language: "English", isPopover: false, topTrayHeight: 600,
                           onScrollPermission: { canDismiss = $0 })
                .frame(width: 390, height: 600, alignment: .top))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.view.layoutIfNeeded()
        func scrollView(in view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, !(scroll is UITextView) { return scroll }
            return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }
        let scroll = try #require(scrollView(in: host.view))
        #expect(scroll.bounds.height <= 600 * 0.78 + 1)
        #expect(scroll.contentSize.height > scroll.bounds.height)
        #expect(!canDismiss, "An upward swipe must scroll the overflowing annotation at its top")
        scroll.setContentOffset(CGPoint(x: 0, y: 240), animated: false)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!canDismiss)
        let bottom = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
        scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        try await Task.sleep(for: .milliseconds(100))
        #expect(canDismiss, "Only a new swipe at the bottom may dismiss the tray")
        scroll.setContentOffset(CGPoint(x: 0, y: 0), animated: false)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!canDismiss)
    }
    @Test func topAnnotationGrowthKeepsReaderViewportAndTopEdgeFixed() async throws {
        let document = try FixtureArticle.samples[0].document()
        let layout = ReaderLayout(document: document)
        let selection = try layout.selection(NSRange(location: 0, length: 4), document: document, textID: TextID(rawValue: "fixture"))
        let probe = AnnotationLayoutProbe()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: AnnotationLayoutProbeView(source: .article(selection), probe: probe))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(450))
        let readerFrame = probe.readerFrame
        let shortTray = probe.trayFrame
        #expect(readerFrame.height > 0)
        #expect(shortTray.height > 0)
        #expect(probe.canDismiss)
        probe.text = String(repeating: "A long streamed annotation should scroll inside its tray.\n", count: 80)
        try await Task.sleep(for: .milliseconds(250))
        host.view.layoutIfNeeded()
        #expect(probe.readerFrame == readerFrame)
        #expect(abs(probe.trayFrame.minY - shortTray.minY) < 1)
        #expect(probe.trayFrame.height > shortTray.height)
        #expect(probe.trayFrame.height <= 900 * 0.78 + 1)
        #expect(!probe.canDismiss)
    }
    @Test func playbackProgressFollowsAudioAfterAControlAdjustment() async throws {
        let playback = PlaybackController()
        defer { playback.stop() }
        playback.play(textID: TextID(rawValue: "fixture-reader"), audioID: "fixture_recording", title: "Article")
        await playback.waitForResolution()
        playback.pause()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; previous?.makeKey() }
        let host = UIHostingController(rootView: PlaybackBar(playback: playback))
        window.rootViewController = host
        window.makeKeyAndVisible()
        func slider(in view: UIView) -> UISlider? {
            if let slider = view as? UISlider { return slider }
            return view.subviews.lazy.compactMap { slider(in: $0) }.first
        }
        for _ in 0..<50 {
            if slider(in: host.view) != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let control = try #require(slider(in: host.view))
        control.value = control.maximumValue * 0.25
        control.sendActions(for: .valueChanged)
        try await Task.sleep(for: .milliseconds(100))
        let adjustedPosition = Double(control.value / control.maximumValue) * 20
        #expect(abs(adjustedPosition - 5) < 0.1)
        playback.resume()
        try await Task.sleep(for: .seconds(2))
        guard case .ready(let elapsed, let duration, let playing) = playback.state else {
            Issue.record("The recording did not become ready.")
            return
        }
        #expect(playing)
        #expect(abs(duration - 20) < 0.1)
        #expect(elapsed >= adjustedPosition + 1)
        #expect(abs(Double(control.value / control.maximumValue) * duration - elapsed) < 0.75)

        playback.pause()
        playback.seek(to: 12)
        for _ in 0..<50 {
            if case .ready(let position, _, false) = playback.state, abs(position - 12) < 0.1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard case .ready(let position, _, let resumed) = playback.state else {
            Issue.record("Seeking lost the recording.")
            return
        }
        #expect(abs(position - 12) < 0.1)
        #expect(resumed == false)
    }

    @Test func localMissingRecordingAndNavigationClearPlaybackState() async {
        let playback = PlaybackController(resolve: { _ in nil })
        playback.toggle(textID: TextID(rawValue: "first"), audioID: "missing", title: "First")
        await playback.waitForResolution()
        #expect(playback.state == .unavailable)
        #expect(playback.source == PlaybackSource(textID: TextID(rawValue: "first"), audioID: "missing", title: "First"))
        playback.leaveReader(unless: TextID(rawValue: "second"))
        #expect(playback.state == .idle)
    }
    @Test func stayingInSourceReaderDoesNotStopPlayback() async {
        let playback = PlaybackController(resolve: { _ in nil })
        let id = TextID(rawValue: "first")
        playback.toggle(textID: id, audioID: "missing", title: "First")
        await playback.waitForResolution()
        let before = playback.state
        playback.leaveReader(unless: id)
        #expect(playback.state == before)
        playback.stop()
    }
}

@MainActor private final class EbookTestNavigation: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, any Error>?
    func load(_ web: WKWebView, file: URL? = nil, html: String) async throws {
        if let file { try html.write(to: file, atomically: true, encoding: .utf8) }
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            if let file { web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent()) }
            else { web.loadHTMLString(html, baseURL: nil) }
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { continuation?.resume(); continuation = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
}

@MainActor @Observable private final class AnnotationLayoutProbe {
    var text = "A short definition."
    var readerFrame: CGRect = .zero
    var trayFrame: CGRect = .zero
    var canDismiss = true
}

private struct AnnotationLayoutProbeView: View {
    let source: DefinitionSource
    let probe: AnnotationLayoutProbe

    var body: some View {
        Color.white
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.readerFrame = $0 }
            .overlay(alignment: .top) {
                DefinitionView(item: DefinitionPresentation(source: source, definition: Definition(lemma: "word", definition: probe.text)),
                               client: nil, language: "English", isPopover: false, topTrayHeight: 900, closeTray: {},
                               onScrollPermission: { probe.canDismiss = $0 })
                    .id(probe.text)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.trayFrame = $0 }
            }
            .frame(width: 820, height: 900)
    }
}

@MainActor struct TypographyTests {
    @Test func bookmarkTitleChecksTheWholeNameIgnoringEmojiAndPunctuation() {
        #expect(!BookmarkFolderTitle.needsChill("我的书签"))
        #expect(!BookmarkFolderTitle.needsChill("📚 我的书签 — ②・1️⃣ 👩🏽‍💻"))
        #expect(BookmarkFolderTitle.needsChill("我的あ书签"))
        #expect(BookmarkFolderTitle.needsChill("📚 书签 𠮷"))
    }

    private func fonts(_ string: String, _ font: UIFont, language: String? = nil) -> [String] {
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if let language { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language }
        let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))) as! [CTRun]
        return runs.map { CTFontCopyPostScriptName((CTRunGetAttributes($0) as NSDictionary)[kCTFontAttributeName] as! CTFont) as String }
    }

    @Test(arguments: [false, true])
    func interfacePairsUrbanistWithLeximoryHeiOnEveryDevice(semibold: Bool) {
        // A Japanese device must not pull in a system or serif face for Han.
        let names = fonts("我的书签 日本語のかな Urbanist 👋", LeximoryTypography.interfaceUI(17, semibold: semibold), language: "ja")
        #expect(names.contains(semibold ? "Urbanist-SemiBold" : "Urbanist-Regular"))
        #expect(names.contains(semibold ? "LeximoryHei-Medium" : "LeximoryHei-Regular"))
        #expect(names.contains { $0.contains("AppleColorEmoji") })
        #expect(!names.contains { $0.contains("ChillDuanHeiSong") || $0.contains("XinYiJiXiangSong") })
    }

    @Test(arguments: [false, true])
    func japaneseInterfaceSetsHanAndKanaInJapaneseFaces(semibold: Bool) {
        // Leximory Hei draws mainland forms (骨, 直, 角), so a Japanese interface never reaches it.
        let names = fonts("骨直角 ひらがな Urbanist", LeximoryTypography.interfaceUI(17, semibold: semibold, japanese: true), language: "ja")
        #expect(names.contains(semibold ? "LeximoryRoundedJP-Medium" : "LeximoryRoundedJP-Regular"))
        #expect(!names.contains { $0.contains("LeximoryHei") })
        let display = fonts("今日の単語 Garamond", LeximoryTypography.displayUI(28, japaneseInterface: true), language: "ja")
        #expect(display.contains("LeximoryDisplayJP-Regular"))
        #expect(!display.contains { $0.contains("XinYiJiXiangSong") })
        // Chinese interface display is unchanged.
        #expect(fonts("我的文库", LeximoryTypography.displayUI(28, japaneseInterface: false)).contains("Fontquan-XinYiJiXiangSong-Regular"))
    }

    @Test func japaneseBoldUsesARealBoldFace() {
        #expect(LeximoryTypography.proseUI(19, language: "Japanese", bold: true).fontName == "LeximorySerifJP-Bold")
        #expect(LeximoryTypography.annotationUI(19, language: "Japanese", bold: true).fontName == "LeximorySerifJP-Bold")
        #expect(LeximoryTypography.proseUI(19, language: "Japanese").fontName == "LeximorySongJP-Regular")
    }

    @Test(arguments: [CGFloat(19), 28, 34])
    func displayPairsGaramondWithJixiangSong(size: CGFloat) {
        let names = fonts("我的文库 Libraries", LeximoryTypography.displayUI(size))
        #expect(names.contains("EBGaramond-Regular"))
        #expect(names.contains("Fontquan-XinYiJiXiangSong-Regular"))
        // Han outside 吉祥宋's GB 2312 set stays serif.
        #expect(fonts("丄", LeximoryTypography.displayUI(size)) == ["ChillDuanHeiSongRegular"])
    }

    @Test func chillDisplaySetsAllHanAndKanaInChill() {
        let names = fonts("我的あ书签 Garamond", LeximoryTypography.displayUI(22, chill: true))
        #expect(names.contains("EBGaramond-Regular"))
        #expect(names.contains("ChillDuanHeiSongRegular"))
        #expect(!names.contains { $0.contains("XinYiJiXiangSong") })
    }

    @Test func japaneseDisplayNeverUsesJixiangSong() {
        let names = fonts("東京カフェの本 Garamond", LeximoryTypography.displayUI(28, language: "Japanese"), language: "ja")
        #expect(names.contains("LeximoryDisplayJP-Regular"))
        #expect(names.contains("EBGaramond-Regular"))
        #expect(!names.contains { $0.contains("XinYiJiXiangSong") })
    }

    @Test(arguments: [("English", "EBGaramond-Regular"), ("French", "EBGaramond-Regular"),
                      ("Chinese", "ChillDuanHeiSongRegular"), ("Japanese", "LeximorySongJP-Regular")])
    func proseLeadsWithTheLanguageFace(language: String, face: String) {
        let font = LeximoryTypography.proseUI(18, language: language)
        #expect(font.fontName == face)
        // Every family keeps serif with serif: no interface sans in prose.
        #expect(!fonts("字里行间 かな Garamond", font).contains { $0.contains("Urbanist") || $0.contains("LeximoryHei") })
    }

    @Test func proseBoldAndPrintInkUseTheGaramondWeightAxis() throws {
        func weight(_ font: UIFont) -> Double? {
            let variation = CTFontCopyVariation(font) as? [Int: Double]
            return variation?[0x7767_6874]
        }
        #expect(weight(LeximoryTypography.proseUI(19, bold: true)) == Double(LeximoryTypography.proseBoldWeight))
        #expect(weight(LeximoryTypography.proseUI(19, printInk: true)) == Double(LeximoryTypography.printInkWeight))
        #expect(LeximoryTypography.proseUI(19, language: "Chinese", bold: true).fontName == "ChillDuanHeiSongBold")
    }

    @Test func articleProseMatchesEPUBTypography() throws {
        let document = try FixtureArticle.samples[0].document()
        let layout = ReaderLayout(document: document)
        for wide in [false, true] {
            let metrics = ReaderAttributes.ProseMetrics(language: "English", wide: wide)
            #expect(metrics.size == (wide ? 24 : 19) && metrics.leading == (wide ? 1.45 : 1.3))
            let attributed = ReaderAttributes.build(layout: layout, language: "English", wide: wide)
            let paragraphs = layout.entries.filter { $0.block.kind == .paragraph }
            let first = try #require(paragraphs.first)
            let font = try #require(attributed.attribute(.font, at: first.documentRange.location, effectiveRange: nil) as? UIFont)
            #expect(font.fontName == "EBGaramond-Regular")
            let style = try #require(attributed.attribute(.paragraphStyle, at: first.documentRange.location, effectiveRange: nil) as? NSParagraphStyle)
            #expect(style.alignment == .justified)
            #expect(style.hyphenationFactor == 1)
            #expect(abs(font.lineHeight + style.lineSpacing - font.pointSize * metrics.leading) < 0.5)
            #expect(abs(style.paragraphSpacing - font.pointSize * 0.22) < 0.01)
        }
        let chinese = ReaderAttributes.build(layout: layout, language: "Chinese")
        let paragraph = try #require(layout.entries.first { $0.block.kind == .paragraph })
        let font = try #require(chinese.attribute(.font, at: paragraph.documentRange.location, effectiveRange: nil) as? UIFont)
        #expect(font.fontName == "ChillDuanHeiSongRegular")
    }

    @Test func interfaceTypeUsesTheLocalAccessibilitySize() throws {
        func height(_ size: DynamicTypeSize, header: Bool) throws -> CGFloat {
            let content = Text("我的书签 Settings")
                .interfaceFont(header ? .subheadline : .body, semibold: header)
                .fixedSize()
                .environment(\.dynamicTypeSize, size)
            return try #require(ImageRenderer(content: content).uiImage).size.height
        }
        let body = try height(.large, header: false)
        let accessibleBody = try height(.accessibility5, header: false)
        #expect(accessibleBody > body * 2)
        #expect(try height(.large, header: true) < body)
        #expect(try height(.accessibility5, header: true) < accessibleBody)
    }

    @Test func removedFontsAreNotBundledOrRegistered() {
        for name in ["LXGWWenKaiScreen", "SpaceMono-Regular"] {
            #expect(Bundle.main.url(forResource: name, withExtension: "ttf") == nil)
            #expect(UIFont(name: name, size: 20) == nil)
        }
        #expect(Bundle.main.url(forResource: "ChillDuanHeiSongProJP_Regular", withExtension: "otf") == nil)
        #expect(UIFont(name: "ChillDuanHeiSongProJP_Regular", size: 20) == nil)
    }

    /// Upstream 寒蝉端黑宋 JP applied its width and kanji alternates through a required `mark` feature.
    @Test func japaneseSerifKeepsDefaultWidthsAndKanjiForms() throws {
        let font = LeximoryTypography.proseUI(100, language: "Japanese")
        let text = "剥（ご）A("
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var shaped: [(glyph: CGGlyph, advance: CGFloat)] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), advances = [CGSize](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetAdvances(run, CFRange(), &advances)
            shaped += zip(glyphs, advances).map { ($0, $1.width) }
        }
        try #require(shaped.count == 6)
        var characters = Array(text.utf16), mapped = [CGGlyph](repeating: 0, count: characters.count)
        #expect(CTFontGetGlyphsForCharacters(font, &characters, &mapped, characters.count))
        #expect(shaped.map(\.glyph) == mapped, "No substitution replaces the default glyphs")
        #expect(shaped[1].advance == 100 && shaped[3].advance == 100, "Full-width brackets keep a full em")
        #expect(shaped[4].advance < 80 && shaped[5].advance < 50, "ASCII stays proportional")
    }

    @Test func exportTypeSpecimen() throws {
        let specimen = VStack(alignment: .leading, spacing: 14) {
            Text("我的文库 My Libraries").displayFont(.largeTitle)
            Text("The Lost Art of Reading").displayFont(.title, language: "English")
            Text("東京カフェの本").displayFont(.title2, language: "Japanese")
            Text("浏览网页 · 每日复习").displayFont(.headline)
            Text("设定 Settings 广告拦截").interfaceFont(.body)
            Text("账号与学习内容").interfaceFont(.subheadline, semibold: true).foregroundStyle(.secondary)
            Text("暂时无法连接，请检查网络后重试。").interfaceFont(.footnote).foregroundStyle(.secondary)
            Text("It was the best of times, it was the worst of times.").proseFont(19, language: "English")
            Text("这是最好的时代，也是最坏的时代。").proseFont(18, language: "Chinese")
        }
        .padding(24).frame(width: 520, alignment: .leading)
        .foregroundStyle(.black).background(.white)
        .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: specimen)
        renderer.scale = 2
        Attachment.record(try #require(renderer.uiImage?.pngData()), named: "type-specimen.png")
    }

}
