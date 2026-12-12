import UIKit
import LeximoryCore
import LeximorySemantics

/// Finds the English expression a webpage selection belongs to, such as "rule … out" for "ruled" in
/// "ruled further intervention out", so 猫忆查 explains the whole expression. Everything runs on
/// the device; webpage text is held only in the engine's small in-memory cache.
///
/// Only 猫忆查 uses the expression. Copy, search, the dictionary and sharing keep the exact selection.
@MainActor final class BrowserSemanticSelection {
    static let shared = BrowserSemanticSelection()

    /// One selected occurrence on one page.
    private struct Occurrence: Equatable {
        let url: String, context: String, offset: Int, quote: String
        init(_ selection: BrowserSelection) {
            url = selection.url; context = selection.context; offset = selection.offset; quote = selection.quote
        }
    }
    /// Looking the same words up again soon after an expanded lookup asks for the word itself.
    static let literalRepeatWindow: TimeInterval = 120
    private var lastExpansion: (occurrence: Occurrence, time: Date)?
    private var observers: [NSObjectProtocol] = []
    private var preloaded = false

    private init() {
        let center = NotificationCenter.default
        for name in [TextBrowserModel.browsingDataWillClear, UIApplication.didReceiveMemoryWarningNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { BrowserSemanticSelection.shared.purge() }
            })
        }
    }

    /// Loads the phrase lexicon and the language recognizer away from the main thread, so the first
    /// lookup does not wait on them.
    func preload() {
        guard !preloaded else { return }
        preloaded = true
        Task.detached(priority: .utility) {
            guard let engine = SemanticSelectionEngine.english else { return }
            let sample = "They ruled further intervention out."
            _ = engine.resolve(in: sample, evidence: SelectionEvidence(range: NSRange(location: 5, length: 5), modality: .finger))
            engine.purge()
        }
    }

    /// Forgets analyzed webpage text and the last expansion.
    func purge() {
        lastExpansion = nil
        Task.detached(priority: .utility) { SemanticSelectionEngine.english?.purge() }
    }

    /// The expression `selection` belongs to, or nil to look up the selection as it is.
    func resolve(_ selection: BrowserSelection, modality: SelectionModality) async -> SemanticSelection? {
        let occurrence = Occurrence(selection)
        let repeated = lastExpansion.map { $0.occurrence == occurrence && Date.now.timeIntervalSince($0.time) < Self.literalRepeatWindow } ?? false
        lastExpansion = nil
        guard !repeated else { return nil }
        let context = selection.context, range = NSRange(location: selection.offset, length: (selection.quote as NSString).length)
        let semantic = await Task.detached(priority: .userInitiated) { () -> SemanticSelection? in
            guard let engine = SemanticSelectionEngine.english else { return nil }
            return engine.resolve(in: context, evidence: SelectionEvidence(range: range, modality: modality))
        }.value
        guard let semantic, Self.isSendable(semantic, contextLength: (context as NSString).length) else { return nil }
        lastExpansion = (occurrence, .now)
        return semantic
    }

    /// Whether the server accepts these parts: each at most 64 units within the first 4,000, all
    /// within 240 units. Anything else is looked up as selected.
    static func isSendable(_ semantic: SemanticSelection, contextLength: Int) -> Bool {
        semantic.isValid(inLength: contextLength) && semantic.containingRange.length <= 240
            && semantic.components.allSatisfy { $0.length <= 64 && NSMaxRange($0) <= 4000 }
    }
}

extension BrowserSelection {
    /// What 猫忆查 shows while it explains the selection: "ruled … out" for a separated expression.
    var lookupText: String {
        guard let semantic else { return quote }
        return semantic.displayForm(in: context as NSString)
    }

    /// Registers the selection for definitions. A contiguous expression is sent as the quote; a separated
    /// one keeps the learner's quote and adds its parts. A server that predates parts gets the literal
    /// selection instead.
    func target(client: MobileClient, bookmarkID: String?, libraryID: String?) async throws -> BrowserTarget {
        guard let semantic else {
            return try await client.browserSelection(url: url, quote: quote, context: context, offset: offset,
                                                     bookmarkID: bookmarkID, libraryID: libraryID)
        }
        if semantic.isContiguous {
            let range = semantic.containingRange
            return try await client.browserSelection(url: url, quote: (context as NSString).substring(with: range), context: context,
                                                     offset: range.location, bookmarkID: bookmarkID, libraryID: libraryID)
        }
        do {
            return try await client.browserSelection(url: url, quote: quote, context: context, offset: offset,
                                                     bookmarkID: bookmarkID, libraryID: libraryID, components: semantic.components)
        } catch let error where (MobileClient.cause(of: error) as? MobileFailure)?.error.code == "invalid_input" {
            try Task.checkCancellation()
            return try await client.browserSelection(url: url, quote: quote, context: context, offset: offset,
                                                     bookmarkID: bookmarkID, libraryID: libraryID)
        }
    }
}

/// The inferred parts of an expression, such as "out" when "ruled" was selected: a dashed selection-blue
/// outline beside the selection, so the learner sees which words 猫忆查 reads together. It lives in
/// the scroll view's content, moves with the page and clears when the lookup closes.
@MainActor final class BrowserExpressionMark {
    private weak var scroll: UIScrollView?
    private var layer: CAShapeLayer?
    private var zoom: NSKeyValueObservation?
    /// The lookup a pending mark belongs to; a closed or newer lookup discards it.
    private(set) var token = UUID()

    init(scroll: UIScrollView) {
        self.scroll = scroll
        zoom = scroll.observe(\.zoomScale, options: [.old, .new]) { [weak self] _, change in
            guard let old = change.oldValue, let new = change.newValue, abs(old - new) > 0.001 else { return }
            Task { @MainActor in self?.clear() }
        }
    }

    /// Starts a lookup whose mark may arrive later.
    func begin() -> UUID {
        clear()
        return token
    }

    /// Draws `rects`, in document coordinates, if lookup `token` is still the current one.
    func show(_ rects: [CGRect], for token: UUID) {
        guard token == self.token, let scroll, !rects.isEmpty else { return }
        let zoom = scroll.zoomScale
        let ink = UIColor.systemBlue.resolvedColor(with: scroll.traitCollection)
        let shape = layer ?? CAShapeLayer()
        if layer == nil {
            shape.fillColor = UIColor.clear.cgColor
            shape.strokeColor = ink.withAlphaComponent(0.85).cgColor
            shape.lineWidth = 1.5
            shape.lineDashPattern = [3, 3]
            shape.lineJoin = .round
            shape.zPosition = 1
            scroll.layer.addSublayer(shape)
            layer = shape
        }
        let path = CGMutablePath()
        for rect in rects {
            let box = CGRect(x: rect.minX * zoom, y: rect.minY * zoom, width: rect.width * zoom, height: rect.height * zoom)
                .insetBy(dx: -3, dy: -1.5)
            let radius = min(box.height / 2, box.width / 2, 7)
            path.addRoundedRect(in: box, cornerWidth: radius, cornerHeight: radius)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.path = path
        CATransaction.commit()
    }

    var isShowing: Bool { layer != nil }
    /// Where the mark is, in the scroll view's content coordinates.
    var bounds: CGRect? { layer?.path?.boundingBoxOfPath }

    func clear() {
        token = UUID()
        guard let shape = layer else { return }
        layer = nil
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = shape.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = 0.2
        shape.opacity = 0
        shape.add(fade, forKey: "fade")
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            shape.removeFromSuperlayer()
        }
    }
}
