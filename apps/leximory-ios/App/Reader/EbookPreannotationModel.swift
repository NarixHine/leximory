import SwiftUI
import LeximoryCore

struct PreparedEbookAnnotation: Hashable, Identifiable {
    let unit: EbookAnnotationUnit
    let unitID: String
    let annotation: EbookAnnotation
    var id: String { annotation.id }
}
struct EbookAnnotationSelection: Identifiable {
    let id = UUID()
    let prepared: PreparedEbookAnnotation
    let rect: CGRect
}

@MainActor @Observable final class EbookPreannotationModel {
    let textID: String
    let sourceVersion: String
    private(set) var enabled = true
    private(set) var revision = 0
    private(set) var units: [EbookAnnotationUnit] = []
    private var pages: [String: EbookAnnotationPage] = [:]
    private var failed = Set<String>()
    private var windowRevision = UUID()
    /// The AI 注解 allowance ran out; preparation waits until the reader returns or the allowance renews.
    private(set) var quotaExhausted = false
    private var loaded = Set<String>()
    private var windowOrigin: String?
    private var settled = false
    private let settleDelay: Duration
    private struct Preparation {
        let id: UUID
        let task: Task<Void, Never>
    }
    var online = true
    var active = true
    @ObservationIgnored private let client: MobileClient
    @ObservationIgnored private var preparations: [String: Preparation] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?

    init(textID: String, sourceVersion: String, client: MobileClient, settleDelay: Duration = .seconds(3)) {
        self.textID = textID; self.sourceVersion = sourceVersion; self.client = client
        self.settleDelay = settleDelay
    }
    var annotations: [PreparedEbookAnnotation] {
        guard enabled else { return [] }
        return units.flatMap { unit in
            guard let page = pages[unit.id] else { return [PreparedEbookAnnotation]() }
            return page.annotations.map { PreparedEbookAnnotation(unit: unit, unitID: page.unitId, annotation: $0) }
        }
    }
    /// Reads the switch in 设定, on opening a book and whenever 设定 changes it.
    func restorePreference() async { apply(await client.ebookPreannotationEnabled()) }
    func setEnabled(_ enabled: Bool) {
        Task { await client.setEbookPreannotationEnabled(enabled) }
        apply(enabled)
    }
    private func apply(_ enabled: Bool) {
        let changed = enabled != self.enabled
        self.enabled = enabled; revision += 1
        guard changed else { return }
        failed.removeAll(); quotaExhausted = false
        resetDwell()
        if enabled { units = [] } else { cancelPreparations(); loading?.cancel() }
    }
    func setWindow(_ values: [EbookAnnotationUnit], origin: String? = nil) {
        var ids = Set<String>()
        let window = values.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ids.insert($0.id).inserted }
        guard enabled else { units = window; return }
        let origin = origin ?? window.first?.location
        if origin != windowOrigin { windowOrigin = origin; resetDwell() }
        units = window; revision += 1
        for id in preparations.keys where !ids.contains(id) {
            preparations.removeValue(forKey: id)?.task.cancel()
        }
        let generation = UUID(); windowRevision = generation
        loading?.cancel()
        loading = Task {
            for unit in window where !loaded.contains(unit.id) {
                var cached = pages[unit.id]
                if cached == nil { cached = await client.cachedEbookAnnotations(textID: textID, version: sourceVersion, unit: unit) }
                guard !Task.isCancelled, windowRevision == generation else { return }
                if let cached, pages[unit.id] == nil { pages[unit.id] = cached; revision += 1 }
                loaded.insert(unit.id)
                start()
            }
            if pages.count > 80 { pages = pages.filter { ids.contains($0.key) }; loaded.formIntersection(ids) }
            start()
        }
    }
    func resume(online: Bool, active: Bool) {
        let recovering = (!self.online && online) || (!self.active && active)
        self.online = online; self.active = active
        if !active || !online { cancelPreparations(); resetDwell(); return }
        if recovering { failed.removeAll(); quotaExhausted = false }
        start()
    }
    func stop() { active = false; cancelPreparations(); loading?.cancel(); resetDwell() }
    private func resetDwell() {
        settling?.cancel(); settling = nil; settled = false
    }
    private func cancelPreparations() {
        let pending = preparations.values
        preparations.removeAll()
        for preparation in pending { preparation.task.cancel() }
    }
    private func start() {
        guard enabled, active, online, !quotaExhausted else { return }
        guard settled else {
            guard settling == nil, !units.isEmpty else { return }
            settling = Task {
                do { try await Task.sleep(for: settleDelay) } catch { return }
                guard !Task.isCancelled else { return }
                settling = nil; settled = true; start()
            }
            return
        }
        for unit in units where preparations.count < 6 && loaded.contains(unit.id) &&
            pages[unit.id]?.complete != true && !failed.contains(unit.id) && preparations[unit.id] == nil {
            let runID = UUID()
            let task = Task {
                defer {
                    if preparations[unit.id]?.id == runID {
                        preparations[unit.id] = nil
                        start()
                    }
                }
                var completed = false
                for attempt in 0..<3 {
                    do {
                        for try await event in client.ebookAnnotations(textID: textID, version: sourceVersion, unit: unit) {
                            try Task.checkCancellation()
                            switch event {
                            case .annotation(let id, let annotation):
                                if pages[unit.id]?.unitId != id { pages[unit.id] = EbookAnnotationPage(unitId: id) }
                                if pages[unit.id]?.annotations.contains(where: { $0.id == annotation.id }) != true {
                                    pages[unit.id]?.annotations.append(annotation); revision += 1
                                }
                            case .complete(let id):
                                if pages[unit.id]?.unitId != id { pages[unit.id] = EbookAnnotationPage(unitId: id) }
                                pages[unit.id]?.complete = true; completed = true
                                NotificationCenter.default.post(name: .ebookPreannotationUsageChanged, object: nil)
                            case .failed(let detail): throw MobileFailure(error: detail)
                            }
                        }
                        guard completed else { throw URLError(.cannotParseResponse) }
                        break
                    } catch {
                        if Task.isCancelled { return }
                        let failure = MobileClient.cause(of: error) as? MobileFailure
                        if failure?.error.code == "quota_exceeded" {
                            quotaExhausted = true; return
                        }
                        if failure?.error.retryable != false, attempt < 2 {
                            do { try await Task.sleep(for: .seconds(attempt + 1)) } catch { return }
                            continue
                        }
                        failed.insert(unit.id)
                        break
                    }
                }
            }
            preparations[unit.id] = Preparation(id: runID, task: task)
        }
    }
}

extension Notification.Name {
    static let ebookPreannotationUsageChanged = Notification.Name("ebookPreannotationUsageChanged")
    /// 设定 saved a new 电子书预注释 choice; an open book reads it again.
    static let ebookPreannotationPreferenceChanged = Notification.Name("ebookPreannotationPreferenceChanged")
}
