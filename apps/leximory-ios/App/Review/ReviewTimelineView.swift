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
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingTrend = false
    @State private var selectedWord: ReviewDay.Word?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.browserChromeHeight) private var chromeHeight

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if hasLoaded {
                        HStack {
                            Text("每日复习")
                                .displayFont(.largeTitle)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            if days.count > 1 {
                                Button("每日保存词汇量", systemImage: "chart.xyaxis.line") {
                                    showingTrend.toggle()
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.glass)
                                .buttonBorderShape(.circle)
                                .controlSize(.large)
                                .popover(isPresented: $showingTrend) {
                                    VStack(alignment: .leading, spacing: 16) {
                                        Text("每日保存词汇量").interfaceFont(.body, semibold: true)
                                        SavedWordsTrend(days: days)
                                    }
                                    .padding(20)
                                    .frame(idealWidth: 340)
                                    .presentationCompactAdaptation(.popover)
                                }
                            }
                        }
                        if let next = nextSession {
                            ReviewInvitation(session: next) { open(next.selection) }
                        }
                        if days.isEmpty {
                            LeximoryUnavailableView("还没有可复习的词汇", systemImage: ReviewStyle.symbol, message: "阅读时保存词汇，明天在这里回忆旧知。")
                        }
                    }
                    LazyVStack(alignment: .leading, spacing: 0) {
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
                .background {
                    ReviewStyle.page.ignoresSafeArea()
                }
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

    private func percentage(for selection: ReviewSelection, in day: ReviewDay) -> Int {
        (progressOverrides[selection.id] ?? day.progressByLang[selection.language])?.percentage ?? 0
    }

    // Resume the most recent unfinished exercise before suggesting a fresh one.
    private var nextSession: ReviewSuggestion? {
        var firstNew: ReviewSuggestion?
        for day in days where !day.isToday {
            for language in day.progressByLang.keys.sorted() {
                let selection = ReviewSelection(date: day.date, language: language)
                let value = percentage(for: selection, in: day)
                guard value < 100 else { continue }
                let session = ReviewSuggestion(selection: selection, day: day, progress: value)
                if value > 0 { return session }
                if firstNew == nil { firstNew = session }
            }
        }
        return firstNew
    }

    private func dayRow(_ day: ReviewDay) -> some View {
        let selections = day.progressByLang.keys.sorted().map { ReviewSelection(date: day.date, language: $0) }
        let stage = ReviewBloom(today: day.isToday, progress: selections.map { percentage(for: $0, in: day) })
        return HStack(alignment: .top, spacing: 12) {
            stage.illustration
            VStack(alignment: .leading, spacing: 0) {
                let heading = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                heading {
                    Text(day.isToday ? "今天" : day.displayDate)
                        .displayFont(.title3)
                        .accessibilityAddTraits(.isHeader)
                    Text(day.isToday ? day.displayDate : day.dayOfWeek)
                        .interfaceFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 9)
                .padding(.bottom, 3)
                ReviewFlowLayout(spacing: 14, rowSpacing: 0) {
                    ForEach(day.words) { word in wordButton(word, stage: stage) }
                }
                if day.isToday {
                    Text("明天可复习").interfaceFont(.footnote).foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(selections) { selection in
                        let row = ReviewProgressRow(value: percentage(for: selection, in: day),
                            language: LearningLanguageLabels.chineseName(for: selection.language))
                        Button { open(selection) } label: { row }
                            .buttonStyle(.plain)
                            .accessibilityLabel(row.spokenLabel)
                            .accessibilityHint("打开当天的复习练习")
                    }
                }
            }
        }
        .padding(.bottom, 15)
        .background(alignment: .topLeading) {
            if day.id != days.last?.id {
                LineOfDots()
                    .stroke(ReviewStyle.stem, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 6]))
                    .frame(width: 44)
                    .padding(.top, 49)
                    .accessibilityHidden(true)
            }
        }
    }

    private func wordButton(_ word: ReviewDay.Word, stage: ReviewBloom) -> some View {
        Button { selectedWord = word } label: {
            Text(word.word).font(LeximoryTypography.annotation(17, language: learningLanguageName(word.lang)))
                .foregroundStyle(ReviewStyle.ink).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
                .background(alignment: .bottom) {
                    Capsule().fill(stage.highlight).frame(height: 8).offset(y: -1)
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(.rect)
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

private struct LineOfDots: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

private enum ReviewBloom {
    case today, seedling, bud, flower

    init(today: Bool, progress: [Int]) {
        if today { self = .today }
        else if !progress.isEmpty && progress.allSatisfy({ $0 == 100 }) { self = .flower }
        else if progress.contains(where: { $0 > 0 }) { self = .bud }
        else { self = .seedling }
    }

    var highlight: Color {
        switch self {
        case .today: ReviewStyle.honey
        case .seedling: ReviewStyle.leaf
        case .bud: ReviewStyle.sky
        case .flower: ReviewStyle.rose
        }
    }

    // The four watercolors share a two-by-two sprite sheet.
    var illustration: some View {
        Image("ReviewFlowers").resizable()
            .frame(width: 88, height: 88)
            .offset(x: self == .seedling || self == .flower ? -44 : 0,
                    y: self == .bud || self == .flower ? -44 : 0)
            .frame(width: 44, height: 44, alignment: .topLeading)
            .mask {
                RadialGradient(colors: [.black, .clear], center: .center, startRadius: 18, endRadius: 22)
            }
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }
}

private struct ReviewSuggestion {
    let selection: ReviewSelection
    let day: ReviewDay
    let progress: Int
}

private struct ReviewInvitation: View {
    let session: ReviewSuggestion
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let language = LearningLanguageLabels.chineseName(for: session.selection.language)
        let count = session.day.words.filter { $0.lang == session.selection.language }.count
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(language)词汇").displayFont(.title)
                HStack(spacing: 10) {
                    Text(session.day.displayDate)
                    Text("\(count) 个词")
                }
                .interfaceFont(.footnote)
                .foregroundStyle(.primary.opacity(0.72))
                Button(action: open) {
                    HStack(spacing: 8) {
                        Text(session.progress > 0 ? "继续复习" : "开始复习")
                            .interfaceFont(.subheadline, semibold: true)
                        Image(systemName: "arrow.right").font(.footnote.weight(.semibold))
                    }
                }
                .buttonStyle(.leximoryProminentText(tint: ReviewStyle.button))
                .accessibilityHint("\(session.day.displayDate)，\(language)")
                .padding(.top, 10)
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                Image("ReviewReadingCat").resizable().scaledToFit()
                    .frame(maxWidth: 218, maxHeight: 184)
                    .brightness(scheme == .dark ? -0.04 : 0)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 4)
        .frame(minHeight: 172)
        .padding(.vertical, typeSize.isAccessibilitySize ? 16 : 0)
        .background { ActionCardBackground(palette: .mint).clipShape(.rect(cornerRadius: 28)) }
    }
}

private struct SavedWordsTrend: View {
    let days: [ReviewDay]

    var body: some View {
        VStack(spacing: 6) {
            Chart(Array(days.reversed().enumerated()), id: \.element.id) { index, day in
                let x = PlottableValue.value("日期", index)
                let y = PlottableValue.value("词汇", day.count)
                AreaMark(x: x, y: y)
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [ReviewStyle.mint.opacity(0.36), ReviewStyle.mint.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
                LineMark(x: x, y: y)
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(ReviewStyle.mint)
                    .accessibilityLabel(day.displayDate)
                    .accessibilityValue("\(day.count) 个词")
                if index == days.count - 1 {
                    PointMark(x: x, y: y)
                        .symbolSize(64)
                        .foregroundStyle(ReviewStyle.mint)
                        .accessibilityHidden(true)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXScale(domain: 0...(days.count - 1), range: .plotDimension(padding: 5))
            .chartYScale(domain: 0...max(1, days.map(\.count).max() ?? 1), range: .plotDimension(padding: 5))
            .frame(height: 84)
            .accessibilityLabel("每日已存词汇数量")
            HStack {
                Text(days.last?.displayDate ?? "")
                Spacer()
                Text(days.first?.displayDate ?? "")
            }
            .interfaceFont(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }
}
