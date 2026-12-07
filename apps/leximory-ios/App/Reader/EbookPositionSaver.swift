import Foundation

@MainActor final class EbookPositionSaver {
    private let save: (String) async throws -> Void
    private let checkpoint: ((String) async -> Void)?
    private var suspended = false
    private var pendingLocation: String?
    private var task: Task<Void, Never>?
    private var writes: Task<Void, Never>?
    private var localWrite: Task<Void, Never>?

    init(checkpoint: ((String) async -> Void)? = nil, save: @escaping (String) async throws -> Void) {
        self.checkpoint = checkpoint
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
        task?.cancel()
        task = Task {
            do { try await Task.sleep(for: .milliseconds(750)) }
            catch { return }
            await persist(location)
        }
    }

    func flush() {
        guard !suspended else { return }
        task?.cancel()
        guard let location = pendingLocation else { return }
        task = Task { await persist(location) }
    }

    func suspend() async {
        suspended = true; pendingLocation = nil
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
