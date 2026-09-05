import Testing
@testable import kilog

@MainActor
struct RefreshCoordinatorTests {
    @Test func equivalentRequestsShareWorkAndOnlyOneAssessesGoals() async {
        let coordinator = RefreshCoordinator<Int>()
        let started = Gate()
        let release = Gate()
        let joined = Gate()
        var queries = 0
        let first = Task {
            await coordinator.run(configuration: 1) {
                queries += 1
                started.open()
                await release.wait()
            }
        }
        await started.wait()
        let second = Task {
            joined.open()
            return await coordinator.run(configuration: 1) { queries += 1 }
        }
        await joined.wait()
        release.open()

        #expect(await first.value)
        #expect(await second.value == false)
        #expect(queries == 1)
    }

    @Test func changedSettingsCancelStaleWorkAndWaitForReplacement() async {
        let coordinator = RefreshCoordinator<Int>()
        let oldStarted = Gate()
        let oldRelease = Gate()
        let newStarted = Gate()
        let newRelease = Gate()
        var published: [Int] = []
        let old = Task {
            await coordinator.run(configuration: 1) {
                oldStarted.open()
                await oldRelease.wait()
                if !Task.isCancelled { published.append(1) }
            }
        }
        await oldStarted.wait()
        let replacement = Task {
            await coordinator.run(configuration: 2) {
                newStarted.open()
                await newRelease.wait()
                if !Task.isCancelled { published.append(2) }
            }
        }
        await newStarted.wait()
        oldRelease.open()
        newRelease.open()

        #expect(await old.value == false)
        #expect(await replacement.value)
        #expect(published == [2])
    }

    @Test func staleCompletionCannotClearNewerRequest() async {
        let coordinator = RefreshCoordinator<Int>()
        let oldStarted = Gate()
        let oldRelease = Gate()
        let newStarted = Gate()
        let newRelease = Gate()
        let joined = Gate()
        var queries = 0
        let old = Task {
            await coordinator.run(configuration: 1) {
                oldStarted.open()
                await oldRelease.wait()
            }
        }
        await oldStarted.wait()
        let replacement = Task {
            await coordinator.run(configuration: 2) {
                queries += 1
                newStarted.open()
                await newRelease.wait()
            }
        }
        await newStarted.wait()
        let follower = Task {
            joined.open()
            return await coordinator.run(configuration: 2) { queries += 1 }
        }
        await joined.wait()
        // Complete the replacement before the cancelled query returns.
        newRelease.open()
        #expect(await replacement.value)
        #expect(await follower.value == false)
        oldRelease.open()
        #expect(await old.value == false)
        #expect(queries == 1)
    }

    @Test func completedRequestsDoNotCacheLaterRefreshes() async {
        let coordinator = RefreshCoordinator<Int>()
        var queries = 0
        #expect(await coordinator.run(configuration: 1) { queries += 1 })
        #expect(await coordinator.run(configuration: 1) { queries += 1 })
        #expect(queries == 2)
    }

    @Test func cancellingOneCallerDoesNotCancelSharedRefresh() async {
        let coordinator = RefreshCoordinator<Int>()
        let started = Gate()
        let release = Gate()
        let joined = Gate()
        var published = false
        let first = Task {
            await coordinator.run(configuration: 1) {
                started.open()
                await release.wait()
                published = !Task.isCancelled
            }
        }
        await started.wait()
        let second = Task {
            joined.open()
            return await coordinator.run(configuration: 1) {}
        }
        await joined.wait()
        first.cancel()
        release.open()
        #expect(await first.value)
        #expect(await second.value == false)
        #expect(published)
    }
}

/// Explicit handoffs keep concurrency tests independent of timing and sleeps.
@MainActor
private final class Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}
