import UIKit

@MainActor final class EbookPositionSaver {
    private let save: (String) async throws -> Void
    private let checkpoint: ((String) async -> Void)?
    private var suspended = false
    private var pendingLocation: String?
    private var task: Task<Void, Never>?
    private var writes: Task<Void, Never>?
    private var localWrite: Task<Void, Never>?
    private var throttle: Task<Void, Never>?
    private let syncInterval: Duration

    /// With a `checkpoint`, every page is kept on this device at once, so the server hears about
    /// the latest page at most once per `syncInterval` instead of waking the radio for each turn.
    init(checkpoint: ((String) async -> Void)? = nil, syncInterval: Duration = .seconds(60),
         save: @escaping (String) async throws -> Void) {
        self.checkpoint = checkpoint
        self.syncInterval = syncInterval
        self.save = save
    }

    func schedule(_ location: String) {
        guard !suspended, pendingLocation != location else { return }
        pendingLocation = location
        if let checkpoint {
            let previous = localWrite
            localWrite = Task {
                await previous?.value
                await checkpoint(location)
            }
        }
        if checkpoint != nil {
            guard throttle == nil else { return }
            throttle = Task {
                do { try await Task.sleep(for: syncInterval) } catch { return }
                throttle = nil
                if let latest = pendingLocation { await persist(latest) }
            }
            return
        }
        task?.cancel()
        task = Task {
            do { try await Task.sleep(for: .milliseconds(750)) }
            catch { return }
            await persist(location)
        }
    }

    /// Saves the latest position now. Leaving the reader or the app starts this,
    /// so it asks for background time instead of being suspended mid-request.
    func flush() {
        guard !suspended else { return }
        task?.cancel(); throttle?.cancel(); throttle = nil
        guard let location = pendingLocation else { return }
        let background = BackgroundTime("Save reading position")
        task = Task {
            await persist(location)
            background.end()
        }
    }

    func suspend() async {
        suspended = true; pendingLocation = nil
        throttle?.cancel(); throttle = nil
        task?.cancel(); await task?.value
        await writes?.value
        await localWrite?.value
        task = nil; writes = nil; localWrite = nil
    }
    func resume() { suspended = false }
    private func persist(_ location: String) async {
        guard !suspended else { return }
        let previous = writes
        let checkpoint = localWrite
        // Keep an active request alive when a newer debounce is cancelled. File
        // replacement waits for this chain before resetting the book's position.
        let write = Task {
            await previous?.value
            await checkpoint?.value
            do {
                try await save(location)
                if pendingLocation == location { pendingLocation = nil }
            } catch { /* Reading-position sync never interrupts reading. */ }
        }
        writes = write
        await write.value
    }
}

/// Asks the system to keep the app running until `end()`, or until it runs out of time.
@MainActor private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id); id = .invalid
    }
}
