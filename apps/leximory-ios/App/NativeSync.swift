import Foundation
import SwiftUI
import Network
import LeximoryCore

@MainActor @Observable final class NativeSync {
    private(set) var online = true
    private(set) var revision = 0
    private(set) var catalogFailed = false
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var pathAvailable = true
    @ObservationIgnored private var catalogTask: Task<Bool, Never>?
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var scheduledNotes: Task<Void, Never>?
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var notesFailures = 0
    let store: LocalReadingStore
    let client: MobileClient
    let notes: PDFNotesSync?
    var activePDF: PDFNoteDocument?
    init(store: LocalReadingStore, client: MobileClient) {
        self.store = store; self.client = client
        notes = client.notesStore.map { PDFNotesSync(store: $0, remote: client) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--offline") {
            pathAvailable = false; online = false
            Task { await store.setOnline(false) }
        }
        #endif
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self, !stopped else { return }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--offline") { return }
                #endif
                pathAvailable = available
                await store.setOnline(available)
                if available && active { await loadCatalogIfNeeded(); scheduleNotes(); await client.flushVocabularyLevels() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.leximory.sync.path"))
        observer = Task { [weak self, store] in
            for await status in await store.updates() {
                guard let self, !Task.isCancelled else { return }
                online = status.online
            }
        }
    }
    /// Makes one pass when the app becomes active. Edits and reconnection schedule their own passes,
    /// and only unfinished uploads retry, so an idle account makes no periodic requests.
    func run(waitForNextPass: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(30 * 60)) }) async {
        let id = UUID(); runID = id; active = true
        defer { if runID == id { active = false; runID = nil } }
        await loadCatalogIfNeeded()
        if pathAvailable { await client.flushVocabularyLevels() }
        while !Task.isCancelled && !stopped && runID == id {
            await syncNotes()
            do { try await waitForNextPass() } catch { return }
        }
    }
    func loadCatalogIfNeeded() async {
        guard !stopped, pathAvailable, !Task.isCancelled else { return }
        await store.setOnline(pathAvailable)
        guard await client.cachedLibraries() == nil else { return }
        for attempt in 0..<MutationRetry.maxAttempts {
            do {
                _ = try await client.allLibraries()
                try Task.checkCancellation()
                catalogFailed = false
                revision += 1
                return
            } catch {
                guard !stopped, !Task.isCancelled else { return }
                guard pathAvailable, MutationRetry.isRetryable(error), attempt + 1 < MutationRetry.maxAttempts else {
                    catalogFailed = true
                    return
                }
                do { try await MutationRetry.pause(after: attempt) } catch { return }
            }
        }
    }
    func refreshBookmarks(prioritizing expanded: Set<String>) async -> Bool {
        guard !stopped, pathAvailable else { return false }
        if let catalogTask { return await catalogTask.value }
        let task = Task { [self] in
            for attempt in 0..<MutationRetry.maxAttempts {
                guard !Task.isCancelled, !stopped, pathAvailable else { return false }
                await store.setOnline(pathAvailable)
                do {
                    let libraries = try await client.allLibraries()
                    try Task.checkCancellation()
                    catalogFailed = false
                    revision += 1
                    let folders = libraries.filter { !$0.archived }.sorted {
                        expanded.contains($0.id) && !expanded.contains($1.id)
                    }
                    var failure: (any Error)?
                    for folder in folders {
                        try Task.checkCancellation()
                        do {
                            _ = try await client.allTexts(libraryID: folder.id)
                            try Task.checkCancellation()
                            revision += 1
                        } catch {
                            if failure == nil { failure = error }
                        }
                    }
                    if let failure { throw failure }
                    return true
                } catch {
                    guard !Task.isCancelled, MutationRetry.isRetryable(error), attempt + 1 < MutationRetry.maxAttempts else { return false }
                    do { try await MutationRetry.pause(after: attempt) } catch { return false }
                }
            }
            return false
        }
        catalogTask = task
        let complete = await task.value
        catalogTask = nil
        return complete
    }
    func scheduleNotes(after delay: Duration = .milliseconds(600)) {
        scheduledNotes?.cancel()
        scheduledNotes = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            await self?.syncNotes()
        }
    }
    private func syncNotes() async {
        guard active, pathAvailable, !stopped, !Task.isCancelled else { return }
        var complete = true
        do { try await client.synchronizeHighlights() } catch { complete = false }
        do { try await notes?.synchronize(document: activePDF) } catch { complete = false }
        guard !Task.isCancelled, !stopped else { return }
        if complete { notesFailures = 0; return }
        // Unsent highlights or handwriting retry with backoff; reconnection retries immediately.
        notesFailures += 1
        scheduleNotes(after: .seconds(min(300, 15 << min(notesFailures - 1, 5))))
    }
    func pause() { active = false; runID = nil; catalogTask?.cancel(); scheduledNotes?.cancel() }
    func stop(preservingReading: Bool = false) async {
        stopped = true; monitor.cancel(); observer?.cancel(); catalogTask?.cancel()
        scheduledNotes?.cancel()
        await notes?.stop()
        await client.notesStore?.close()
        await store.close(preservingData: preservingReading)
    }
}

extension EnvironmentValues {
    @Entry var nativeSync: NativeSync? = nil
}
