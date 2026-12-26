import Foundation

public struct ReviewHTTPError: Error, Sendable { public let status: Int }

public enum ReviewStatus: String, Codable, Sendable { case idle, pending, complete, failed }
public struct ReviewCorrection: Codable, Hashable, Sendable {
    public let original: String
    public let improved: String
}
public struct ReviewPraise: Codable, Hashable, Sendable {
    public let original: String
    public let note: String
}
public struct ReviewFeedback: Codable, Sendable {
    public let rationale: String?
    public let badPairs: [ReviewCorrection]
    public let goodPairs: [ReviewPraise]?
}
public struct ReviewTranslation: Codable, Sendable {
    public let prompt: String
    public let answer: String
    public let keyword: String
    public let submission: String?
    public let status: ReviewStatus?
    public let feedback: ReviewFeedback?
    /// `rewrite` when an English reader rewrites a plain English sentence with the keyword; nil for translations.
    public var kind: String? = nil
    public var isRewrite: Bool { kind == "rewrite" }
}
public struct ReviewConversation: Codable, Sendable {
    public let prompt: String
    public let keywords: [String]
    public let submission: String?
    public let status: ReviewStatus?
    public let feedback: ReviewFeedback?
    public let reply: String?
}
public struct ReviewSnapshot: Codable, Sendable {
    public let exists: Bool
    public let inProgress: Bool
    public let translations: [ReviewTranslation]?
    public let conversation: ReviewConversation?
    /// Generation publishes partial snapshots. An omitted item is not a deletion.
    public func preservingStreamedContent(from previous: ReviewSnapshot?) -> ReviewSnapshot {
        guard let previous else { return self }
        var items = translations ?? []
        for (index, old) in (previous.translations ?? []).enumerated() {
            if !items.indices.contains(index) { items.append(old); continue }
            let new = items[index]
            guard new.keyword == old.keyword || new.keyword.isEmpty else { continue }
            items[index] = ReviewTranslation(
                prompt: new.prompt.isEmpty ? old.prompt : new.prompt,
                answer: new.answer.isEmpty ? old.answer : new.answer,
                keyword: new.keyword.isEmpty ? old.keyword : new.keyword,
                submission: new.submission ?? old.submission,
                status: new.status ?? old.status, feedback: new.feedback ?? old.feedback, kind: new.kind ?? old.kind)
        }
        return ReviewSnapshot(exists: exists, inProgress: inProgress,
                              translations: items, conversation: conversation ?? previous.conversation)
    }
    public var completedTranslations: Int { (translations ?? []).filter { $0.status == .complete }.count }
    public var requiredTranslations: Int { Int(ceil(Double(translations?.count ?? 0) * 0.6)) }
    public var conversationUnlocked: Bool { !(translations ?? []).isEmpty && completedTranslations >= requiredTranslations }
    public var percentage: Int {
        if conversation?.status == .complete { return 100 }
        let total = translations?.count ?? 0
        // Translations measure the review; writing is a bonus shown by `conversationCompleted`.
        return total == 0 ? 0 : Int(floor(Double(completedTranslations) / Double(total) * 100))
    }
    public var needsRefresh: Bool { inProgress || (translations ?? []).contains { $0.status == .pending } || conversation?.status == .pending }
}
public struct ReviewDay: Codable, Identifiable, Sendable {
    public struct Word: Codable, Identifiable, Sendable {
        public let id: String
        public var word: String
        public var fields: VocabularyFields?
        public let lang: String
        public let lib: String
    }
    public struct Progress: Codable, Equatable, Sendable {
        public let percentage: Int
        public let conversationCompleted: Bool
        public init(percentage: Int, conversationCompleted: Bool) {
            self.percentage = percentage; self.conversationCompleted = conversationCompleted
        }
    }
    public let date: String
    public let displayDate: String
    public let dayOfWeek: String
    public var words: [Word]
    public var count: Int { words.count }
    public var progressByLang: [String: Progress]
    public let isToday: Bool
    public var id: String { date }
    /// The day in the reader's locale ("10月2日", "Oct 2"), formatted from the ISO `date`; the server's Chinese `displayDate` is the fallback.
    public var localizedDate: String {
        guard let day = try? Date(date, strategy: .iso8601.year().month().day()) else { return displayDate }
        return day.formatted(Date.FormatStyle(locale: .autoupdatingCurrent, timeZone: .gmt).month(.abbreviated).day())
    }
}
public struct ReviewTimeline: Codable, Sendable {
    public let days: [ReviewDay]
    public let nextCursor: String?
    public let reviewedDates: Set<String>?
    public init(days: [ReviewDay], nextCursor: String?, reviewedDates: Set<String>? = nil) {
        self.reviewedDates = reviewedDates
        self.days = days; self.nextCursor = nextCursor
    }

    public func streaks(overrides: [String: ReviewDay.Progress]) -> [String: Int] {
        var completed = reviewedDates ?? []
        for day in days {
            if day.progressByLang.contains(where: { language, progress in
                let id = ReviewSelection(date: day.date, language: language).id
                return (overrides[id] ?? progress).percentage == 100
            }) {
                completed.insert(day.date)
            }
        }

        // Timeline keys are calendar dates, independent of the device time zone and DST.
        let format = Date.ISO8601FormatStyle().year().month().day()
        var result: [String: Int] = [:]
        var previous: Date?
        var count = 0
        for key in completed.sorted() {
            guard let date = try? format.parse(key) else { continue }
            count = previous?.addingTimeInterval(86_400) == date ? count + 1 : 1
            result[key] = count
            previous = date
        }
        return result
    }
}
public struct ReviewSelection: Hashable, Identifiable, Sendable {
    public let date: String
    public let language: String
    public init(date: String, language: String) { self.date = date; self.language = language }
    public var id: String { "\(date):\(language)" }
}
struct ReviewSubmission: Encodable {
    let date: String
    let lang: String
    var index: Int? = nil
    var submission: String? = nil
}

extension Array where Element == ReviewDay {
    public func removingWord(_ id: String) -> [ReviewDay] {
        compactMap { day in
            var day = day
            day.words.removeAll { $0.id == id }
            let languages = Set(day.words.map(\.lang))
            day.progressByLang = day.progressByLang.filter { languages.contains($0.key) }
            return day.words.isEmpty ? nil : day
        }
    }
}
