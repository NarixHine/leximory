import SwiftUI
import WebKit
import PDFKit
import LeximoryCore

struct EbookSelection: Equatable {
    let quote: String
    let context: String
    let offset: Int
    var location: String?
    var bookmarkID: Int? = nil
    var rect = CGRect.zero
}

struct EbookSelectionAction {
    enum Kind { case define, bookmark(EbookHighlightColor) }
    let id = UUID()
    let kind: Kind
    let selection: EbookSelection
}

enum EbookAppearance: String, CaseIterable, Identifiable {
    case paper, gray, sepia, cream
    var id: String { rawValue }
    var title: String {
        switch self { case .paper: "白纸"; case .gray: "灰纸"; case .sepia: "暖纸"; case .cream: "米纸" }
    }
    func colors(dark: Bool, softerInk: Bool = false) -> (paper: String, ink: String) {
        switch self {
        case .paper: dark ? ("#100f0f", "#cecdc3") : ("#ffffff", softerInk ? "#434943" : "#192024")
        case .gray: dark ? ("#303033", "#d0d0d4") : ("#ededed", softerInk ? "#4e4e50" : "#262628")
        case .sepia: dark ? ("#211c17", "#d8cbb7") : ("#f2e3c8", softerInk ? "#504438" : "#3d3024")
        case .cream: dark ? ("#25241f", "#dedbc8") : ("#fffdf2", softerInk ? "#504e43" : "#343227")
        }
    }
    func paperColor(dark: Bool) -> Color {
        color(hex: colors(dark: dark).paper)
    }
    func inkColor(dark: Bool, softerInk: Bool = false) -> Color {
        color(hex: colors(dark: dark, softerInk: softerInk).ink)
    }
    private func color(hex: String) -> Color {
        let rgb = UInt32(hex.dropFirst(), radix: 16)!
        return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

struct EbookThemePicker: View {
    @Binding var selection: EbookAppearance

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("主题")
            HStack(spacing: 16) {
                ForEach(EbookAppearance.allCases) { theme in
                    Button { selection = theme } label: {
                        ZStack {
                            Circle().fill(theme.paperColor(dark: true))
                            Path { path in
                                path.move(to: .zero)
                                path.addLine(to: CGPoint(x: 48, y: 0))
                                path.addLine(to: CGPoint(x: 0, y: 48))
                                path.closeSubpath()
                            }.fill(theme.paperColor(dark: false))
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: 48))
                                path.addLine(to: CGPoint(x: 48, y: 0))
                            }.stroke(.white.opacity(0.35), lineWidth: 1)
                        }
                        .frame(width: 48, height: 48).clipShape(Circle())
                        .overlay(Circle().strokeBorder(LeximoryPalette.ink.opacity(0.15), lineWidth: 1))
                        .padding(4)
                        .overlay(Circle().strokeBorder(selection == theme ? LeximoryPalette.ink : .clear, lineWidth: 2))
                        .frame(minWidth: 56, minHeight: 56).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(theme.title)
                    .accessibilityAddTraits(selection == theme ? [.isSelected] : [])
                    .accessibilityIdentifier("ebook-theme-\(theme.rawValue)")
                }
            }
        }
    }
}

@MainActor enum EbookLearningMenu {
    static func insert(into builder: UIMenuBuilder, reader: EbookReaderState, source: LearningPDFView) {
        guard builder.system == .context else { return }
        ReadingSelectionMenu.removeUnrelatedActions(from: builder)
        ReadingSelectionMenu.insertLearningActions(actions(reader: reader, includeSearch: false), into: builder,
            nativeLookupBeforeCopy: true, trailingActions: [searchAction(reader: reader)])
        let elements = builder.menu(for: .root)?.children ?? []
        if let selection = reader.selection ?? reader.menuSelection,
           bookmark(reader: reader, selection: selection) != nil {
            builder.replaceChildren(ofMenu: .root) { _ in elements }
            ReadingGlassMenu.dismiss(from: source)
            return
        }
        builder.replaceChildren(ofMenu: .root) { _ in [] }
        if let selection = reader.selection ?? reader.menuSelection {
            // Keep the menu clear of PDFKit's handles above and below the range.
            let anchor = source.convert(selection.rect, from: nil).insetBy(dx: 0, dy: -12)
            ReadingGlassMenu.present(from: source, rect: anchor, elements: elements)
        }
    }
    static func actions(reader: EbookReaderState, includeBookmark: Bool = true, includeSearch: Bool = true) -> [UIMenuElement] {
        let selection = reader.selection ?? reader.menuSelection
        if includeBookmark, let selection,
           bookmark(reader: reader, selection: selection) != nil {
            return highlightActions(reader: reader, selection: selection, includeSearch: includeSearch)
        }
        let define = UIAction(title: ReadingSelectionMenu.lookupTitle, image: ReadingSelectionMenu.lookupImage, attributes: reader.readOnly ? .disabled : []) { _ in
            if let selection = selection ?? reader.menuSelection { reader.selectionAction = EbookSelectionAction(kind: .define, selection: selection) }
        }
        let bookmark = UIAction(title: "荧光笔", image: UIImage(systemName: "highlighter"), attributes: reader.canEditHighlights ? [] : .disabled) { _ in
            if let selection = selection ?? reader.menuSelection {
                reader.selectionAction = EbookSelectionAction(kind: .bookmark(reader.lastHighlightColor), selection: selection)
                reader.dismissSelection?()
            }
        }
        return (reader.readOnly ? [] : [define]) + (includeBookmark ? [bookmark] : []) + (includeSearch ? [searchAction(reader: reader)] : [])
    }
    static func bookmark(reader: EbookReaderState, selection: EbookSelection) -> EbookBookmark? {
        if let id = selection.bookmarkID { return reader.bookmarks.first { $0.id == id } }
        return reader.bookmarks.last { $0.quote == selection.quote && $0.location == selection.location }
    }
    static func highlightActions(reader: EbookReaderState, selection: EbookSelection,
                                 includeSearch: Bool = true, dismiss: (() -> Void)? = nil) -> [UIMenuElement] {
        let bookmark = bookmark(reader: reader, selection: selection)
        let canEdit = reader.canEditHighlights && bookmark != nil
        let colors = EbookHighlightColor.allCases.map { color in
            let action = UIAction(title: "", image: color.swatch(selected: bookmark?.color == color),
                                  discoverabilityTitle: color.title, attributes: canEdit ? [] : .disabled,
                                  state: bookmark?.color == color ? .on : .off) { _ in
                guard let current = self.bookmark(reader: reader, selection: selection), current.id != 0,
                      reader.canEditHighlights else { return }
                reader.bookmarkColorRequest = EbookBookmarkColorRequest(bookmarkID: current.id, color: color)
                if let dismiss { dismiss() } else { reader.dismissSelection?() }
            }
            action.accessibilityLabel = color.title
            return action
        }
        let palette = UIMenu(title: "颜色", options: [.displayInline, .displayAsPalette], children: colors)
        palette.preferredElementSize = .small
        let remove = UIAction(title: "移除", image: UIImage(systemName: "trash"),
                              attributes: canEdit ? [.destructive] : [.destructive, .disabled]) { _ in
            guard let current = self.bookmark(reader: reader, selection: selection), current.id != 0,
                  reader.canEditHighlights else { return }
            reader.bookmarkRemovalRequest = current.id
            if let dismiss { dismiss() } else { reader.dismissSelection?() }
        }
        return [palette] + (includeSearch ? [searchAction(reader: reader)] : []) + [remove]
    }
    /// The glass menu for a range Leximory selected itself, where no system menu supplies 辞典 or 复制.
    static func composedActions(reader: EbookReaderState, selection: EbookSelection, source: UIView) -> [UIMenuElement] {
        let copy = UIAction(title: "复制") { _ in UIPasteboard.general.string = selection.quote }
        return actions(reader: reader, includeBookmark: true, includeSearch: false)
            + [dictionaryAction(for: selection, source: source), copy, searchAction(reader: reader)]
    }
    /// The system dictionary for a captured selection, presented from the view that holds it.
    static func dictionaryAction(for selection: EbookSelection, source: UIView) -> UIAction {
        UIAction(title: "辞典", image: ReadingSelectionMenu.dictionaryImage) { [weak source] _ in
            guard let source, !selection.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            var responder: UIResponder? = source
            while let current = responder {
                if let controller = current as? UIViewController {
                    guard controller.presentedViewController == nil else { return }
                    let dictionary = UIReferenceLibraryViewController(term: selection.quote)
                    dictionary.view.accessibilityIdentifier = "ebook-dictionary"
                    dictionary.popoverPresentationController?.sourceView = source
                    dictionary.popoverPresentationController?.sourceRect = source.convert(selection.rect, from: nil)
                    controller.present(dictionary, animated: true)
                    return
                }
                responder = current.next
            }
        }
    }
    fileprivate static func searchAction(reader: EbookReaderState) -> UIAction {
        let selected = reader.selection ?? reader.menuSelection
        return UIAction(title: BrowserSearchEngine.selected().name, image: UIImage(systemName: "magnifyingglass"), identifier: ReadingSelectionMenu.searchIdentifier, attributes: reader.search == nil ? .disabled : []) { _ in
            guard let selection = selected ?? reader.menuSelection ?? reader.selection else { return }
            reader.search?(selection.quote)
        }
    }
}

final class LearningWebView: WKWebView, @MainActor UIEditMenuInteractionDelegate {
    var reader: EbookReaderState?
    private lazy var highlightMenu = UIEditMenuInteraction(delegate: self)
    private var activeHighlight: (id: UUID, selection: EbookSelection, rect: CGRect)?
    private var selectionMenuTask: Task<Void, Never>?

    func updateSelectionMenu(_ selection: EbookSelection) {
        guard let reader, reader.selection != selection else { return }
        dismissHighlightMenu()
        dismissSelectionMenu()
        reader.selection = selection
        reader.menuSelection = selection
        selectionMenuTask = Task { [weak self] in
            // Let WebKit finish moving the selection handles before anchoring the menu.
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, let self, let reader = self.reader, reader.selection == selection else { return }
            ReadingGlassMenu.present(from: self, rect: self.convert(selection.rect, from: nil),
                elements: EbookLearningMenu.composedActions(reader: reader, selection: selection, source: self))
        }
    }

    func dismissSelectionMenu() {
        selectionMenuTask?.cancel()
        selectionMenuTask = nil
        ReadingGlassMenu.dismiss(from: self)
    }

    func presentHighlightMenu(selection: EbookSelection) {
        guard let reader, EbookLearningMenu.bookmark(reader: reader, selection: selection) != nil else { return }
        reader.annotationSelection = nil
        dismissSelectionMenu()
        reader.selection = nil; reader.menuSelection = selection
        let rect = convert(selection.rect, from: nil), id = UUID()
        activeHighlight = (id, selection, rect)
        if highlightMenu.view == nil { addInteraction(highlightMenu) }
        highlightMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: id as NSUUID, sourcePoint: CGPoint(x: rect.midX, y: rect.midY)))
    }
    func dismissHighlightMenu() {
        highlightMenu.dismissMenu()
        if let selection = activeHighlight?.selection, reader?.menuSelection == selection { reader?.menuSelection = nil }
        activeHighlight = nil
    }
    func refreshHighlightMenu() {
        guard let highlight = activeHighlight else { return }
        guard let reader, EbookLearningMenu.bookmark(reader: reader, selection: highlight.selection) != nil else { dismissHighlightMenu(); return }
        highlightMenu.reloadVisibleMenu()
    }
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let reader, let highlight = activeHighlight else { return nil }
        return ReadingSelectionMenu.menu(children: EbookLearningMenu.highlightActions(reader: reader, selection: highlight.selection,
            dismiss: { [weak self] in self?.dismissHighlightMenu() }) + [EbookLearningMenu.dictionaryAction(for: highlight.selection, source: self)])
    }
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect { activeHighlight?.rect ?? .null }
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration, animator: any UIEditMenuInteractionAnimating) {
        guard configuration.identifier as? UUID == activeHighlight?.id else { return }
        if reader?.menuSelection == activeHighlight?.selection { reader?.menuSelection = nil }
        activeHighlight = nil
    }
    override var keyCommands: [UIKeyCommand]? {
        let paging = [
            UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(previousKey)),
            UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(nextKey))
        ]
        paging.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return (super.keyCommands ?? []) + paging
    }
    @objc private func previousKey() { reader?.navigate(reader?.rightToLeft == true ? "next" : "previous") }
    @objc private func nextKey() { reader?.navigate(reader?.rightToLeft == true ? "previous" : "next") }
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        // WebKit owns the range and handles. The range message supplies the glass menu's anchor.
        if builder.system == .context { builder.replaceChildren(ofMenu: .root) { _ in [] } }
    }
}

extension EbookHighlightColor {
    static func opacity(dark: Bool) -> CGFloat { dark ? 0.65 : 0.45 }
    var title: String {
        switch self {
        case .sage: "鼠尾草绿"
        case .yellow: "黄色"
        case .green: "绿色"
        case .blue: "蓝色"
        case .pink: "粉色"
        case .purple: "紫色"
        }
    }
    var ink: UIColor {
        let rgb: UInt32 = switch self {
        case .sage: 0xBDD981
        case .yellow: 0xFFE066
        case .green: 0x73D99B
        case .blue: 0x80BFFF
        case .pink: 0xFF99BF
        case .purple: 0xBD9BEB
        }
        return UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: Self.opacity(dark: false))
    }
    func pdfInk(dark: Bool) -> UIColor {
        guard dark else { return ink }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        ink.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        // Undo the page's inversion and 180-degree hue rotation before PDFKit draws the highlight.
        let opacity = Self.opacity(dark: true)
        let offset = 1 - 2 * opacity * (0.213 * red + 0.715 * green + 0.072 * blue)
        return UIColor(red: red * opacity + offset, green: green * opacity + offset,
                       blue: blue * opacity + offset, alpha: 1)
    }
    @MainActor func swatch(selected: Bool = false) -> UIImage? {
        let image = UIImage(systemName: selected ? "circle.inset.filled" : "circle.fill")?
            .withTintColor(ink.withAlphaComponent(1), renderingMode: .alwaysOriginal)
        image?.accessibilityLabel = title
        return image
    }
}

final class EbookPDFHighlight: PDFAnnotation {
    let bookmarkID: Int
    init(bounds: CGRect, bookmarkID: Int, color: EbookHighlightColor = .sage, excluding: [CGRect] = [], dark: Bool = false) {
        self.bookmarkID = bookmarkID
        super.init(bounds: bounds, forType: .highlight, withProperties: nil)
        var regions = [bounds]
        for excluded in excluding where excluded.intersects(bounds) {
            regions = regions.flatMap { region -> [CGRect] in
                let cut = region.intersection(excluded)
                guard !cut.isNull else { return [region] }
                return [
                    CGRect(x: region.minX, y: region.minY, width: region.width, height: cut.minY - region.minY),
                    CGRect(x: region.minX, y: cut.maxY, width: region.width, height: region.maxY - cut.maxY),
                    CGRect(x: region.minX, y: cut.minY, width: cut.minX - region.minX, height: cut.height),
                    CGRect(x: cut.maxX, y: cut.minY, width: region.maxX - cut.maxX, height: cut.height)
                ].filter { $0.width > 0 && $0.height > 0 }
            }
        }
        // PDFKit's live renderer uses native quads rather than our draw override.
        if !regions.isEmpty {
            quadrilateralPoints = regions.flatMap { region in
                [CGPoint(x: region.minX, y: region.maxY), CGPoint(x: region.maxX, y: region.maxY),
                 CGPoint(x: region.minX, y: region.minY), CGPoint(x: region.maxX, y: region.minY)]
                    .map { NSValue(cgPoint: CGPoint(x: $0.x - bounds.minX, y: $0.y - bounds.minY)) }
            }
        }
        shouldDisplay = !regions.isEmpty
        self.color = color.pdfInk(dark: dark)
    }
    required init?(coder: NSCoder) { return nil }
}

final class EbookPDFPreannotation: PDFAnnotation {
    let prepared: PreparedEbookAnnotation
    let vertical: Bool
    @MainActor private var underline: CAShapeLayer?
    @MainActor private var inkGaps: [ClosedRange<CGFloat>]?
    init(bounds: CGRect, prepared: PreparedEbookAnnotation, vertical: Bool) {
        self.prepared = prepared
        self.vertical = vertical
        super.init(bounds: bounds, forType: .ink, withProperties: nil)
        shouldDisplay = false; shouldPrint = false
    }
    required init?(coder: NSCoder) { return nil }

    @MainActor func reveal(in view: PDFView, page: PDFPage) {
        updateUnderline(in: view, page: page)
        guard !UIAccessibility.isReduceMotionEnabled, view.visiblePages.contains(page) else { return }
        let entrance = CABasicAnimation(keyPath: "opacity")
        entrance.fromValue = 0.35; entrance.toValue = 1; entrance.duration = 0.16
        entrance.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        underline?.add(entrance, forKey: "entrance")
    }
    @MainActor func updateUnderline(in view: PDFView, page: PDFPage) {
        guard let surface = view.documentView else { return }
        func convert(_ point: CGPoint) -> CGPoint { surface.convert(view.convert(point, from: page), from: view) }
        let start: CGPoint, end: CGPoint, thickness: CGPoint
        if vertical {
            start = convert(CGPoint(x: bounds.maxX + 1.5, y: bounds.minY + 1))
            end = convert(CGPoint(x: bounds.maxX + 1.5, y: max(bounds.minY + 2, bounds.maxY - 1)))
            thickness = convert(CGPoint(x: bounds.maxX + 3.3, y: bounds.minY + 1))
        } else {
            start = convert(CGPoint(x: bounds.minX + 1, y: bounds.minY + 3.5))
            end = convert(CGPoint(x: max(bounds.minX + 2, bounds.maxX - 1), y: bounds.minY + 3.5))
            thickness = convert(CGPoint(x: bounds.minX + 1, y: bounds.minY + 5.3))
        }
        let width = hypot(thickness.x - start.x, thickness.y - start.y)
        let frame = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y)).insetBy(dx: -width, dy: -width)
        let path = CGMutablePath()
        func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }
        if vertical {
            path.move(to: local(start)); path.addLine(to: local(end))
        } else {
            // Like native text decoration, the underline breaks where descenders cross it.
            let gaps = inkGaps ?? descenderGaps(on: page)
            inkGaps = gaps
            for piece in Self.underlinePieces(bounds.minX + 1...max(bounds.minX + 2, bounds.maxX - 1), around: gaps) {
                path.move(to: local(convert(CGPoint(x: piece.lowerBound, y: bounds.minY + 3.5))))
                path.addLine(to: local(convert(CGPoint(x: piece.upperBound, y: bounds.minY + 3.5))))
            }
        }
        let stroke = underline ?? CAShapeLayer()
        let traits = view.traitCollection
        color = LeximoryPalette.annotationUnderlineUI.resolvedColor(with: traits)
            .compensatingPDFPageFilter(dark: traits.userInterfaceStyle == .dark)
        let origin = surface.convert(CGPoint.zero, to: view)
        let unit = surface.convert(CGPoint(x: 1, y: 0), to: view)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stroke.frame = frame; stroke.path = path; stroke.strokeColor = color.cgColor
        stroke.fillColor = nil; stroke.lineCap = .round; stroke.lineJoin = .round; stroke.lineWidth = width
        stroke.contentsScale = view.traitCollection.displayScale * max(1, hypot(unit.x - origin.x, unit.y - origin.y))
        stroke.shouldRasterize = false
        if stroke.superlayer !== surface.layer { surface.layer.addSublayer(stroke) }
        underline = stroke
        CATransaction.commit()
    }
    @MainActor func removeUnderline() {
        underline?.removeFromSuperlayer(); underline = nil
    }
    /// Page-space spans where glyph ink crosses the underline, widened by the gap and the round caps.
    /// The parts of `span` outside `gaps`, dropping slivers too short to read as a line.
    /// A gap can start before the span or end after it, which leaves one side or neither.
    static func underlinePieces(_ span: ClosedRange<CGFloat>, around gaps: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        var pieces = [span]
        for gap in gaps {
            pieces = pieces.flatMap { piece -> [ClosedRange<CGFloat>] in
                guard piece.overlaps(gap) else { return [piece] }
                var kept: [ClosedRange<CGFloat>] = []
                if gap.lowerBound - piece.lowerBound > 0.2 { kept.append(piece.lowerBound...gap.lowerBound) }
                if piece.upperBound - gap.upperBound > 0.2 { kept.append(gap.upperBound...piece.upperBound) }
                return kept
            }
        }
        return pieces
    }
    private func descenderGaps(on page: PDFPage) -> [ClosedRange<CGFloat>] {
        let scale: CGFloat = 8, clearance: CGFloat = 1.5 + 0.9
        let band = CGRect(x: bounds.minX, y: bounds.minY + 2.6 - 1.5, width: bounds.width, height: 1.8 + 3)
        let width = Int((band.width * scale).rounded(.up)), height = Int((band.height * scale).rounded(.up))
        guard page.rotation == 0, width > 0, height > 0, let document = page.pageRef,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale); context.translateBy(x: -band.minX, y: -band.minY)
        context.drawPDFPage(document)
        var gaps: [ClosedRange<CGFloat>] = []
        for column in 0..<width where (0..<height).contains(where: { pixels[$0 * width + column] < 128 }) {
            let x = band.minX + CGFloat(column) / scale
            let gap = x - clearance...x + 1 / scale + clearance
            if let last = gaps.last, last.upperBound >= gap.lowerBound { gaps[gaps.count - 1] = last.lowerBound...gap.upperBound }
            else { gaps.append(gap) }
        }
        return gaps
    }
}

final class LearningPDFView: PDFView, @MainActor UIEditMenuInteractionDelegate {
    private var pressedAnnotation: UIView?
    func preannotation(at point: CGPoint) -> EbookPDFPreannotation? {
        guard reader?.drawingEnabled != true, let page = page(for: point, nearest: false) else { return nil }
        let pagePoint = convert(point, to: page)
        let strokes = page.annotations.compactMap { $0 as? EbookPDFPreannotation }
        return strokes.first { $0.bounds.contains(pagePoint) } ?? strokes.first {
            $0.vertical && $0.bounds.offsetBy(dx: 2.5, dy: 0).contains(pagePoint)
        }
    }
    func pressPreannotation(at point: CGPoint) {
        clearPressedPreannotation()
        guard let stroke = preannotation(at: point), let page = stroke.page else { return }
        let feedback = UIView(frame: convert(stroke.bounds, from: page).insetBy(dx: -1, dy: -1))
        feedback.backgroundColor = UIColor.black.withAlphaComponent(LeximoryPalette.annotationPressUI.resolvedColor(with: traitCollection).cgColor.alpha)
        feedback.layer.cornerRadius = 4; feedback.isUserInteractionEnabled = false
        addSubview(feedback); pressedAnnotation = feedback
    }
    func clearPressedPreannotation() { pressedAnnotation?.removeFromSuperview(); pressedAnnotation = nil }
    @discardableResult func presentPreannotation(at point: CGPoint) -> Bool {
        clearPressedPreannotation()
        guard let stroke = preannotation(at: point), let page = stroke.page else { return false }
        dismissSelection()
        reader?.toggleAnnotation(stroke.prepared, rect: convert(convert(stroke.bounds, from: page), to: nil))
        return true
    }
    @discardableResult func activateMarkedText(at point: CGPoint) -> Bool {
        presentPreannotation(at: point) || presentHighlightMenu(at: point)
    }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        configureNavigation(at: point)
        return (pageOverlayViewProvider as? PDFDrawingOverlays)?.readingTouchTarget(for: hit) ?? hit
    }
    /// 圈选查词, when Apple Pencil traces words in reading mode.
    var scribble: PDFScribbleLookup?
    /// Handwriting owns single-finger or Pencil input; set by the drawing overlays.
    var drawingNavigation = false
    private weak var navigationScroll: UIScrollView?
    private var navigationDefaults: (minimum: Int, touchTypes: [NSNumber])?
    /// Decides which touches scroll the pages. Handwriting leaves scrolling to fingers (two, unless
    /// only Apple Pencil draws); 圈选查词 leaves it to fingers wherever a page has text to trace.
    func configureNavigation(at point: CGPoint? = nil) {
        if navigationScroll == nil {
            var parent = documentView?.superview
            while let view = parent {
                if let scroll = view as? UIScrollView {
                    navigationScroll = scroll
                    navigationDefaults = (scroll.panGestureRecognizer.minimumNumberOfTouches, scroll.panGestureRecognizer.allowedTouchTypes)
                    break
                }
                parent = view.superview
            }
        }
        guard let pan = navigationScroll?.panGestureRecognizer, let defaults = navigationDefaults else { return }
        var minimum = defaults.minimum
        var touchTypes = defaults.touchTypes
        if drawingNavigation {
            let pencilOnly = UIDevice.current.userInterfaceIdiom == .pad && UIPencilInteraction.prefersPencilOnlyDrawing
            minimum = pencilOnly ? 1 : 2
            touchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        } else if scribble?.armed(at: point) == true {
            touchTypes = defaults.touchTypes.filter { $0.intValue != UITouch.TouchType.pencil.rawValue }
        }
        if pan.minimumNumberOfTouches != minimum { pan.minimumNumberOfTouches = minimum }
        if pan.allowedTouchTypes != touchTypes { pan.allowedTouchTypes = touchTypes }
    }
    /// Holds the pages still while a trace is drawn, so a resting palm cannot scroll or zoom them.
    func setScrollingSuspended(_ suspended: Bool) {
        configureNavigation()
        navigationScroll?.panGestureRecognizer.isEnabled = !suspended
        navigationScroll?.pinchGestureRecognizer?.isEnabled = !suspended
    }
    private lazy var highlightMenu = UIEditMenuInteraction(delegate: self)
    var reader: EbookReaderState?
    var highlightAtTouchDown: EbookPDFHighlight?
    private var activeHighlight: (id: UUID, selection: EbookSelection, page: PDFPage, bounds: CGRect)?
    func highlight(at point: CGPoint) -> EbookPDFHighlight? {
        guard let page = page(for: point, nearest: false) else { return nil }
        let pagePoint = convert(point, to: page)
        return page.annotations.reversed().compactMap { $0 as? EbookPDFHighlight }.first { $0.bounds.contains(pagePoint) }
    }
    @discardableResult func presentHighlightMenu(at point: CGPoint) -> Bool {
        guard let highlight = highlight(at: point) ?? highlightAtTouchDown, let page = highlight.page,
              let reader, let bookmark = reader.bookmarks.first(where: { $0.id == highlight.bookmarkID }) else { return false }
        reader.annotationSelection = nil
        dismissSelection()
        let text = (page.string ?? bookmark.quote) as NSString
        let range = text.range(of: bookmark.quote)
        let start = range.location == NSNotFound ? 0 : max(0, range.location - 1400)
        let end = range.location == NSNotFound ? 0 : min(text.length, NSMaxRange(range) + 1400)
        let selection = EbookSelection(quote: bookmark.quote,
            context: range.location == NSNotFound ? bookmark.quote : text.substring(with: NSRange(location: start, length: end - start)),
            offset: range.location == NSNotFound ? 0 : range.location - start, location: bookmark.location, bookmarkID: bookmark.id)
        let menuID = UUID()
        activeHighlight = (menuID, selection, page, highlight.bounds)
        reader.menuSelection = selection
        if highlightMenu.view == nil { addInteraction(highlightMenu) }
        highlightMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: menuID as NSUUID, sourcePoint: point))
        return true
    }
    func refreshHighlightMenu() {
        guard activeHighlight != nil else { return }
        highlightMenu.reloadVisibleMenu()
    }
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let reader, let highlight = activeHighlight else { return UIMenu(children: []) }
        return ReadingSelectionMenu.menu(children: EbookLearningMenu.highlightActions(reader: reader, selection: highlight.selection,
            dismiss: { [weak self] in self?.dismissSelection() }) + ReadingSelectionMenu.nativeLookupActions(in: suggestedActions))
    }
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        guard let highlight = activeHighlight else { return .null }
        return convert(highlight.bounds, from: highlight.page)
    }
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration, animator: any UIEditMenuInteractionAnimating) {
        guard let highlight = activeHighlight, configuration.identifier as? UUID == highlight.id else { return }
        clearHighlightMenu()
    }
    private func clearHighlightMenu() {
        guard let highlight = activeHighlight else { return }
        activeHighlight = nil
        if reader?.menuSelection == highlight.selection { reader?.menuSelection = nil }
    }
    var initialPageNumber: Int?
    var onInitialLayout: (() -> Void)?
    var onAnnotationLayout: (() -> Void)?

    // MARK: Reading position
    //
    // PDFKit keeps the scroll offset, not the text, when the view changes size. Pages are
    // fitted to the width, so a wider view makes every page taller and the same offset
    // lands on an earlier page. Rotation, iPad multitasking, the app switcher's snapshots
    // and presentation animations all resize the view, and that earlier page would then
    // be reported, and saved, as the reader's position. Instead, the text in the middle
    // of the view is pinned while the pages are relaid out, and the reading page is the
    // page in the middle of the view, so pinning and reporting always agree.

    /// The spot on a page to show when the reader opens, if this device remembers one for the page to open.
    var initialSpot: PDFReadingSpot?
    /// A point on a page held at a fixed place in the visible area (`reference`, in fractions of it).
    private struct ReadingAnchor { let page: PDFPage; let point: CGPoint; let reference: CGPoint }
    private var readingAnchor: ReadingAnchor?
    /// True from opening and after each resize, until layout settles or the reader touches the pages.
    private(set) var holdingPosition = true
    /// The page in the middle of the visible area.
    private(set) var readingPageIndex: Int?
    /// Called when the reading page changes, or a hold ends, so the page shown is reported.
    var onReadingPageChanged: (() -> Void)?
    /// Called once the pages come to rest, with the spot in the middle of the view.
    var onReadingSpotSettled: ((PDFReadingSpot) -> Void)?
    private var laidOutSize = CGSize.zero
    private var settleTask: Task<Void, Never>?
    private var restTask: Task<Void, Never>?
    private var scrollObservations: [NSKeyValueObservation] = []
    private var restoreQueued = false
    private var restoringAnchor = false
    /// Nonzero while UIKit or PDFKit lays the view out, when PDFKit may navigate by itself.
    private var layoutDepth = 0

    override var frame: CGRect {
        willSet { if newValue.size != frame.size { beginHold() }; layoutDepth += 1 }
        didSet { layoutDepth -= 1 }
    }
    override var bounds: CGRect {
        willSet { if newValue.size != bounds.size { beginHold() }; layoutDepth += 1 }
        didSet { layoutDepth -= 1 }
    }
    override func layoutSubviews() {
        layoutDepth += 1; defer { layoutDepth -= 1 }
        if laidOutSize != .zero, bounds.size != laidOutSize { beginHold() }
        super.layoutSubviews()
        onAnnotationLayout?()
        guard bounds.width > 0, bounds.height > 0, let document, document.pageCount > 0 else { return }
        guard laidOutSize != .zero else {
            laidOutSize = bounds.size
            let index = min(max(0, (initialPageNumber ?? 1) - 1), document.pageCount - 1)
            if let page = document.page(at: index) {
                super.go(to: page)
                readingAnchor = openingAnchor(page, spot: initialSpot?.page == index + 1 ? initialSpot : nil)
            }
            observeScrolling()
            restoreAnchor()
            readingPageIndex = index
            scheduleSettle()
            let initialLayout = onInitialLayout; onInitialLayout = nil
            initialLayout?()
            return
        }
        laidOutSize = bounds.size
        if holdingPosition { restoreAnchor() }
    }
    /// The area the bars do not cover.
    private var readingArea: CGRect { bounds.inset(by: safeAreaInsets) }
    private func readingPoint(_ reference: CGPoint) -> CGPoint {
        let area = readingArea
        return CGPoint(x: area.minX + area.width * reference.x, y: area.minY + area.height * reference.y)
    }
    private static let middle = CGPoint(x: 0.5, y: 0.5)
    /// Opens at the remembered spot, otherwise at the top of the page. A page shorter than
    /// half the view is centred instead, so the page in the middle is the page opened.
    private func openingAnchor(_ page: PDFPage, spot: PDFReadingSpot?) -> ReadingAnchor {
        let box = page.bounds(for: displayBox)
        if let spot {
            let point = CGPoint(x: box.minX + box.width * min(max(spot.x, 0), 1), y: box.maxY - box.height * min(max(spot.y, 0), 1))
            return ReadingAnchor(page: page, point: point, reference: Self.middle)
        }
        if convert(box, from: page).height < readingArea.height / 2 {
            return ReadingAnchor(page: page, point: CGPoint(x: box.midX, y: box.midY), reference: Self.middle)
        }
        return ReadingAnchor(page: page, point: CGPoint(x: box.minX, y: box.maxY), reference: .zero)
    }
    private var documentScroll: UIScrollView? {
        var parent = documentView?.superview
        while let view = parent {
            if let scroll = view as? UIScrollView { return scroll }
            parent = view.superview
        }
        return nil
    }
    private func captureAnchor(reporting: Bool = true) {
        guard laidOutSize != .zero, let document else { return }
        let reference = readingPoint(Self.middle)
        guard let page = page(for: reference, nearest: true) else { return }
        readingAnchor = ReadingAnchor(page: page, point: convert(reference, to: page), reference: Self.middle)
        let index = document.index(for: page)
        guard index != NSNotFound, index != readingPageIndex else { return }
        readingPageIndex = index
        if reporting { onReadingPageChanged?() }
    }
    private var readingSpot: PDFReadingSpot? {
        guard let anchor = readingAnchor, anchor.reference == Self.middle, let index = document?.index(for: anchor.page), index != NSNotFound else { return nil }
        let box = anchor.page.bounds(for: displayBox)
        guard box.width > 0, box.height > 0 else { return nil }
        func rounded(_ value: CGFloat) -> Double { (Double(min(max(value, 0), 1)) * 1000).rounded() / 1000 }
        return PDFReadingSpot(page: index + 1, x: rounded((anchor.point.x - box.minX) / box.width), y: rounded((box.maxY - anchor.point.y) / box.height))
    }
    private func restoreAnchor() {
        guard let anchor = readingAnchor, let scroll = documentScroll, anchor.page.document === document else { return }
        let current = convert(anchor.point, from: anchor.page), reference = readingPoint(anchor.reference)
        let inset = scroll.adjustedContentInset
        let maximum = CGPoint(x: max(-inset.left, scroll.contentSize.width + inset.right - scroll.bounds.width),
                              y: max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height))
        let offset = CGPoint(x: min(max(-inset.left, scroll.contentOffset.x + current.x - reference.x), maximum.x),
                             y: min(max(-inset.top, scroll.contentOffset.y + current.y - reference.y), maximum.y))
        guard abs(offset.x - scroll.contentOffset.x) > 0.5 || abs(offset.y - scroll.contentOffset.y) > 0.5 else { return }
        restoringAnchor = true; defer { restoringAnchor = false }
        scroll.setContentOffset(offset, animated: false)
    }
    private func beginHold() {
        guard laidOutSize != .zero else { return }
        if !holdingPosition { captureAnchor(reporting: false); holdingPosition = true }
        restTask?.cancel()
        scheduleSettle()
    }
    private func scheduleSettle() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, self.holdingPosition else { return }
            self.restoreAnchor()
            self.releaseHold()
        }
    }
    private func releaseHold() {
        settleTask?.cancel(); settleTask = nil
        guard holdingPosition else { return }
        holdingPosition = false
        let opening = readingAnchor
        captureAnchor(reporting: false)
        // Opening at the top of a page reports that page, even where the middle shows the next one.
        if let opening, opening.reference != Self.middle, let index = document?.index(for: opening.page), index != NSNotFound {
            readingPageIndex = index
        }
        onReadingPageChanged?()
        scheduleRest()
    }
    private func scheduleRest() {
        restTask?.cancel()
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, !self.holdingPosition, let spot = self.readingSpot else { return }
            self.onReadingSpotSettled?(spot)
        }
    }
    private func observeScrolling() {
        guard scrollObservations.isEmpty, let scroll = documentScroll else { return }
        scrollObservations = [
            scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.scrollGeometryChanged(scroll) }
            },
            scroll.observe(\.contentSize, options: [.new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.scrollGeometryChanged(scroll) }
            },
        ]
    }
    private func scrollGeometryChanged(_ scroll: UIScrollView) {
        guard !restoringAnchor else { return }
        guard holdingPosition else { captureAnchor(); scheduleRest(); return }
        if scroll.isTracking || scroll.isDragging || scroll.isZooming { releaseHold(); return }
        // PDFKit can rescale after layout returns; pin the anchor again once it has.
        scheduleSettle()
        guard !restoreQueued else { return }
        restoreQueued = true
        Task { [weak self] in
            guard let self else { return }
            self.restoreQueued = false
            if self.holdingPosition { self.restoreAnchor() }
        }
    }
    /// Navigation the app asks for replaces a held position. PDFKit's own navigation during layout does not.
    private func beginNavigation() {
        guard laidOutSize != .zero, layoutDepth == 0 else { return }
        releaseHold()
    }
    override func go(to page: PDFPage) {
        guard laidOutSize != .zero else {
            if let index = document?.index(for: page), index != NSNotFound { initialPageNumber = index + 1 }
            return
        }
        beginNavigation(); super.go(to: page)
    }
    override func go(to destination: PDFDestination) { beginNavigation(); super.go(to: destination) }
    override func go(to selection: PDFSelection) { beginNavigation(); super.go(to: selection) }
    override func go(to rect: CGRect, on page: PDFPage) { beginNavigation(); super.go(to: rect, on: page) }
    override func goToNextPage(_ sender: Any?) { beginNavigation(); super.goToNextPage(sender) }
    override func goToPreviousPage(_ sender: Any?) { beginNavigation(); super.goToPreviousPage(sender) }
    override func goToFirstPage(_ sender: Any?) { beginNavigation(); super.goToFirstPage(sender) }
    override func goToLastPage(_ sender: Any?) { beginNavigation(); super.goToLastPage(sender) }
    @discardableResult func dismissSelection() -> Bool {
        ReadingGlassMenu.dismiss(from: self)
        highlightMenu.dismissMenu()
        activeHighlight = nil
        guard currentSelection != nil || reader?.selection != nil || reader?.menuSelection != nil else { return false }
        clearSelection()
        reader?.selection = nil
        reader?.menuSelection = nil
        documentView?.resignFirstResponder()
        resignFirstResponder()
        return true
    }
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        if let reader { EbookLearningMenu.insert(into: builder, reader: reader, source: self) }
    }
}

@MainActor final class EbookGestures: NSObject, UIGestureRecognizerDelegate {
    let reader: EbookReaderState
    private var pdfSelectionActiveAtTouchDown = false
    private var annotationTouchStarted: CFTimeInterval = 0
    private weak var chromeTap: UITapGestureRecognizer?
    private weak var annotationPress: UILongPressGestureRecognizer?
    init(reader: EbookReaderState) { self.reader = reader }
    /// A Pencil trace began: the touch is no longer a tap or an annotation press.
    func cancelTracking() {
        for recognizer in [chromeTap, annotationPress].compactMap({ $0 }) where recognizer.isEnabled {
            recognizer.isEnabled = false; recognizer.isEnabled = true
        }
        (annotationPress?.view as? LearningPDFView)?.clearPressedPreannotation()
    }
    @discardableResult func install(on view: UIView, centerTap: Bool) -> UIScreenEdgePanGestureRecognizer {
        if centerTap {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false; tap.delegate = self
            view.addGestureRecognizer(tap)
            chromeTap = tap
            if view is LearningPDFView {
                let press = UILongPressGestureRecognizer(target: self, action: #selector(annotationPressed))
                press.minimumPressDuration = 0; press.allowableMovement = 8
                press.cancelsTouchesInView = false; press.delegate = self
                view.addGestureRecognizer(press)
                annotationPress = press
            }
            for recognizer in view.gestureRecognizers ?? [] where recognizer !== tap {
                if let other = recognizer as? UITapGestureRecognizer, other.numberOfTapsRequired > 1 { tap.require(toFail: other) }
            }
        }
        let back = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(backSwiped))
        back.edges = .left; view.addGestureRecognizer(back)
        return back
    }
    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard let view = gesture.view else { return }
        if let web = view as? LearningWebView {
            guard reader.selection == nil else { return }
            let point = gesture.location(in: web)
            Task { [weak self, weak web] in
                guard let self, let web else { return }
                let handled = try? await web.callAsyncJavaScript("return window.readerTapMarkedText(x,y)",
                    arguments: ["x":point.x / max(1, web.bounds.width), "y":point.y / max(1, web.bounds.height)], in: nil, contentWorld: .page) as? Bool
                guard handled != true, reader.selection == nil else { return }
                if reader.annotationSelection != nil { reader.annotationSelection = nil; return }
                web.dismissHighlightMenu()
                if reader.gutterSide(at: point) == nil { reader.chromeVisible.toggle() }
            }
            return
        }
        if let pdf = view as? LearningPDFView, pdf.activateMarkedText(at: gesture.location(in: view)) { return }
        if reader.annotationSelection != nil { reader.annotationSelection = nil; return }
        if pdfSelectionActiveAtTouchDown, let pdf = view as? LearningPDFView, pdf.dismissSelection() { return }
        guard reader.selection == nil else { return }
        let x = gesture.location(in: view).x / max(1, view.bounds.width)
        if reader.pageBounds != nil {
            if reader.gutterSide(at: gesture.location(in: view)) == nil { reader.chromeVisible.toggle() }
        } else if (0.25...0.75).contains(x) { reader.chromeVisible.toggle() }
    }
    @objc private func backSwiped(_ gesture: UIScreenEdgePanGestureRecognizer) {
        if gesture.state == .ended, gesture.translation(in: gesture.view).x > 70 { reader.backRequest = UUID() }
    }
    @objc private func annotationPressed(_ gesture: UILongPressGestureRecognizer) {
        guard let pdf = gesture.view as? LearningPDFView else { return }
        if gesture.state == .began { annotationTouchStarted = CACurrentMediaTime(); pdf.pressPreannotation(at: gesture.location(in: pdf)) }
        else if gesture.state == .ended, CACurrentMediaTime() - annotationTouchStarted < 0.35 { _ = pdf.presentPreannotation(at: gesture.location(in: pdf)) }
        else if gesture.state != .changed { pdf.clearPressedPreannotation() }
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if reader.drawingEnabled { return false }
        if let pdf = gestureRecognizer.view as? LearningPDFView {
            let point = touch.location(in: pdf)
            let selection = pdf.currentSelection
            if let selection, let page = pdf.page(for: point, nearest: false) {
                let bounds = pdf.convert(selection.bounds(for: page), from: page)
                if !bounds.isEmpty && bounds.insetBy(dx: -22, dy: -22).contains(point) {
                    pdf.highlightAtTouchDown = nil
                    return false
                }
            }
            let annotation = pdf.preannotation(at: point) != nil
            pdf.highlightAtTouchDown = annotation ? nil : pdf.highlight(at: point)
            if gestureRecognizer is UILongPressGestureRecognizer { return annotation }
            if annotation { return false }
            pdfSelectionActiveAtTouchDown = selection != nil || reader.selection != nil || reader.menuSelection != nil
            gestureRecognizer.cancelsTouchesInView = pdf.highlightAtTouchDown != nil
        }
        return true
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !(otherGestureRecognizer is PencilTraceGestureRecognizer) else { return false }
        return (gestureRecognizer.view as? LearningPDFView)?.highlightAtTouchDown == nil
    }
}

/// Flat page-slide geometry. The current page tracks the finger's exact travel;
/// the destination page enters from the opposite edge over a shorter, parallaxed
/// distance. Brightness is a continuous function of a page's forward shift:
/// forward darkens, center and behind stay at full brightness.
struct PageSlide {
    /// Fraction of the viewport the incoming page begins beyond the leading edge.
    static let incomingInset: CGFloat = 0.16
    /// Peak veil applied to the animating page at the far end of its travel.
    static let veilStrength: CGFloat = 0.1

    static func progress(travel: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return max(0, travel / width)
    }
    /// The turning leaf always travels the finger's full distance; the page it
    /// reveals only parallaxes the short inset. `advances` selects which page is
    /// the leaf: the current page going forward, the previous page going back.
    static func outgoingOffset(progress: CGFloat, width: CGFloat, forward: Bool, advances: Bool) -> CGFloat {
        let p = min(1, max(0, progress))
        let direction: CGFloat = forward ? -1 : 1
        return advances ? direction * p * width : direction * incomingInset * width * p
    }
    static func incomingOffset(progress: CGFloat, width: CGFloat, forward: Bool, advances: Bool) -> CGFloat {
        let p = min(1, max(0, progress))
        let direction: CGFloat = forward ? 1 : -1
        return advances ? direction * incomingInset * width * (1 - p) : direction * width * (1 - p)
    }
    /// Brightness as a function of displacement toward the next page. The veil
    /// ramps in from center and never lightens past full brightness.
    static func veilAlpha(forwardOffset: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let reach = width * incomingInset
        return min(1, abs(forwardOffset) / reach) * veilStrength
    }
    /// Whether the veil at this displacement darkens (forward) or lightens (behind).
    static func veilDarkens(forwardOffset: CGFloat) -> Bool { forwardOffset >= 0 }
    /// Decide a release from the projected landing point, so a quick flick is
    /// enough and a deliberate reverse release cancels. `velocity` is viewport
    /// widths per second in the advancing direction.
    static func commits(progress: CGFloat, velocity: CGFloat) -> Bool {
        let projected = progress + velocity * 0.16
        return projected > 0.3 || (progress > 0.05 && velocity > 0.3)
    }
}

/// Critically damped spring shared by both pages. It carries the release
/// velocity into the endpoint and decays exponentially without overshoot, so the
/// page always comes to a natural, physical halt.
struct PageTurnSpring {
    let from: CGFloat
    let target: CGFloat
    let velocity: CGFloat
    /// Angular frequency. Lower is slower and more stately.
    var omega: CGFloat = 9

    var duration: Double { 5.5 / Double(omega) }
    func value(at time: CGFloat) -> CGFloat {
        let seconds = CGFloat(min(1, max(0, time))) * CGFloat(duration)
        let displacement = from - target
        let slope = velocity + omega * displacement
        return target + (displacement + slope * seconds) * exp(-omega * seconds)
    }
    func settledValue(at time: CGFloat) -> CGFloat {
        let time = min(1, max(0, time))
        return value(at: time) - (value(at: 1) - target) * time
    }
    /// Physical velocity, including the same endpoint correction as the position.
    func settledVelocity(at time: CGFloat) -> CGFloat {
        let seconds = min(1, max(0, time)) * CGFloat(duration)
        let slope = velocity + omega * (from - target)
        return (velocity - omega * slope * seconds) * exp(-omega * seconds)
            - (value(at: 1) - target) / CGFloat(duration)
    }
}

@MainActor final class EPUBPageTurn: NSObject, UIGestureRecognizerDelegate {
    private weak var web: WKWebView?
    private let reader: EbookReaderState
    private var snapshot: UIImage?
    private var snapshotID = UUID()
    private struct SwipePreviews {
        let size: CGSize
        var images: [Bool: UIImage]
    }
    private var swipePreviews: [String: SwipePreviews] = [:]
    private var preloadOrder: [String] = []
    private var preparedNeighbors: SwipePreviews?
    private var neighborPreparation: Task<Void, Never>?
    private var preloadRenderer: EPUBPreloadRenderer?
    private var resolvedSwipeImage: UIImage?
    private var pinnedIncoming = false
    private var outgoing: UIView?
    private var incoming: UIView?
    private var outgoingImage: UIImageView?
    private var incomingImage: UIImageView?
    private var outgoingVeil: UIView?
    private var incomingVeil: UIView?
    private var outgoingShadow: UIView?
    private var incomingShadow: UIView?
    private var sourceCopies: [UIView] = []
    private var progress: CGFloat = 0
    private var dragOrigin: CGFloat = 0
    private var forward = true
    private var advances = true
    private var previewReady = false
    private var requestedCommit: Bool?
    private var resolvingTurn = false
    private var settlingTurn = false
    private var motionFinished = false
    private var launchVelocity: CGFloat = 0
    private var settlementDriver: PageTurnFrames?
    private var queuedTurns: [Bool] = []
    private var turnInFlight = false
    private var preparingTap = false
    private var stopped = false
    private var tapPreparation: Task<Void, Never>?
    private var pendingTaps: [Bool] = []
    let pan = UIPanGestureRecognizer()

    init(web: WKWebView, reader: EbookReaderState) {
        self.web = web; self.reader = reader
        super.init()
        pan.addTarget(self, action: #selector(dragged))
        pan.delegate = self; pan.maximumNumberOfTouches = 1
        web.addGestureRecognizer(pan)
    }
    func prepare() {
        guard !stopped, !turnInFlight, !preparingTap, let web, web.bounds.width > 0 else { return }
        let request = UUID(); snapshotID = request
        let location = reader.location
        preparedNeighbors = location.flatMap { swipePreviews[$0] }.flatMap { $0.size == web.bounds.size ? $0 : nil }
        Task { [weak self] in
            guard let self else { return }
            let image = await self.captureWebImage(hiding: [])
            guard self.snapshotID == request, self.reader.location == location,
                  !self.turnInFlight, !self.preparingTap, !self.stopped else { return }
            self.snapshot = image
            if let image { await self.prepareSwipePreviews(source: image) }
        }
    }
    func pageArrived() {
        prepare()
    }
    func prime() async {
        snapshotID = UUID(); preparedNeighbors = nil
        let image = await captureWebImage(hiding: [])
        if !stopped {
            snapshot = image
            if let image { await prepareSwipePreviews(source: image) }
        }
    }
    /// Drop a captured page so the next turn re-reads the current appearance
    /// (theme, size, or leading changes would otherwise animate a stale sheet).
    func invalidateSnapshot() {
        snapshotID = UUID(); snapshot = nil
        neighborPreparation?.cancel()
        swipePreviews.removeAll(); preloadOrder.removeAll(); preparedNeighbors = nil
    }

    /// Taps update the EPUB directly. Only swipes install animated sheets.
    func requestTurn(advancing: Bool) {
        guard !stopped, reader.ready, reader.selection == nil else { return }
        if turnInFlight {
            queuedTurns.append(advancing)
            return
        }
        if !preparingTap && pendingTaps.isEmpty {
            guard advancing ? !reader.atEnd : !reader.atStart else { return }
        }
        pendingTaps.append(advancing)
        reader.pageTurns += 1
        snapshotID = UUID(); snapshot = nil; preparedNeighbors = nil
        neighborPreparation?.cancel()
        renderPendingTaps()
    }

    private func renderPendingTaps() {
        guard !preparingTap else { return }
        preparingTap = true
        tapPreparation = Task { [weak self] in
            guard let self, let web = self.web else { return }
            defer { self.preparingTap = false; self.prepare() }
            while !self.pendingTaps.isEmpty && !Task.isCancelled {
                let batch = self.pendingTaps
                self.pendingTaps.removeAll()
                do {
                    _ = try await web.callAsyncJavaScript("return await window.readerTap(actions)",
                        arguments: ["actions": batch.map { $0 ? "next" : "previous" }], in: nil, contentWorld: .page)
                    guard !Task.isCancelled else { return }
                } catch {
                    _ = try? await web.callAsyncJavaScript("return await window.readerTurn('cancel')", arguments: [:], in: nil, contentWorld: .page)
                    self.pendingTaps.removeAll()
                }
            }
        }
    }
    func stop() {
        stopped = true
        preloadRenderer?.stop(); preloadRenderer = nil
        queuedTurns.removeAll(); pendingTaps.removeAll()
        tapPreparation?.cancel(); tapPreparation = nil
        neighborPreparation?.cancel()
        settlementDriver?.stop()
        sourceCopies.forEach { $0.removeFromSuperview() }; sourceCopies.removeAll()
        for view in [outgoing, incoming, outgoingVeil, incomingVeil, outgoingShadow, incomingShadow] { view?.removeFromSuperview() }
        invalidateSnapshot()
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let web else { return false }
        return touch.location(in: web).x > 24
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let web else { return false }
        guard gestureRecognizer === pan else { return reader.ready && reader.selection == nil }
        return claimDrag(translation: pan.translation(in: web), velocity: pan.velocity(in: web))
    }
    func claimDrag(translation: CGPoint, velocity: CGPoint) -> Bool {
        guard reader.ready, reader.selection == nil, !preparingTap else { return false }
        let movement = translation == .zero ? velocity : translation
        guard abs(movement.x) > abs(movement.y) else { return false }
        if turnInFlight {
            guard !settlingTurn else { return false }
            // Claim the existing sheets before UIKit delivers .began. Otherwise
            // the old completion can restore the renderer between those calls.
            settlementDriver?.stop(); settlementDriver = nil
            requestedCommit = nil; resolvingTurn = false; motionFinished = false
            return true
        }
        let requestingNext = reader.rightToLeft ? movement.x > 0 : movement.x < 0
        return requestingNext ? !reader.atEnd : !reader.atStart
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
    @objc private func dragged() {
        guard let web else { return }
        switch pan.state {
        case .began:
            if turnInFlight {
                settlementDriver?.stop(); settlementDriver = nil
                dragOrigin = progress * web.bounds.width * (forward ? -1 : 1)
                updateDrag(translation: dragOrigin + pan.translation(in: web).x)
                return
            }
            dragOrigin = 0
            let translation = pan.translation(in: web)
            forward = (translation.x == 0 ? pan.velocity(in: web).x : translation.x) < 0
            advances = reader.rightToLeft ? !forward : forward
            launchVelocity = 0
            if !UIAccessibility.isReduceMotionEnabled {
                beginTurn(advancing: advances, forward: forward, translation: pan.translation(in: web).x)
            }
        case .changed:
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            updateDrag(translation: dragOrigin + pan.translation(in: web).x)
        case .ended:
            let raw = pan.velocity(in: web).x * (forward ? -1 : 1)
            launchVelocity = raw / max(1, web.bounds.width)
            if UIAccessibility.isReduceMotionEnabled {
                if PageSlide.commits(progress: progress, velocity: launchVelocity) { reader.navigate(advances ? "next" : "previous") }
                return
            }
            if turnInFlight {
                releaseDrag(velocity: launchVelocity)
            } else if PageSlide.commits(progress: progress, velocity: launchVelocity) {
                reader.navigate(advances ? "next" : "previous")
            }
        case .cancelled, .failed:
            releaseDrag(velocity: 0, cancelled: true)
        default: break
        }
    }
    func updateDrag(translation: CGFloat) {
        guard let web else { return }
        let travel = max(0, translation * (forward ? -1 : 1))
        progress = PageSlide.progress(travel: travel, width: max(1, web.bounds.width))
        pose()
    }

    func beginTurn(advancing: Bool, forward: Bool, translation: CGFloat = 0) {
        guard !stopped else { return }
        snapshotID = UUID()
        neighborPreparation?.cancel()
        turnInFlight = true
        advances = advancing; self.forward = forward
        progress = 0; launchVelocity = 0
        previewReady = false; requestedCommit = nil; resolvingTurn = false; motionFinished = false
        // Install the current page synchronously. Destination rendering must
        // never gate the finger's movement or accumulate a hidden translation.
        let previews = reader.location.flatMap { swipePreviews[$0] } ?? preparedNeighbors
        let destination = previews?.size == web?.bounds.size ? previews?.images[advancing] : nil
        pinnedIncoming = destination != nil; resolvedSwipeImage = nil
        installOverlays(image: snapshot, destination: destination)
        updateDrag(translation: translation)
        Task { [weak self] in
            guard let self, let web = self.web else { return }
            guard let image = await self.ensureSnapshot(), !self.stopped else { self.resetTurn(); return }
            self.outgoingImage?.image = image
            self.sourceCopies.forEach { $0.removeFromSuperview() }; self.sourceCopies.removeAll()
            do {
                _ = try await web.callAsyncJavaScript("return await window.readerTurn(action)",
                    arguments: ["action": advancing ? "next" : "previous"], in: nil, contentWorld: .page)
            } catch { self.previewReady = true; self.finish(to: 0, restore: true); return }
            // Overlays live outside the web view, so a snapshot never captures them.
            let destination = await self.captureWebImage(hiding: [])
            guard !self.stopped else { self.resetTurn(); return }
            guard let destination else { self.previewReady = true; self.finish(to: 0, restore: true); return }
            self.resolvedSwipeImage = destination
            if let location = try? await web.callAsyncJavaScript("return window.readerPreviewLocation?.()", arguments: [:], in: nil, contentWorld: .page) as? String {
                var previews = self.swipePreviews[location].flatMap { $0.size == web.bounds.size ? $0.images : nil } ?? [:]
                previews[!advancing] = image
                self.swipePreviews[location] = SwipePreviews(size: web.bounds.size, images: previews)
            }
            self.previewReady = true
            if !self.pinnedIncoming {
                self.incomingImage?.image = destination
                self.pinnedIncoming = true
            }
            self.pose()
            if self.motionFinished { self.settle(restore: self.requestedCommit != true) }
            else { self.resolveTurn() }
        }
    }
    func releaseDrag(velocity: CGFloat, cancelled: Bool = false) {
        launchVelocity = velocity
        requestedCommit = !cancelled && PageSlide.commits(progress: progress, velocity: velocity)
        resolveTurn()
    }
    private func resolveTurn() {
        guard let commit = requestedCommit, !resolvingTurn else { return }
        resolvingTurn = true
        if commit { finish(to: 1) } else { finish(to: 0, restore: true) }
    }
    private func prepareSwipePreviews(source: UIImage) async {
        if let neighborPreparation {
            await neighborPreparation.value
            guard self.neighborPreparation == nil, !preparingTap, !turnInFlight, !stopped else { return }
        }
        guard !stopped, reader.selection == nil, let web else { return }
        let generation = snapshotID
        let operation = Task { [weak self] in
            guard let self else { return }
            defer { self.neighborPreparation = nil }
            guard let location = try? await web.callAsyncJavaScript("return window.readerPreviewLocation?.()", arguments: [:], in: nil, contentWorld: .page) as? String,
                  !Task.isCancelled, !self.stopped, self.snapshotID == generation,
                  let renderer = await self.preloader() else { return }
            await self.preloadPages(renderer: renderer, source: source, location: location, generation: generation)
        }
        neighborPreparation = operation
        await operation.value
    }

    private func cachePreloaded(_ pages: SwipePreviews, at location: String) {
        swipePreviews[location] = pages
        preloadOrder.removeAll { $0 == location }
        preloadOrder.append(location)
        while preloadOrder.count > 10 { swipePreviews[preloadOrder.removeFirst()] = nil }
    }

    private func preloader() async -> EPUBPreloadRenderer? {
        if let preloadRenderer { return preloadRenderer }
        guard let web, let url = web.url, url.isFileURL,
              let arguments = try? await web.callAsyncJavaScript("return window.readerPreloadConfiguration?.()", arguments: [:], in: nil, contentWorld: .page) as? [String: Any],
              !Task.isCancelled, !stopped else { return nil }
        let renderer = EPUBPreloadRenderer(frame: web.frame)
        renderer.web.isOpaque = web.isOpaque
        renderer.web.backgroundColor = web.backgroundColor
        renderer.web.scrollView.bounces = web.scrollView.bounces
        renderer.web.scrollView.contentInsetAdjustmentBehavior = web.scrollView.contentInsetAdjustmentBehavior
        preloadRenderer = renderer
        web.superview?.insertSubview(renderer.web, belowSubview: web)
        do {
            try await renderer.load(url)
            _ = try await renderer.web.callAsyncJavaScript("await window.openBook(base64, location, fonts, theme, bookmarks)", arguments: arguments, in: nil, contentWorld: .page)
            return renderer
        } catch {
            renderer.stop(); preloadRenderer = nil
            return nil
        }
    }

    private func preloadPages(renderer: EPUBPreloadRenderer, source: UIImage, location: String, generation: UUID) async {
        guard let web, !Task.isCancelled, snapshotID == generation, !stopped else { return }
        let preview = renderer.web
        preview.frame = web.frame
        preview.backgroundColor = web.backgroundColor
        let size = web.bounds.size
        do {
            guard let state = try await web.callAsyncJavaScript("return window.readerPreloadState()", arguments: [:], in: nil, contentWorld: .page) as? [String: Any] else { return }
            var retained: Set<String> = [location]
            var states = [true: state, false: state]
            var locations = [true: location, false: location]
            var images = [true: source, false: source]
            var edges: Set<Bool> = []
            var annotatedDirections = Set<Bool>()
            // Warm both immediate neighbors before extending the lookahead.
            for advancing in [advances, !advances, advances, advances, !advances, !advances] {
                if edges.contains(advancing) { continue }
                guard !Task.isCancelled, snapshotID == generation, !stopped else { return }
                _ = try await preview.callAsyncJavaScript("await window.readerPreloadRestore(state)", arguments: ["state": states[advancing]!], in: nil, contentWorld: .page)
                let previous = locations[advancing]!
                guard let next = try await preview.callAsyncJavaScript("return await window.readerPreloadStep(advancing)", arguments: ["advancing": advancing], in: nil, contentWorld: .page) as? String else { break }
                if next == previous {
                    edges.insert(advancing)
                    continue
                }
                if reader.preannotations?.enabled == true, annotatedDirections.insert(advancing).inserted,
                   let values = try await preview.callAsyncJavaScript("return window.readerAnnotationViewport()", arguments: [:], in: nil, contentWorld: .page) as? [[String: String]] {
                    let units = values.compactMap { value -> EbookAnnotationUnit? in
                        guard let location = value["location"], let text = value["text"] else { return nil }
                        return EbookAnnotationUnit(location: location, text: text)
                    }
                    reader.receiveAnnotationUnits(units, origin: location, neighbor: true)
                }
                guard let image = await captureWebImage(hiding: [], from: preview),
                      !Task.isCancelled, snapshotID == generation, !stopped else { return }
                var before = swipePreviews[previous].flatMap { $0.size == size ? $0.images : nil } ?? [:]
                before[advancing] = image
                cachePreloaded(SwipePreviews(size: size, images: before), at: previous)
                var after = swipePreviews[next].flatMap { $0.size == size ? $0.images : nil } ?? [:]
                after[!advancing] = images[advancing]!
                cachePreloaded(SwipePreviews(size: size, images: after), at: next)
                preparedNeighbors = swipePreviews[location]
                retained.insert(next)
                locations[advancing] = next; images[advancing] = image
                guard let nextState = try await preview.callAsyncJavaScript("return window.readerPreloadState()", arguments: [:], in: nil, contentWorld: .page) as? [String: Any] else { return }
                states[advancing] = nextState
            }
            swipePreviews = swipePreviews.filter { retained.contains($0.key) }
            preloadOrder.removeAll { !retained.contains($0) }
        } catch { }
    }

    private func ensureSnapshot() async -> UIImage? {
        if let snapshot { return snapshot }
        return await captureWebImage(hiding: [])
    }
    private func captureWebImage(hiding views: [UIView?], from preview: WKWebView? = nil) async -> UIImage? {
        guard let web = preview ?? self.web else { return nil }
        let hidden = views.compactMap { $0 }.filter { !$0.isHidden }
        hidden.forEach { $0.isHidden = true }
        let configuration = WKSnapshotConfiguration(); configuration.afterScreenUpdates = true
        func capture() async -> UIImage? {
            await withCheckedContinuation { continuation in
                web.takeSnapshot(with: configuration) { image, _ in continuation.resume(returning: image) }
            }
        }
        var image = await capture()
        // A newly displayed WebKit surface can return a uniform bitmap before
        // its remote content layer reaches UIKit, despite afterScreenUpdates.
        // Retry once after another paint; genuinely blank book pages stay valid.
        if let first = image, !Self.hasImageDetail(first) {
            _ = try? await web.callAsyncJavaScript("await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))", arguments: [:], in: nil, contentWorld: .page)
            image = await capture()
        }
        hidden.forEach { $0.isHidden = false }
        return image
    }
    private static func hasImageDetail(_ image: UIImage) -> Bool {
        guard let image = image.cgImage else { return false }
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return Int(pixels.max() ?? 0) - Int(pixels.min() ?? 0) > 8
    }
    private func installOverlays(image: UIImage?, destination: UIImage?) {
        guard let web else { return }
        let host = web.superview ?? web
        let stage = host.bounds
        let paper = web.backgroundColor ?? LeximoryPalette.paperUI
        let radius = displayCornerRadius(for: web)
        func pageContainer() -> UIView {
            let view = UIView(frame: stage)
            // Each sheet shares the screen's rounded corners as it slides.
            view.backgroundColor = paper
            view.isUserInteractionEnabled = false
            view.layer.cornerRadius = radius
            view.layer.cornerCurve = .continuous
            view.clipsToBounds = radius > 0
            return view
        }
        func pageImage(in container: UIView) -> UIImageView {
            // The whole screen is the paper, so each sheet is full-screen with the
            // book image where the web view sits inside it.
            let imageView = UIImageView(frame: web.convert(web.bounds, to: container))
            imageView.contentMode = .scaleToFill; imageView.isUserInteractionEnabled = false
            container.addSubview(imageView)
            return imageView
        }
        let incoming = pageContainer()
        let incomingImage = pageImage(in: incoming); incomingImage.image = destination
        let outgoing = pageContainer()
        let outgoingImage = pageImage(in: outgoing); outgoingImage.image = image
        if image == nil {
            // A cold first swipe still gets immediate rendered content. Keep
            // WebKit stationary and use its onscreen copies until capture ends.
            for container in [outgoing] {
                if let copy = web.snapshotView(afterScreenUpdates: false) {
                    copy.frame = web.convert(web.bounds, to: container)
                    container.addSubview(copy); sourceCopies.append(copy)
                }
            }
        }
        let incomingVeil = makeVeil(frame: stage, radius: radius)
        let outgoingVeil = makeVeil(frame: stage, radius: radius)
        let incomingShadow = makeShadow(frame: stage, radius: radius)
        let outgoingShadow = makeShadow(frame: stage, radius: radius)
        // The turning leaf always sits above the page it reveals: the current page
        // going forward, the previous page coming back over it. Each leaf casts an
        // extremely soft shadow so its contour reads against the page below.
        let order = advances
            ? [incomingShadow, incoming, incomingVeil, outgoingShadow, outgoing, outgoingVeil]
            : [outgoingShadow, outgoing, outgoingVeil, incomingShadow, incoming, incomingVeil]
        order.forEach { host.addSubview($0) }
        self.incoming = incoming; self.incomingImage = incomingImage
        self.outgoing = outgoing; self.outgoingImage = outgoingImage
        self.incomingVeil = incomingVeil; self.outgoingVeil = outgoingVeil
        self.incomingShadow = incomingShadow; self.outgoingShadow = outgoingShadow
        pose()
    }
    private func makeVeil(frame: CGRect, radius: CGFloat) -> UIView {
        let veil = UIView(frame: frame)
        veil.isUserInteractionEnabled = false
        veil.alpha = 0
        veil.layer.cornerRadius = radius
        veil.layer.cornerCurve = .continuous
        veil.clipsToBounds = radius > 0
        return veil
    }
    private func makeShadow(frame: CGRect, radius: CGFloat) -> UIView {
        let shadow = UIView(frame: frame)
        shadow.isUserInteractionEnabled = false
        shadow.backgroundColor = .clear
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowOpacity = 0.06
        shadow.layer.shadowRadius = 12
        shadow.layer.shadowOffset = .zero
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: radius).cgPath
        return shadow
    }
    private func displayCornerRadius(for view: UIView) -> CGFloat {
        let selector = NSSelectorFromString("_displayCornerRadius")
        guard let screen = view.window?.screen, screen.responds(to: selector) else { return 0 }
        return (screen.value(forKey: "_displayCornerRadius") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
    }
    private func pose() {
        guard let web else { return }
        let width = max(1, web.bounds.width)
        // Both sheets already contain rendered source content, so they can
        // track the finger while the actual destination is still rendering.
        let settled = progress
        let outgoingOffset = PageSlide.outgoingOffset(progress: settled, width: width, forward: forward, advances: advances)
        let incomingOffset = PageSlide.incomingOffset(progress: settled, width: width, forward: forward, advances: advances)
        outgoing?.transform = CGAffineTransform(translationX: outgoingOffset, y: 0)
        outgoingVeil?.transform = outgoing?.transform ?? .identity
        outgoingShadow?.transform = outgoing?.transform ?? .identity
        incoming?.transform = CGAffineTransform(translationX: incomingOffset, y: 0)
        incomingVeil?.transform = incoming?.transform ?? .identity
        incomingShadow?.transform = incoming?.transform ?? .identity
        applyVeil(to: outgoingVeil, offset: outgoingOffset, width: width)
        applyVeil(to: incomingVeil, offset: incomingOffset, width: width)
    }
    private func applyVeil(to veil: UIView?, offset: CGFloat, width: CGFloat) {
        guard let veil, let web else { return }
        let forwardOffset = reader.rightToLeft ? -offset : offset
        let dark = web.traitCollection.userInterfaceStyle == .dark
        // Every page follows the same law: forward shift moves it away from the
        // paper, centre and behind stay at full brightness.
        veil.backgroundColor = (PageSlide.veilDarkens(forwardOffset: forwardOffset) != dark) ? .black : .white
        veil.alpha = PageSlide.veilAlpha(forwardOffset: forwardOffset, width: width)
    }
    private func finish(to target: CGFloat, restore: Bool = false) {
        guard turnInFlight, !stopped else { resetTurn(); return }
        settlementDriver?.stop()
        motionFinished = false
        let from = min(1, max(0, progress))
        // A spring carries the finger's release velocity and eases into the
        // endpoint, so the motion never starts or stops abruptly. Both the leaving
        // and the incoming page ride the same trajectory. The linear correction
        // lands the spring exactly on target, so the last pixels never jump.
        let velocity = max(-8, min(8, launchVelocity))
        let spring = PageTurnSpring(from: from, target: target, velocity: velocity, omega: 9)
        let driver = PageTurnFrames(duration: spring.duration, update: { [weak self] elapsed in
            self?.progress = spring.settledValue(at: elapsed)
            self?.pose()
        }, completion: { [weak self] in
            self?.settlementDriver = nil
            self?.settle(restore: restore)
        })
        settlementDriver = driver
        driver.start()
    }
    private func settle(restore: Bool) {
        motionFinished = true
        // Motion follows the release immediately. Only removing its sheets
        // waits for WebKit to have the committed or cancelled page ready.
        guard previewReady, !settlingTurn else { return }
        settlingTurn = true
        Task { [weak self] in
            guard let self else { return }
            if let web = self.web {
                _ = try? await web.callAsyncJavaScript("return await window.readerTurn(action)",
                    arguments: ["action": restore ? "cancel" : "commit"], in: nil, contentWorld: .page)
            }
            if !restore { self.snapshot = self.resolvedSwipeImage }
            self.resetTurn()
        }
    }
    private func resetTurn() {
        sourceCopies.forEach { $0.removeFromSuperview() }; sourceCopies.removeAll()
        for view in [outgoing, incoming, outgoingVeil, incomingVeil, outgoingShadow, incomingShadow] { view?.removeFromSuperview() }
        outgoing = nil; incoming = nil; outgoingImage = nil; incomingImage = nil
        outgoingVeil = nil; incomingVeil = nil; outgoingShadow = nil; incomingShadow = nil
        progress = 0; dragOrigin = 0; launchVelocity = 0; previewReady = false
        requestedCommit = nil; resolvingTurn = false; settlingTurn = false; motionFinished = false
        resolvedSwipeImage = nil; pinnedIncoming = false
        settlementDriver?.stop(); settlementDriver = nil; turnInFlight = false
        prepare()
        let taps = queuedTurns
        queuedTurns.removeAll()
        for advancing in taps { requestTurn(advancing: advancing) }
    }
}

@MainActor private final class EPUBPreloadRenderer: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let web: WKWebView
    private var loaded: CheckedContinuation<Void, Error>?
    init(frame: CGRect) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: frame, configuration: configuration)
        super.init()
        web.isUserInteractionEnabled = false
        web.isAccessibilityElement = false
        web.accessibilityElementsHidden = true
        web.navigationDelegate = self
        configuration.userContentController.add(self, name: "reader")
    }
    func load(_ url: URL) async throws {
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume(); loaded = nil
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error); loaded = nil
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error); loaded = nil
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) { }
    func stop() {
        loaded?.resume(throwing: CancellationError()); loaded = nil
        web.stopLoading(); web.removeFromSuperview()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
        web.navigationDelegate = nil
    }
}

@MainActor private final class PageTurnFrames: NSObject {
    private var link: CADisplayLink?
    private var started: CFTimeInterval = 0
    private let duration: CFTimeInterval
    private let update: (CGFloat) -> Void
    private let completion: () -> Void
    init(duration: CFTimeInterval, update: @escaping (CGFloat) -> Void, completion: @escaping () -> Void) {
        self.duration = duration; self.update = update; self.completion = completion
    }
    func start() {
        update(0)
        started = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        self.link = link; link.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ link: CADisplayLink) {
        let t = min(1, max(0, (link.timestamp - started) / duration))
        update(CGFloat(t))
        if t == 1 { stop(); completion() }
    }
    func stop() { link?.invalidate(); link = nil }
}
