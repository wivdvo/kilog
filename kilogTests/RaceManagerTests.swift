import Testing
@testable import kilog

@MainActor
struct RaceManagerTests {
    @Test func countdownUsesDaysForTwoWeeksAndWeeksFromThereOn() {
        #expect(RaceManager.countdownText(days: 0) == "Race Day!")
        #expect(RaceManager.countdownText(days: 1) == "1 day")
        #expect(RaceManager.countdownText(days: 14) == "14 days")
        #expect(RaceManager.countdownText(days: 15) == "2 weeks")
        #expect(RaceManager.countdownText(days: 120) == "17 weeks")
        #expect(RaceManager.countdownText(days: 300) == "42 weeks")
    }
}
