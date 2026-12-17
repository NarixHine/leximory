import SwiftUI

enum BrowserWorkspaceMeasure {
    static let horizontalInset: CGFloat = 12
    static let maximumWidth: CGFloat = 720
}

enum BrowserHomePanelMetrics {
    static let inset: CGFloat = 16
    static let sectionSpacing: CGFloat = 12
    static let pinSpacing: CGFloat = 8
    static let labelSpacing: CGFloat = 6
    /// The background a system sheet shows in dark mode: the elevated system background.
    static let sheetBackground = UIColor.systemBackground.resolvedColor(with: UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: .dark), UITraitCollection(userInterfaceLevel: .elevated)]))
}

struct BrowserHomeBento<Activity: View, Actions: View, Pins: View, Recents: View>: View {
    let width: CGFloat
    /// The height the stacked layout should fit within, if it can by trimming the heat map.
    var fitHeight: CGFloat?
    /// The activity panel for a width and a number of heat map rows.
    @ViewBuilder let activity: (CGFloat, Int) -> Activity
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let pins: () -> Pins
    @ViewBuilder let recents: () -> Recents
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var stackedFullHeight: CGFloat?

    var body: some View {
        let gap = BrowserHomePanelMetrics.sectionSpacing
        let wide = width >= 650 && typeSize < .xxLarge
        let measure = min(width, BrowserWorkspaceMeasure.maximumWidth)
        let leading = ((measure - gap) * 0.58).rounded(.down)
        let trailing = measure - gap - leading

        Group {
            if wide {
                VStack(spacing: gap) {
                    Grid(horizontalSpacing: gap) {
                        GridRow {
                            activity(leading, BrowserHomeActivityGrid.fullRows).frame(width: leading)
                            recents().frame(width: trailing)
                        }
                    }
                    Grid(horizontalSpacing: gap) {
                        GridRow(alignment: .top) {
                            pins().frame(width: trailing)
                            actions().frame(width: leading)
                        }
                    }
                }
            } else {
                // When the stack runs a little past the space it should fit, the heat map gives up a row or two.
                let pitch = BrowserHomeActivityGrid.columnPitch(forWidth: measure - 2 * BrowserHomePanelMetrics.inset)
                let rows = BrowserHomeActivityGrid.fittingRows(fullHeight: stackedFullHeight, fitHeight: fitHeight, rowPitch: pitch)
                VStack(spacing: gap) {
                    actions().frame(width: measure)
                    pins().fixedSize(horizontal: false, vertical: true).frame(width: measure)
                    recents().frame(width: measure)
                    activity(measure, rows).frame(width: measure)
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height + CGFloat(BrowserHomeActivityGrid.fullRows - rows) * pitch
                } action: { stackedFullHeight = $0 }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

struct BrowserHomePanel<Content: View>: View {
    let title: String
    let symbol: String
    let identifier: String
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .subheadline) private var headingSymbolWidth: CGFloat = 16
    // The visible ink of the fixed headings centers 5.3 pt above the baseline at 18 pt.
    @ScaledMetric(relativeTo: .subheadline) private var headingInkCenterAboveBaseline: CGFloat = 6.0

    var body: some View {
        let dark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: 20)
        let tint = Color(white: 0.985)
        let solid = reduceTransparency || contrast == .increased
        let inkCenter = headingInkCenterAboveBaseline

        VStack(alignment: .leading, spacing: BrowserHomePanelMetrics.sectionSpacing) {
            HStack(spacing: BrowserHomePanelMetrics.labelSpacing) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .frame(width: headingSymbolWidth, alignment: .leading)
                    .accessibilityHidden(true)
                Text(title)
                    .displayFont(.headline)
                    .alignmentGuide(VerticalAlignment.center) { dimensions in
                        dimensions[.firstTextBaseline] - inkCenter
                    }
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(BrowserHomePanelMetrics.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .background {
            // In dark mode the cards take the surface of a system sheet, opaque over the wallpaper.
            if dark {
                shape.fill(Color(uiColor: BrowserHomePanelMetrics.sheetBackground))
            } else if solid {
                shape.fill(tint)
            } else {
                ZStack {
                    GlassEffectContainer(spacing: 0) {
                        Color.clear.glassEffect(.regular, in: shape)
                    }
                    // A dense frosted card: the wallpaper only tints it, so the content reads as paper.
                    HomeWallpaperGlassBackdrop(cornerRadius: 20, blurRadius: 28)
                    shape.fill(tint.opacity(0.84))
                    shape.strokeBorder(Color.white.opacity(0.55), lineWidth: 0.75)
                }
                .clipShape(shape)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
extension EnvironmentValues {
    @Entry var browserHomeActivityFixture: SavedWordsSnapshot? = nil
}
#endif

struct BrowserHomeActivityCell: View {
    let account: (origin: URL, id: String)?
    let width: CGFloat
    var rows = BrowserHomeActivityGrid.fullRows
    @AppStorage(SavedWordsWidgetStore.key, store: UserDefaults(suiteName: SavedWordsWidgetStore.appGroup))
    private var storedActivity: Data?
#if DEBUG && targetEnvironment(simulator)
    @Environment(\.browserHomeActivityFixture) private var fixture
#endif

    var body: some View {
        let cached = account.flatMap {
            SavedWordsWidgetStore.snapshot(for: $0.origin, accountID: $0.id, in: storedActivity)
        }
#if DEBUG && targetEnvironment(simulator)
        let snapshot = fixture ?? cached
#else
        let snapshot = cached
#endif
        let calendar = SavedWordsSnapshot.calendar
        TimelineView(.periodic(from: calendar.startOfDay(for: .now), by: 24 * 60 * 60)) { _ in
            BrowserHomeActivityPanel(snapshot: snapshot, today: .now, width: width, rows: rows)
        }
    }
}

private struct BrowserHomeActivityPanel: View {
    let snapshot: SavedWordsSnapshot?
    let today: Date
    let width: CGFloat
    let rows: Int
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .caption2) private var monthLabelSize: CGFloat = 10
    private let monthLabelGap: CGFloat = 5

    var body: some View {
        let calendar = SavedWordsSnapshot.calendar
        let end = calendar.startOfDay(for: today)
        let weekday = (calendar.component(.weekday, from: end) + 5) % 7
        let counts = Dictionary(snapshot?.days.map { ($0.date, $0.count) } ?? [], uniquingKeysWith: +)
        let contentWidth = max(0, width - 2 * BrowserHomePanelMetrics.inset)
        let idealHeight = BrowserHomeActivityGrid(width: contentWidth, height: .infinity, weekday: weekday, rows: rows).height
        let monthFooterHeight = monthLabelGap + (monthLabelSize * 1.3).rounded(.up)

        BrowserHomePanel(title: String(localized: "词汇足迹"), symbol: "calendar", identifier: "browser-home-activity") {
            GeometryReader { geometry in
                let grid = BrowserHomeActivityGrid(width: geometry.size.width,
                    height: geometry.size.height - monthFooterHeight, weekday: weekday, rows: rows)
                let dates = grid.dates(through: end, calendar: calendar)
                let values = dates.prefix(grid.dayCount).map { counts[$0] }
                heatmap(grid: grid, dates: dates, values: values)
                    .frame(height: grid.height + monthFooterHeight)
            }
            .frame(minHeight: min(56, idealHeight) + monthFooterHeight,
                   idealHeight: idealHeight + monthFooterHeight, maxHeight: idealHeight + monthFooterHeight)
        }
    }

    private func heatmap(grid: BrowserHomeActivityGrid, dates: [Date], values: [Int?]) -> some View {
        let calendar = SavedWordsSnapshot.calendar
        let dark = colorScheme == .dark
        // Fresh spring growth: from new shoots to young leaves, near the annotation underline's green.
        let lowActivity = dark ? Color(red: 0.27, green: 0.36, blue: 0.15)
            : Color(red: 0.89, green: 0.94, blue: 0.71)
        let highActivity = dark ? Color(red: 0.76, green: 0.88, blue: 0.40)
            : Color(red: 0.58, green: 0.74, blue: 0.19)
        let noActivity = Color.primary.opacity(0.075)
        let cellShape = RoundedRectangle(cornerRadius: 4.5)
        let todayIndex = grid.dayCount - 1
        let todayStart = calendar.startOfDay(for: today)
        let formatter = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .autoupdatingCurrent,
            calendar: calendar, timeZone: calendar.timeZone)
        let monthFormat = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar,
                                           timeZone: calendar.timeZone).month(.abbreviated)
        let monthStarts = grid.monthStarts(in: dates, calendar: calendar)

        return Canvas { context, size in
            for index in values.indices {
                let fill = values[index].map { count in
                    guard count > 0 else { return noActivity }
                    let additionalSaves = Double(count - 1)
                    return lowActivity.mix(with: highActivity, by: additionalSaves / (additionalSaves + 4))
                } ?? .primary.opacity(0.035)
                let rect = grid.rect(for: index)
                context.fill(cellShape.path(in: rect), with: .color(fill))
                if index == todayIndex, rect.width >= 1 {
                    let outline = cellShape.inset(by: 0.5).path(in: rect)
                    context.stroke(outline, with: .color(.primary.opacity(0.38)), lineWidth: 1)
                }
            }
            for index in values.count..<grid.slotCount {
                let rect = grid.rect(for: index)
                let halfSide = rect.width / 2
                let stripes = Path { path in
                    for stripe in -1...1 {
                        let centerX = rect.midX + CGFloat(stripe) * halfSide
                        path.move(to: CGPoint(x: centerX - rect.width, y: rect.midY + rect.height))
                        path.addLine(to: CGPoint(x: centerX + rect.width, y: rect.midY - rect.height))
                    }
                }
                var cell = context
                cell.clip(to: cellShape.path(in: rect))
                cell.stroke(stripes, with: .color(noActivity), lineWidth: rect.width * 0.18)
            }

            let firstCell = grid.rect(for: 0)
            let lastCell = grid.rect(for: grid.slotCount - 1)
            let font = Font(LeximoryTypography.interfaceUI(min(monthLabelSize, grid.columnPitch * 1.4)))
            for (index, date) in monthStarts {
                let label = context.resolve(Text(verbatim: date.formatted(monthFormat))
                    .font(font).foregroundStyle(.secondary))
                let labelWidth = label.measure(in: size).width
                let trailingLimit = max(firstCell.minX, lastCell.maxX - labelWidth)
                let x = min(grid.rect(for: index).minX, trailingLimit)
                context.draw(label, at: CGPoint(x: x, y: grid.height + monthLabelGap), anchor: .topLeading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("每日入库词汇")
        .accessibilityChildren {
            ForEach(Array(zip(dates, values)), id: \.0) { date, value in
                let label = date.formatted(formatter)
                Text(date == todayStart ? String(localized: "今天，\(label)") : label)
                    .accessibilityValue(value.map { String(localized: "\($0) 个词汇") } ?? String(localized: "暂无记录"))
            }
        }
    }
}

/// Days run down columns. The full grid keeps a row for each weekday, starting on Monday and keeping
/// empty slots for the rest of this week; a trimmed grid runs its days continuously and ends on today.
struct BrowserHomeActivityGrid {
    static let fullRows = 7
    static let maximumTrimmedRows = 2
    private static let historyLimit = 100
    private static let gap: CGFloat = 3
    private static let preferredColumnPitch: CGFloat = 15
    private let horizontalInset: CGFloat
    private let side: CGFloat
    private let rows: Int
    let slotCount: Int
    let dayCount: Int

    var columnPitch: CGFloat { side + Self.gap }
    var height: CGFloat { CGFloat(rows) * columnPitch - Self.gap }

    init(width: CGFloat, height: CGFloat, weekday: Int, rows: Int = fullRows) {
        let rows = min(Self.fullRows, max(Self.fullRows - Self.maximumTrimmedRows, rows))
        let gap = Self.gap
        let columns = Self.columns(forWidth: width)
        let horizontalGaps = CGFloat(columns - 1) * gap
        let widthPerDay = (width - horizontalGaps) / CGFloat(columns)
        let heightPerDay = (height - CGFloat(rows - 1) * gap) / CGFloat(rows)
        self.rows = rows
        side = max(0, min(widthPerDay, heightPerDay))
        horizontalInset = (width - CGFloat(columns) * side - horizontalGaps) / 2

        slotCount = columns * rows
        dayCount = rows == Self.fullRows ? slotCount - (Self.fullRows - 1 - weekday) : slotCount
    }

    /// The spacing between rows when the grid takes its natural height at this width.
    static func columnPitch(forWidth width: CGFloat) -> CGFloat {
        BrowserHomeActivityGrid(width: width, height: .infinity, weekday: 0).columnPitch
    }

    /// The rows to show so content of `fullHeight` with a full grid fits `fitHeight`. The grid gives up at most
    /// two rows; content that would still overflow keeps the full grid.
    static func fittingRows(fullHeight: CGFloat?, fitHeight: CGFloat?, rowPitch: CGFloat) -> Int {
        guard let fullHeight, let fitHeight, rowPitch > 0 else { return fullRows }
        let excess = fullHeight - fitHeight
        guard excess > 0.5 else { return fullRows }
        let trimmed = Int((excess / rowPitch).rounded(.up))
        return trimmed <= maximumTrimmedRows ? fullRows - trimmed : fullRows
    }

    private static func columns(forWidth width: CGFloat) -> Int {
        let fittingColumns = max(1, Int((width + gap) / preferredColumnPitch))
        return min(historyLimit / fullRows, fittingColumns)
    }

    func rect(for index: Int) -> CGRect {
        let x = horizontalInset + CGFloat(index / rows) * columnPitch
        let y = CGFloat(index % rows) * columnPitch
        return CGRect(x: x, y: y, width: side, height: side)
    }

    func dates(through today: Date, calendar: Calendar) -> [Date] {
        (1 - dayCount...slotCount - dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    func monthStarts(in dates: [Date], calendar: Calendar) -> [(offset: Int, element: Date)] {
        dates.enumerated().filter { calendar.component(.day, from: $0.element) == 1 }
    }
}
