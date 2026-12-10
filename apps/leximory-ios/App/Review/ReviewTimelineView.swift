import SwiftUI
import Charts
import LeximoryCore

struct ReviewTimelineView: View {
    let client: MobileClient
    let progressOverrides: [String: ReviewDay.Progress]
    let open: (ReviewSelection) -> Void
    @State private var days: [ReviewDay] = []
    @State private var cursor: String?
    @State private var loading = false
    @State private var paginationVisible = false
    @State private var loadFailed = false
    @State private var hasLoaded = false
    @State private var retryReset = true
    @Environment(\.browserResourceActive) private var resourceActive
    @Environment(\.scenePhase) private var scenePhase
    @State private var contentMutation = 0
    @State private var selectedWord: ReviewDay.Word?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.browserChromeHeight) private var chromeHeight
    @ScaledMetric(relativeTo: .body) private var compactDateWidth: CGFloat = 40

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: ReviewStyle.timelineGap) {
                    Text("回忆旧知，创造新知")
                        .displayFont(.largeTitle)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, days.count > 1 ? ReviewStyle.timelineGap * 2 : 0)
                    if days.count > 1 {
                        Chart(Array(days.reversed().enumerated()), id: \.element.id) { index, day in
                            AreaMark(x: .value("日期", index), y: .value("词汇", day.count))
                                .foregroundStyle(.linearGradient(colors: [LeximoryPalette.ink.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.catmullRom(alpha: 0))
                            LineMark(x: .value("日期", index), y: .value("词汇", day.count))
                                .foregroundStyle(LeximoryPalette.ink)
                                .lineStyle(StrokeStyle(lineWidth: 1))
                                .interpolationMethod(.catmullRom(alpha: 0))
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .chartXScale(domain: 0...(days.count - 1), range: .plotDimension(padding: 0))
                        .chartYScale(domain: 0...max(1, days.map(\.count).max() ?? 1))
                        .frame(height: 112)
                        .padding(.top, ReviewStyle.timelineGap)
                        .mask {
                            GeometryReader { geometry in
                                let inset = min(0.5, 16 / max(1, geometry.size.width))
                                LinearGradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black, location: inset),
                                    .init(color: .black, location: 1 - inset),
                                    .init(color: .clear, location: 1)
                                ], startPoint: .leading, endPoint: .trailing)
                            }
                        }
                        .accessibilityLabel("每日已存词汇数量")
                    }
                    if hasLoaded && !loading && days.isEmpty {
                        LeximoryUnavailableView("还没有可复习的词汇", systemImage: ReviewStyle.symbol, message: "阅读时保存词汇，明天在这里回忆旧知。")
                    }
                    LazyVStack(alignment: .leading, spacing: ReviewStyle.dayGap) {
                        ForEach(days) { day in
                            dayRow(day)
                        }
                        if cursor != nil && !loadFailed {
                            ProgressView().frame(maxWidth: .infinity)
                                .onAppear { paginationVisible = true; if !loading { Task { await load(reset: false) } } }
                                .onDisappear { paginationVisible = false }
                        }
                    }
                }
                .padding(LeximoryLayout.pageInset)
                .frame(maxWidth: LeximoryLayout.libraryMeasure)
                .frame(maxWidth: .infinity)
            }
                .safeAreaPadding(.bottom, chromeHeight)
                .overlay { if !hasLoaded { ReadingLoadingIndicator("正在加载每日复习").padding(.bottom, chromeHeight) } }
                .background(Color(uiColor: .systemGroupedBackground))
                .scrollBounceBehavior(.basedOnSize)
                .refreshable { await load(reset: true) }
                .onChange(of: progressOverrides) { Task { await cache() } }
                .onChange(of: loading) { _, value in
                    if !value && paginationVisible && cursor != nil && !loadFailed { Task { await load(reset: false) } }
                }
                .task(id: scenePhase == .active && resourceActive) {
                    guard scenePhase == .active && resourceActive else { return }
                    if !hasLoaded, let cached = await client.localStore?.value(ReviewTimeline.self, for: "review-timeline") {
                        days = cached.days; cursor = cached.nextCursor; hasLoaded = true
                    }
                    await load(reset: true)
                }
                .task(id: loadFailed && scenePhase == .active && resourceActive) {
                    guard loadFailed && scenePhase == .active && resourceActive else { return }
                    var delay = 5
                    while !Task.isCancelled && loadFailed {
                        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                        guard !Task.isCancelled else { return }
                        if !loading { await load(reset: retryReset) }
                        delay = min(delay * 2, 30)
                    }
                }

        }.tint(.primary)
    }

    private var dateWidth: CGFloat { sizeClass == .regular ? max(64, compactDateWidth) : compactDateWidth }

    private func dayRow(_ day: ReviewDay) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .trailing, spacing: 5) {
                Text(day.dayOfWeek).interfaceFont(.caption)
                    .foregroundStyle(.secondary)
                Text(String(day.date.dropFirst(5)).replacingOccurrences(of: "-", with: "/")).interfaceFont(size: day.isToday ? 20 : 15, relativeTo: .subheadline)
                    .foregroundStyle(day.isToday ? .primary : .secondary).monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }.frame(width: dateWidth, alignment: .trailing).padding(.top, 4)
            VStack(alignment: .leading, spacing: 0) {
                ReviewFlowLayout(rowSpacing: 0) {
                    ForEach(day.words) { word in
                        wordPill(word, today: day.isToday)
                    }
                }
                if !day.isToday {
                    VStack(spacing: 0) {
                        ForEach(day.progressByLang.keys.sorted(), id: \.self) { lang in
                            let selection = ReviewSelection(date: day.date, language: lang)
                            let progress = progressOverrides[selection.id] ?? day.progressByLang[lang]
                            let row = ReviewProgressRow(value: progress?.percentage ?? 0,
                                language: LearningLanguageLabels.chineseName(for: lang),
                                conversationCompleted: progress?.conversationCompleted ?? false)
                            Button { open(selection) } label: {
                                row
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(row.spokenLabel)
                            .accessibilityHint("打开当天的复习练习")
                        }
                    }
                    // Pills already contribute half a timeline gap below; top up to the gap between progress rows.
                    .padding(.top, day.words.isEmpty ? 0 : ReviewStyle.progressRowInset - ReviewStyle.timelineGap / 2)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, day.isToday ? 12 : 0)
        .padding(.horizontal, 16)
        .background {
            if day.isToday {
                RoundedRectangle(cornerRadius: 24).fill(Color(uiColor: .secondarySystemGroupedBackground))
            }
        }
        .padding(.bottom, day.isToday ? ReviewStyle.progressRowInset : 0)
    }

    private func wordPill(_ word: ReviewDay.Word, today: Bool) -> some View {
        Button { selectedWord = word } label: {
            Text(word.word).font(LeximoryTypography.annotation(today ? 18 : 14, language: learningLanguageName(word.lang)))
                .foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(minHeight: 36)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
                .overlay {
                    if today {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
                    }
                }
                .padding(.vertical, ReviewStyle.timelineGap / 2)
                .frame(minWidth: 44).contentShape(.rect)
        }.buttonStyle(.plain).disabled(word.fields == nil).accessibilityIdentifier("review-word-" + word.id)
            .popover(isPresented: Binding(get: { selectedWord?.id == word.id }, set: { if !$0 { selectedWord = nil } })) {
                if let fields = word.fields {
                    CorpusWordTray(word: SavedWord(id: word.id, libraryId: word.lib, fields: fields),
                        library: FixtureLibrary(id: LibraryID(rawValue: word.lib), name: "", language: learningLanguageName(word.lang), articles: [], owned: true),
                        client: client, isPopover: sizeClass == .regular, deleted: { id in
                            contentMutation += 1
                            selectedWord = nil; days = days.removingWord(id)
                            Task { await cache() }
                        }) { saved in
                            for dayIndex in days.indices {
                                if let wordIndex = days[dayIndex].words.firstIndex(where: { $0.id == saved.id }) {
                                    days[dayIndex].words[wordIndex].word = saved.fields.original
                                    days[dayIndex].words[wordIndex].fields = saved.fields
                                    Task { await cache() }
                                }
                            }
                        }
                        .id(word.id)
                        .presentationCompactAdaptation(.sheet)
                }
            }
    }
    @MainActor private func cache() async {
        let updated = days.map { day in
            var value = day
            for lang in day.progressByLang.keys {
                if let progress = progressOverrides[ReviewSelection(date: day.date, language: lang).id] { value.progressByLang[lang] = progress }
            }
            return value
        }
        await client.localStore?.save(ReviewTimeline(days: updated, nextCursor: cursor), for: "review-timeline")
    }
    @MainActor private func load(reset: Bool) async {
        guard !loading else { return }
        loading = true
        retryReset = reset
        defer { loading = false }
        let mutation = contentMutation
        do {
            let result = try await client.reviewTimeline(cursor: reset ? nil : cursor)
            try Task.checkCancellation()
            guard mutation == contentMutation else { return }
            if reset { days = result.days } else {
                for day in result.days {
                    if let index = days.firstIndex(where: { $0.date == day.date }) {
                        let existingIDs = Set(days[index].words.map(\.id))
                        days[index].words += day.words.filter { !existingIDs.contains($0.id) }
                        days[index].progressByLang.merge(day.progressByLang) { _, new in new }
                    } else { days.append(day) }
                }
            }
            cursor = result.nextCursor; hasLoaded = true; loadFailed = false
            await cache()
        } catch { if !Task.isCancelled { loadFailed = true } }
    }
}
