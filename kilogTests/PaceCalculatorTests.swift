import Testing
@testable import kilog

@MainActor
struct PaceCalculatorTests {
    @Test func distanceAcceptsACommaOrAPoint() {
        #expect(PaceCalculator.distance(from: "21,1") == 21.1)
        #expect(PaceCalculator.distance(from: "21.1") == 21.1)
        #expect(PaceCalculator.distance(from: " 15 ") == 15)
        for text in ["", "0", ",", "1.000,5", "abc", "-5"] {
            #expect(PaceCalculator.distance(from: text) == nil)
        }
    }

    @Test func minutesAndSecondsAboveFiftyNineCarryOver() {
        #expect(PaceCalculator.seconds(minutes: "90", seconds: "") == 5400)
        #expect(PaceCalculator.seconds(hours: "1", minutes: "", seconds: "75") == 3675)
        #expect(PaceCalculator.format(5400) == "1:30:00")
    }

    @Test func resultsRoundToTheNearestSecond() {
        #expect(PaceCalculator.format(10_800 / 42.195) == "4:16")
        #expect(PaceCalculator.format(5400 / 21.0975) == "4:16")
        #expect(PaceCalculator.format(300 * 21.0975) == "1:45:29")
        #expect(PaceCalculator.format(59.6) == "1:00")
        #expect(PaceCalculator.format(3599.5) == "1:00:00")
    }

    @Test func aTypedDistanceMatchesTheOnesThatReadTheSame() {
        typealias Distance = PaceCalculatorView.RaceDistance
        #expect(Distance.custom(15).matches(15))
        #expect(!Distance.custom(15).matches(15.5))
        // Shown with two decimals, so both read "15.12 km".
        #expect(Distance.custom(15.123).matches(15.124))
        // The built-in distances can't be added again either.
        #expect(Distance.fiveK.matches(5))
        #expect(Distance.marathon.matches(42.195))
        #expect(!Distance.halfMarathon.matches(21.1))
    }
}
