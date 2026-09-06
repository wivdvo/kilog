import Foundation

/// Shares equivalent work and prevents superseded callers from treating stale
/// work as a completed refresh. Operations must check cancellation before publishing.
@MainActor
final class RefreshCoordinator<Configuration: Equatable> {
    private var active: (id: UUID, configuration: Configuration, task: Task<Bool, Never>)?

    func cancel() {
        active?.task.cancel()
        active = nil
    }

    func run(
        configuration: Configuration,
        operation: @escaping @MainActor () async -> Void
    ) async -> Bool {
        if active?.configuration == configuration {
            await waitUntilIdle()
            return false
        }

        active?.task.cancel()
        let id = UUID()
        let task = Task {
            guard !Task.isCancelled else { return false }
            await operation()
            guard self.active?.id == id else { return false }
            self.active = nil
            return true
        }
        active = (id, configuration, task)
        let accepted = await task.value
        if active != nil {
            await waitUntilIdle()
            return false
        }
        return accepted
    }

    private func waitUntilIdle() async {
        while let task = active?.task {
            _ = await task.value
        }
    }
}
