import SwiftUI
import WidgetKit

struct SavedWordsWidgetView: View {
    let snapshot: SavedWordsSnapshot?
    let family: WidgetFamily
    var date: Date = .now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let compact = family == .systemSmall
            let inset = height * 0.115
            let mapWidth = compact ? proxy.size.width - inset * 2 : proxy.size.width * 0.52
            let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                 : AnyLayout(HStackLayout(spacing: inset))
            layout {
                if let snapshot {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("今日新词").displayFont(.headline, chill: true)
                            .layoutPriority(1)
                        number(snapshot.count(on: date), size: height * (compact ? 0.47 : 0.6))
                            .frame(height: height * (compact ? 0.42 : 0.56))
                            .widgetAccentable()
                    }
                    .frame(maxWidth: .infinity, maxHeight: compact ? .infinity : nil, alignment: .topLeading)
                    VStack(spacing: height * 0.075) {
                        DailyActivity(days: snapshot.days)
                            .frame(height: (mapWidth + 3) * 0.3 - 3)
                        if !compact {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("近 30 天").interfaceFont(.footnote).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                number(snapshot.total, size: height * 0.17)
                            }
                        }
                    }
                    .frame(width: mapWidth)
                } else {
                    Text("打开猫忆浏览器查看词汇足迹")
                        .displayFont(.headline, chill: true)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.42)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(inset)
            .frame(maxHeight: .infinity)
        }
        .containerBackground(for: .widget) { LeximoryPalette.paper }
        .widgetURL(SavedWordsWidgetLink.home)
        .accessibilityElement(children: .combine)
    }

    private func number(_ count: Int, size: CGFloat) -> some View {
        Text(count, format: .number)
            .displayFont(size: size, relativeTo: .hero)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .contentTransition(.numericText(value: Double(count)))
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: count)
    }
}

private struct DailyActivity: View {
    let days: [SavedWordsSnapshot.Day]

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let palette = WordActivityPalette(dark: scheme == .dark)
        GeometryReader { proxy in
            let pitch = min((proxy.size.width + 3) / 10, (proxy.size.height + 3) / 3)
            let side = max(0, pitch - 3)
            let shape = RoundedRectangle(cornerRadius: min(4.5, side * 0.3))
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.suffix(30).enumerated()), id: \.element.id) { index, day in
                    let intensity = day.count == 0 ? 0.08 : 0.32 + 0.68 * Double(day.count) / (Double(day.count) + 4)
                    let fill = mode == .fullColor ? palette.fill(for: day.count) : Color.primary.opacity(intensity)
                    shape.fill(fill)
                        .overlay {
                            if day.id == days.last?.id {
                                shape.strokeBorder(.primary.opacity(0.62), lineWidth: 1.25)
                            }
                        }
                        .frame(width: side, height: side)
                        .offset(x: CGFloat(index / 3) * pitch, y: CGFloat(index % 3) * pitch)
                }
            }
            .frame(width: pitch * 10 - 3, height: pitch * 3 - 3, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .accessibilityHidden(true)
    }
}
