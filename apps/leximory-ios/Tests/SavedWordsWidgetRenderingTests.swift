import SwiftUI
import Testing
import WidgetKit
@testable import Leximory

@MainActor struct SavedWordsWidgetRenderingTests {
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge])
    func exportDesignPreviews(typeSize: DynamicTypeSize) throws {
        for dark in [false, true] {
            let preview = VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top, spacing: 24) {
                    widget(.systemSmall, width: 170, height: 170)
                    widget(.systemMedium, width: 364, height: 170)
                }
            }
            .padding(32)
            .background(Color(uiColor: .systemGroupedBackground))
            .environment(\.locale, Locale(identifier: "zh-Hans"))
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.dynamicTypeSize, typeSize)
            let renderer = ImageRenderer(content: preview)
            renderer.scale = 2
            let data = try #require(renderer.uiImage?.pngData())
            Attachment.record(data, named: "widget-\(dark ? "dark" : "light")-\(typeSize).png")
        }
    }

    @Test func narrowAccessibilityLayoutsRender() throws {
        for typeSize in [DynamicTypeSize.large, .accessibility3] {
            let preview = VStack(spacing: 24) {
                widget(.systemSmall, width: 148, height: 148)
                widget(.systemMedium, width: 320, height: 155)
            }
            .padding(24).background(Color(uiColor: .systemGroupedBackground))
            .environment(\.dynamicTypeSize, typeSize)
            let renderer = ImageRenderer(content: preview)
            renderer.scale = 2
            Attachment.record(try #require(renderer.uiImage?.pngData()), named: "widget-narrow-\(typeSize).png")
        }
    }

    @Test(arguments: ["en", "ja", "zh-Hans"])
    func longCountsFit(language: String) throws {
        let snapshot = SavedWordsSnapshot(activity: [("2026-10-30", 12345)], endingOn: "2026-10-30")
        let preview = VStack(spacing: 20) {
            widget(.systemSmall, width: 148, height: 148, snapshot: snapshot)
            widget(.systemMedium, width: 320, height: 155, snapshot: snapshot)
        }
        .padding(24)
        .background(Color(uiColor: .systemGroupedBackground))
        .environment(\.locale, Locale(identifier: language))
        .environment(\.dynamicTypeSize, .accessibility3)
        let renderer = ImageRenderer(content: preview)
        renderer.scale = 2
        Attachment.record(try #require(renderer.uiImage?.pngData()), named: "widget-long-\(language).png")
    }

    @Test func emptyStatesRenderWithoutInventingActivity() throws {
        let preview = HStack(spacing: 24) {
            widget(.systemSmall, width: 170, height: 170, snapshot: nil)
            widget(.systemSmall, width: 170, height: 170, snapshot: SavedWordsSnapshot(activity: [], endingOn: "2026-10-30"))
        }
        .padding(32)
        .background(LeximoryPalette.paper)
        let renderer = ImageRenderer(content: preview)
        renderer.scale = 2
        Attachment.record(try #require(renderer.uiImage?.pngData()), named: "widget-empty.png")
    }

    private func widget(_ family: WidgetFamily, width: CGFloat, height: CGFloat, snapshot: SavedWordsSnapshot? = .sample()) -> some View {
        SavedWordsWidgetView(snapshot: snapshot, family: family, date: snapshot?.days.last?.date ?? .now)
            .frame(width: width, height: height)
            .background(LeximoryPalette.paper)
            .clipShape(.rect(cornerRadius: 24))
    }
}
