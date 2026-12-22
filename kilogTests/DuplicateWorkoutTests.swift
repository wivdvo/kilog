import Foundation
import HealthKit
import Testing
@testable import kilog

@MainActor
struct DuplicateWorkoutTests {
    private let morning = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func recording(_ source: String, from start: Double, to end: Double, km: Double) -> WorkoutRecording {
        WorkoutRecording(id: UUID(), start: morning.addingTimeInterval(start * 60),
                         end: morning.addingTimeInterval(end * 60), meters: km * 1000, source: source)
    }

    /// The distances that still count, in the order given.
    private func counted(_ recordings: WorkoutRecording...) -> [Double] {
        let duplicates = WorkoutRecording.duplicates(in: recordings)
        return recordings.filter { !duplicates.contains($0.id) }.map { $0.meters / 1000 }
    }

    // MARK: Duplicates

    @Test func sameRunFromTwoAppsCountsOnceWithTheLongerDistance() {
        #expect(counted(recording("coros", from: 0, to: 50, km: 10),
                        recording("phone", from: 1, to: 51, km: 10.2)) == [10.2])
    }

    @Test func sameRunFromThreeAppsCountsOnce() {
        #expect(counted(recording("coros", from: 0, to: 50, km: 10),
                        recording("garmin", from: 0, to: 50, km: 10),
                        recording("strava", from: 0, to: 50, km: 10)) == [10])
    }

    @Test func copyWithoutDistanceIsTheOneDropped() {
        #expect(counted(recording("gym", from: 0, to: 30, km: 0),
                        recording("watch", from: 1, to: 31, km: 6)) == [6])
    }

    @Test func recordingLeftRunningIsMatchedByStartAndDistance() {
        #expect(counted(recording("coros", from: 0, to: 50, km: 10),
                        recording("phone", from: 1, to: 95, km: 10.4)) == [10.4])
    }

    @Test func sameAppSavingAnIdenticalRunTwiceCountsOnce() {
        #expect(counted(recording("garmin", from: 0, to: 50, km: 10),
                        recording("garmin", from: 0, to: 50, km: 10)) == [10])
    }

    @Test func duplicatesAreFoundWithOtherRunsInBetween() {
        #expect(counted(recording("coros", from: 1440, to: 1490, km: 8),
                        recording("phone", from: 0, to: 50, km: 5),
                        recording("phone", from: 1440, to: 1490, km: 8.1),
                        recording("coros", from: 0, to: 50, km: 5.1)) == [8.1, 5.1])
    }

    // MARK: Separate workouts

    @Test func warmUpAndRaceBothCount() {
        #expect(counted(recording("coros", from: 0, to: 15, km: 2),
                        recording("phone", from: 15, to: 60, km: 10)) == [2, 10])
    }

    @Test func equalRunsBackToBackBothCount() {
        #expect(counted(recording("coros", from: 0, to: 25, km: 5),
                        recording("phone", from: 25, to: 50, km: 5)) == [5, 5])
    }

    @Test func runsThatOnlyPartlyOverlapBothCount() {
        #expect(counted(recording("coros", from: 0, to: 40, km: 8),
                        recording("phone", from: 20, to: 60, km: 8)) == [8, 8])
    }

    @Test func shortRunInsideAMuchLongerRecordingCounts() {
        #expect(counted(recording("coros", from: 0, to: 240, km: 15),
                        recording("phone", from: 180, to: 210, km: 5)) == [15, 5])
    }

    @Test func sameStartWithADifferentLengthAndDistanceBothCount() {
        #expect(counted(recording("coros", from: 0, to: 120, km: 20),
                        recording("phone", from: 0, to: 20, km: 4)) == [20, 4])
    }

    @Test func shortIntervalsThatBarelyOverlapBothCount() {
        #expect(counted(recording("coros", from: 0, to: 1.5, km: 0.4),
                        recording("phone", from: 1.4, to: 2.9, km: 0.4)) == [0.4, 0.4])
    }

    @Test func differentRunsFromOneAppAtTheSameTimeBothCount() {
        // Two runs typed into the Health app without changing the suggested time.
        #expect(counted(recording("health", from: 0, to: 30, km: 5),
                        recording("health", from: 0, to: 30, km: 7)) == [5, 7])
    }
}
