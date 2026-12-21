import Foundation
import Testing
@testable import kilog

@MainActor
struct CloudSyncTests {
    @Test func deletedRacesAreNotRestoredFromEitherSide() {
        let kept = Race(name: "Kept", date: Date(timeIntervalSinceReferenceDate: 2000))
        let onlyInCloud = Race(name: "Cloud", date: Date(timeIntervalSinceReferenceDate: 1000))
        let deleted = Race(name: "Deleted", date: Date(timeIntervalSinceReferenceDate: 1500))
        let ids: Set = [deleted.id.uuidString]
        #expect(CloudSyncManager.mergedRaces(local: [kept, deleted], cloud: [kept, onlyInCloud], deleted: ids)
                == [onlyInCloud, kept])
        #expect(CloudSyncManager.mergedRaces(local: [kept], cloud: [kept, deleted], deleted: ids) == [kept])
    }
}
