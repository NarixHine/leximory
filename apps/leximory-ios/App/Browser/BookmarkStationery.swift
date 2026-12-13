import SwiftUI
import LeximoryCore

// A small stationary grain tile keeps the material still while the layers move.
private struct PaperGrain: View {
    private static let tile: UIImage = {
        var seed: UInt32 = 17
        let pixels = (0..<(128 * 128)).map { _ -> UInt8 in
            seed = seed &* 1664525 &+ 1013904223
            return UInt8(seed >> 24)
        }
        let data = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: 128, height: 128, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 128,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: data, decode: nil,
                            shouldInterpolate: false, intent: .defaultIntent)!
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }()

    var body: some View {
        Image(uiImage: Self.tile).resizable(resizingMode: .tile)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct FolderBack: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 13))
        path.addQuadCurve(to: CGPoint(x: 13, y: 0), control: .zero)
        path.addLine(to: CGPoint(x: 52, y: 0))
        path.addCurve(to: CGPoint(x: 81, y: 13), control1: CGPoint(x: 66, y: 0), control2: CGPoint(x: 65, y: 13))
        path.addLine(to: CGPoint(x: 147, y: 13))
        path.addQuadCurve(to: CGPoint(x: 160, y: 26), control: CGPoint(x: 160, y: 13))
        path.addLine(to: CGPoint(x: 160, y: 104))
        path.addQuadCurve(to: CGPoint(x: 146, y: 118), control: CGPoint(x: 160, y: 118))
        path.addLine(to: CGPoint(x: 14, y: 118))
        path.addQuadCurve(to: CGPoint(x: 0, y: 104), control: CGPoint(x: 0, y: 118))
        path.closeSubpath()
        return path.applying(.init(scaleX: rect.width / 160, y: rect.height / 118))
    }
}

struct BookmarkFolderTitle: View {
    let name: String
    let size: CGFloat
    let role: DisplayRole

    init(name: String, role: DisplayRole) { self.name = name; self.size = role.size; self.role = role }
    /// An off-step size for shelf titles, scaled with the headline style.
    init(name: String, size: CGFloat) { self.name = name; self.size = size; self.role = .headline }

    private static let coverage = CTFontCopyCharacterSet(
        LeximoryTypography.face("Fontquan-XinYiJiXiangSong-Regular", size: 17)
    ) as CharacterSet

    /// A name 吉祥宋 cannot set whole switches all its Han and kana to 寒蝉端黑宋 rather than mixing serifs.
    static func needsChill(_ name: String) -> Bool {
        name.precomposedStringWithCanonicalMapping.unicodeScalars.contains { scalar in
            // Only letters determine the face. Emoji, separators and numbering stay incidental.
            scalar.properties.isAlphabetic && !scalar.properties.isEmoji && !coverage.contains(scalar)
        }
    }

    var body: some View {
        Text(name).displayFont(size: size, relativeTo: role, chill: Self.needsChill(name))
    }
}

struct FolderArtwork: View {
    let library: CatalogLibrary
    let count: Int?
    let open: Bool

    // A neutral pair for unloaded folders. A known empty folder has no inserts.
    private var sheets: Int { min(count ?? 2, 4) }

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    private var highlighter: EbookHighlightColor { Self.highlighter(library.language) }

    static func highlighter(_ language: String) -> EbookHighlightColor {
        switch language {
        case "en": .green
        case "ja": .pink
        case "zh": .yellow
        case "fr": .blue
        default: .purple
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            // A little paper in the dye keeps the highlighter colours from reading as plastic.
            let base = Color(uiColor: highlighter.ink.withAlphaComponent(1))
                .mix(with: Color(actionTone: 0xF4EEE2), by: scheme == .dark ? 0.06 : 0.26)
            let light = base.mix(with: .white, by: 0.14)
            let pocket = RoundedRectangle(cornerRadius: width * 0.085)
            ZStack(alignment: .bottom) {
                FolderBack().fill(base)
                    .frame(width: width * 0.94, height: height * 0.96)
                ForEach(0..<sheets, id: \.self) { sheet in
                    let depth = sheets - 1 - sheet
                    RoundedRectangle(cornerRadius: width * 0.038)
                        .fill(Color(actionTone: [0xFFFFFC, 0xFFF7E5, 0xFFFDF9, 0xFFEDC7][depth]))
                        .overlay(alignment: .topLeading) {
                            if depth == 0 {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach([0.49, 0.68, 0.59], id: \.self) { length in
                                        Capsule().fill(Color(actionTone: 0x53564E).opacity(0.22)).frame(width: width * length, height: 2)
                                    }
                                }.padding(width * 0.085)
                            }
                        }
                        .frame(width: width * 0.81, height: height * 0.72)
                        .shadow(color: .black.opacity(0.16), radius: 2, y: -1)
                        .rotationEffect(.degrees([-2, 4, -5, 3][depth]))
                        .offset(y: -height * (open ? 0.035 + CGFloat(depth) * 0.019 : 0.067 + CGFloat(depth) * 0.036))
                }
                pocket.fill(LinearGradient(colors: [light.opacity(opaque ? 1 : 0.68), base.opacity(opaque ? 1 : 0.88)],
                                           startPoint: .top, endPoint: .bottom))
                    .overlay { PaperGrain().opacity(0.06).clipShape(pocket) }
                    .overlay {
                        pocket.strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.2), base],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                    .overlay {
                        // Archive-sized folders take a smaller tab so the label keeps the folder's proportions.
                        let small = width < 190
                        Text(library.preview.localizedLanguage)
                            .interfaceFont(width < 130 ? .caption2 : small ? .caption : .subheadline, semibold: true)
                            .foregroundStyle(Color(actionTone: 0x302F2B))
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .padding(.horizontal, small ? 8 : 12).padding(.vertical, small ? 3 : 4)
                            .frame(minWidth: width * 0.44)
                            .background(Color(actionTone: 0xFFFCF0), in: .rect(cornerRadius: small ? 3 : 4))
                            .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                            .padding(.horizontal, 8)
                            .offset(y: open ? -height * 0.09 : 0)
                    }
                    .frame(height: height * 0.66)
                    .rotation3DEffect(.degrees(open ? -38 : -9), axis: (1, 0, 0), anchor: .bottom, perspective: 0.32)
            }
            .frame(width: width, height: height, alignment: .bottom)
            .shadow(color: base.opacity(0.13), radius: 4, y: 4)
        }
        .accessibilityHidden(true)
    }
}

private struct WritingPaper: View {
    @Environment(\.colorScheme) private var scheme

    // Bake the fibers once. The sheets move, but the grain stays attached to each one.
    private static let fibers: UIImage = {
        let size = CGSize(width: 184, height: 184)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        var seed: UInt32 = 27
        func sample() -> CGFloat {
            seed = seed &* 1664525 &+ 1013904223
            return CGFloat(seed >> 8) / 16777216
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setLineCap(.round)
            for index in 0..<4200 {
                let x = sample() * size.width
                let y = sample() * size.height
                let length = 0.4 + sample() * sample() * 6
                let angle = sample() * .pi
                context.setLineWidth(0.25 + sample() * 0.48)
                context.setStrokeColor(UIColor(white: index.isMultiple(of: 3) ? 0.18 : 1, alpha: 0.04 + sample() * 0.1).cgColor)
                context.move(to: CGPoint(x: x, y: y))
                context.addQuadCurve(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length),
                                     control: CGPoint(x: x + cos(angle) * length * 0.5, y: y + sin(angle) * length * 0.5 + sample()))
                context.strokePath()
            }
        }
    }()

    var body: some View {
        let dark = scheme == .dark
        let page = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 4,
                                          bottomTrailingRadius: 16, topTrailingRadius: 3)
        let shades: [UInt32] = dark ? [0x353533, 0x2B2B29, 0x30302D] : [0xFFFFFF, 0xF7F8F7, 0xFFFFFF]
        page.fill(LinearGradient(colors: shades.map { Color(actionTone: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    PaperGrain().opacity(dark ? 0.055 : 0.037)
                    Image(uiImage: Self.fibers).resizable(resizingMode: .tile).opacity(dark ? 0.42 : 0.64)
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.44),
                        .init(color: .black.opacity(0.075), location: 0.63),
                        .init(color: .white.opacity(0.48), location: 0.69),
                        .init(color: .black.opacity(0.12), location: 0.96)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: 27, height: 27)
                }
                .clipShape(page)
            }
            .overlay { page.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .black.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7) }
            .compositingGroup()
            .shadow(color: .black.opacity(0.12), radius: 0.8, y: 1)
            .shadow(color: .black.opacity(0.09), radius: 5, x: 1, y: 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct BookmarkPaper: View {
    let text: CatalogText
    let width: CGFloat
    let spacious: Bool
    /// Height as a share of width. The desk keeps a full page; a recent row only needs what the text fills.
    var proportion: CGFloat = 1.23
    /// Stretch to the height offered, so a row of papers can share one height.
    var fills = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: spacious ? 14 : 9) {
            HStack(spacing: 10) {
                BrowserTextIcon(text: text).font(.title3)
                Rectangle().fill(.secondary.opacity(0.25)).frame(height: 1)
            }
            .accessibilityHidden(true)
            Text(text.title).interfaceFont(size: spacious ? 21 : 17, relativeTo: .body, semibold: true)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 4).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !text.topics.isEmpty {
                Text(text.topics.prefix(3).joined(separator: "   "))
                    .interfaceFont(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(spacious ? 21 : 15)
        .frame(maxWidth: .infinity, minHeight: width * proportion, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .background { WritingPaper() }
    }
}

/// A section heading on the bookmark shelf, with an optional trailing accessory.
struct ShelfHeading<Accessory: View>: View {
    let title: String
    let muted: Bool
    let accessory: Accessory

    init(_ title: String, muted: Bool = false, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title; self.muted = muted; self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).displayFont(.title3)
                .foregroundStyle(muted ? .secondary : .primary)
            accessory
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A recently opened text: the same paper it sits on in its folder's desk,
/// with the folder named beneath it as folders are named on the shelf.
struct RecentBookmarkCard: View {
    let text: CatalogText
    let folder: CatalogLibrary?
    let width: CGFloat

    // A slight, stable lean, as on the desk.
    private var lean: Double {
        [-1.4, 0.9, -0.6, 1.2][text.id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 4]
    }

    var body: some View {
        VStack(spacing: 10) {
            BookmarkPaper(text: text, width: width, spacious: false, proportion: 0.74, fills: true)
                .frame(width: width)
                .rotationEffect(.degrees(lean))
            if let folder {
                Text(folder.name).interfaceFont(.footnote).foregroundStyle(.secondary)
                    .lineLimit(1).frame(width: width)
            }
        }
    }
}

private struct PaperBounds: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, last in last })
    }
}

struct BookmarkDesk<Notice: View>: View {
    let workspace: BrowserWorkspaceModel
    let library: CatalogLibrary
    let motion: Namespace.ID
    let editText: (CatalogText) -> Void
    let close: () -> Void
    let refreshNotice: Notice
    @Environment(\.nativeSync) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var loaded = false
    @State private var unfolded = false
    @State private var scattered = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let spacious = size.width >= 700 && size.height >= 480
            let side = size.width > size.height && size.width >= 660
            let dockWidth = min(size.width * 0.29, 330)
            let titleBelow = UIDevice.current.userInterfaceIdiom == .pad
            let dockHeight = min(titleBelow ? 268 : 146, size.height * (titleBelow ? 0.28 : 0.21))
            let deskWidth = size.width - (side ? dockWidth : 0)
            let deskHeight = size.height - (side ? 0 : dockHeight)
            let origin = side ? CGPoint(x: deskWidth + dockWidth * 0.35, y: size.height / 2)
                              : CGPoint(x: size.width / 2, y: deskHeight)
            let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                ScrollView {
                    VStack(spacing: spacious ? 42 : 24) {
                        if !titleBelow {
                            BookmarkFolderTitle(name: library.name, role: .title)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                        }
                        papers(origin: origin, width: deskWidth, spacious: spacious)
                            .frame(minHeight: spacious ? max(0, deskHeight - 72) : 0)
                        refreshNotice
                    }
                    .padding(.horizontal, spacious ? 40 : 23)
                    .padding(.vertical, spacious ? 32 : 20)
                    .frame(maxWidth: spacious ? 980 : LeximoryLayout.libraryMeasure)
                    .frame(maxWidth: .infinity, minHeight: deskHeight, alignment: .top)
                    .backgroundPreferenceValue(PaperBounds.self) { bounds in
                        GeometryReader { surface in
                            Color.clear.contentShape(.rect)
                                .onTapGesture { point in
                                    // Include the projecting corners of rotated sheets in their hit areas.
                                    if let hit = bounds.first(where: { surface[$0.value].insetBy(dx: -6, dy: -6).contains(point) }),
                                       let text = workspace.texts[library.id]?.first(where: { $0.id == hit.key }) {
                                        Task { await workspace.open(text) }
                                    } else {
                                        close()
                                    }
                                }
                                .accessibilityHidden(true)
                        }
                    }
                }
                .frame(width: deskWidth, height: deskHeight)
                Button(action: close) {
                    VStack(spacing: 10) {
                        FolderArtwork(library: library, count: workspace.texts[library.id]?.count, open: unfolded)
                            .matchedGeometryEffect(id: library.id, in: motion, properties: reduceMotion ? [] : .frame)
                            .aspectRatio(1.55, contentMode: .fit)
                            .frame(maxWidth: side ? dockWidth * 0.86 : min(310, size.width * 0.66))
                        if titleBelow {
                            BookmarkFolderTitle(name: library.name, role: .title2)
                                .lineLimit(2).multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .layoutPriority(1)
                        }
                    }
                    .padding(.vertical, 6)
                    .frame(width: side ? dockWidth : size.width, height: side ? size.height : dockHeight)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭文件夹，\(library.name)")
                .accessibilityIdentifier("browser-open-folder")
            }
            .coordinateSpace(name: "bookmark-desk")
        }
        .accessibilityAction(.escape, close)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.46, bounce: 0.12)) { unfolded = true }
        }
        .onChange(of: workspace.texts[library.id]?.isEmpty, initial: true) { _, empty in
            if empty == false { scattered = true }
        }
        .task(id: library.id) {
            await workspace.loadFolder(library, online: sync?.online != false)
            loaded = true
        }
    }

    @ViewBuilder private func papers(origin: CGPoint, width: CGFloat, spacious: Bool) -> some View {
        let items = workspace.texts[library.id]
        let failed = workspace.folderFailures.contains(library.id)
        if let items, !items.isEmpty {
            let wide = typeSize.isAccessibilitySize
            let gap: CGFloat = spacious ? 40 : 24
            let available = max(0, min(width, spacious ? 980 : LeximoryLayout.libraryMeasure) - (spacious ? 80 : 46))
            let minimum: CGFloat = wide ? 280 : (spacious ? 186 : 122)
            let count = max(1, min(items.count, Int((available + gap) / (minimum + gap))))
            let measure = min(available, (gap + (spacious ? 224 : 178)) * CGFloat(count) - gap)
            let sheetWidth = (measure + gap) / CGFloat(count) - gap
            let remainder = items.count % count
            let inset = CGFloat(count - remainder) * (measure + gap) / CGFloat(count) / 2
            let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: count)
            LazyVGrid(columns: columns, spacing: spacious ? 42 : 22) {
                ForEach(items.enumerated(), id: \.element.id) { index, text in
                    Button { Task { await workspace.open(text) } } label: {
                        BookmarkPaper(text: text, width: sheetWidth, spacious: spacious)
                            .modifier(PaperFlight(index: index, origin: origin, scattered: scattered, still: reduceMotion || wide))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browser-resource-\(text.id)")
                    .contextMenu {
                        if library.owned && text.format != "bookmark" {
                            Button("编辑", systemImage: "pencil") { editText(text) }
                                .disabled(sync?.online == false)
                        }
                    }
                    .anchorPreference(key: PaperBounds.self, value: .bounds) { [text.id: $0] }
                    .offset(x: index >= items.count - remainder ? inset : 0)
                }
            }
            .frame(maxWidth: max(0, measure))
            .padding(.bottom, 16)
        } else if !failed {
            if items != nil {
                Text("还没有书签").foregroundStyle(.secondary).padding(.top, 55)
            } else if !loaded { ProgressView() }
        }
        if failed || (items == nil && loaded) {
            Button("未能更新此文件夹，重试") {
                Task { await workspace.loadFolder(library, online: sync?.online != false, refresh: true) }
            }
        }
    }
}

private struct PaperFlight: ViewModifier {
    let index: Int
    let origin: CGPoint
    let scattered: Bool
    let still: Bool

    func body(content: Content) -> some View {
        let tilt: Double = [-4, 3, 2, -3, -2, 4][index % 6]
        let lift: CGFloat = [0, 15, 5, -3, 9, 1][index % 6]
        if still {
            content
        } else {
            content.visualEffect { view, proxy in
                let frame = proxy.frame(in: .named("bookmark-desk"))
                return view
                    .scaleEffect(scattered ? 1 : 0.48)
                    .rotationEffect(.degrees(scattered ? tilt : -tilt * 3))
                    .offset(x: scattered ? 0 : origin.x - frame.midX, y: scattered ? 0 : origin.y - frame.midY - lift)
                    .opacity(scattered ? 1 : 0)
            }
            .padding(.top, lift + 3)
            .animation(.spring(duration: 0.46, bounce: 0.13).delay(0.06 + Double(min(index, 6)) * 0.022), value: scattered)
        }
    }
}
