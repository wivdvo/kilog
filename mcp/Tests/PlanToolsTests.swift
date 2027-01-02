import Foundation
import Testing
@testable import KilogMCPCore

private final class FakeStore: KeyValueStore {
    // As on a real device: kilog always syncs its settings.
    var contents: [String: Any] = ["settings_includeRunning": true]
    func set(_ value: [String: Any], forKey key: String) { contents[key] = value }
    func synchronize() {}

    var days: [String: [String: Any]] { contents[PlanStore.sessionsKey] as? [String: [String: Any]] ?? [:] }
}

private func object(_ json: String) -> [String: Any] {
    try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
}

private func json(_ object: Any) -> String { try! JSONText.string(object) }

struct PlanToolsTests {
    // Thursday 14 January 2027, noon in UTC.
    private static let now = Date(timeIntervalSince1970: 1_799_928_000)
    private let store = FakeStore()
    private let tools: PlanTools

    init() {
        tools = PlanTools(store: PlanStore(store: store, now: { Self.now }))
    }

    @discardableResult
    private func call(_ name: String, _ arguments: String = "{}") throws -> String {
        try tools.call(name, object(arguments))
    }

    private func message(_ name: String, _ arguments: String) -> String? {
        do { _ = try call(name, arguments); return nil } catch { return (error as? ToolError)?.message }
    }

    private let easy = """
        {"courseName": "Easy run", "courseDescription": "Relaxed.", "sportType": 1, "sections": [
          {"sectionType": 2, "targetType": 1, "targetValue": 10000, "intensityType": 1, "sectionIntensity": 2}]}
        """
    // As COROS returns it for one of the workouts in its library, with a description.
    private let intervals = """
        {"courseName": "7 x 800m threshold", "courseDescription": "Hard but even.", "sportType": 1, "sections": [
          {"sectionType": 1, "targetType": 4, "intensityType": 1, "sectionIntensity": 2},
          {"intervalGroup": true, "repeats": 7, "sets": [
            {"sectionType": 2, "targetType": 1, "targetValue": 800, "intensityType": 2, "intensityValueStart": 255, "intensityValueEnd": 270},
            {"sectionType": 3, "targetType": 2, "targetValue": 90, "intensityType": 2, "sectionIntensity": 1}]},
          {"sectionType": 4, "targetType": 4, "intensityType": 1, "sectionIntensity": 2}]}
        """

    // MARK: Saved format

    /// The keys and types `PlannedSession(stored:)` reads in the app.
    @Test func aSessionIsSavedAsTheAppReadsIt() throws {
        try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy), "averagePace": 330}"#)
        let saved = try #require(store.days["2027-01-16"])
        #expect(saved["km"] as? Double == 10)
        #expect(saved["pace"] as? Int == 330)
        #expect(saved["note"] as? String == "Easy run\nRelaxed.")
    }

    @Test func theCourseComesBackAsItWasSent() throws {
        // A field kilog doesn't know stays too.
        let course = intervals.replacingOccurrences(of: #""sportType": 1,"#, with: #""sportType": 1, "extra": "x","#)
        try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(course)}"#)
        let details = try call("queryScheduledWorkoutDetails", #"{"date": "20270116", "idInPlan": "20270116"}"#)
        #expect(details.contains("Course JSON: " + json(object(course))))
        #expect(details.contains("Editable: yes"))
    }

    @Test func removedDaysStayAsEmpty() throws {
        try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy)}"#)
        try call("moveScheduledWorkout", #"{"date": "20270116", "idInPlan": "20270116", "newDate": "20270117"}"#)
        #expect(store.days["2027-01-16"]?.isEmpty == true)
        #expect(store.days["2027-01-17"]?["km"] as? Double == 10)
        #expect(store.days["2027-01-17"]?["courses"] != nil)
        try call("removeScheduledWorkout", #"{"date": "20270117", "idInPlan": "20270117"}"#)
        #expect(store.days["2027-01-17"]?.isEmpty == true)
        #expect(try call("queryTrainingSchedule", #"{"startDate": "20270101", "endDate": "20270131"}"#).contains("Nothing planned."))
    }

    @Test func otherDaysAreKeptAndOldCoursesDropped() throws {
        store.contents[PlanStore.sessionsKey] = [
            "2026-12-01": ["km": 8.0, "courses": "[\(easy)]"], "2027-01-10": ["km": 9.0, "courses": "[\(easy)]"],
            "2027-01-20": ["note": "Gym"]
        ]
        try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy)}"#)
        #expect(store.days.count == 4)
        #expect(store.days["2026-12-01"]?["km"] as? Double == 8)
        #expect(store.days["2026-12-01"]?["courses"] == nil)
        #expect(store.days["2027-01-10"]?["courses"] != nil)
        #expect(store.days["2027-01-20"]?["note"] as? String == "Gym")
    }

    @Test func nothingIsReadOrWrittenBeforeICloudHasDelivered() {
        store.contents = [:]
        #expect(message("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy)}"#)?.contains("iCloud") == true)
        #expect(message("queryTrainingSchedule", "{}")?.contains("iCloud") == true)
        #expect(store.contents.isEmpty)
    }

    // MARK: Totals

    @Test(arguments: [
        // The middle of the range.
        (#"[{"targetType": 1, "targetValue": 10000, "intensityType": 2, "intensityValueStart": 300, "intensityValueEnd": 316}]"#, 10000, 308),
        // 40 minutes at 5:00 are 8 km.
        (#"[{"targetType": 2, "targetValue": 2400, "intensityType": 2, "intensityValueStart": 300, "intensityValueEnd": 300}]"#, 8000, 300),
        // 2 km easy, 4 times 1 km fast and 500 m slow: 8 km in 2800 s.
        (#"[{"targetType": 1, "targetValue": 2000, "intensityType": 2, "intensityValueStart": 400, "intensityValueEnd": 400}, {"intervalGroup": true, "repeats": 4, "sets": [{"targetType": 1, "targetValue": 1000, "intensityType": 2, "intensityValueStart": 300, "intensityValueEnd": 300}, {"targetType": 1, "targetValue": 500, "intensityType": 2, "intensityValueStart": 400, "intensityValueEnd": 400}]}]"#, 8000, 350),
        (#"[{"targetType": 1, "targetValue": 10000, "intensityType": 2, "sectionIntensity": 2}]"#, 10000, nil),
        (#"[{"targetType": 2, "targetValue": 2400, "intensityType": 1, "sectionIntensity": 2}]"#, nil, nil),
        // A part without a distance: the known part alone would be wrong.
        (#"[{"targetType": 4}, {"targetType": 1, "targetValue": 5000}]"#, nil, nil)
    ] as [(String, Int?, Int?)])
    func totalsFollowFromTheSectionsOnlyIfAllOfThemSayEnough(sections: String, meters: Int?, pace: Int?) throws {
        let entry = try CourseEntry(object(#"{"courseName": "a", "courseDescription": "b", "sportType": 1, "sections": \#(sections)}"#))
        #expect(entry.course.totals == Course.Totals(meters: meters, pace: pace))
    }

    @Test func aMissingDistanceIsPointedOutAndCanBeGiven() throws {
        #expect(try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(intervals)}"#).contains("won't count"))
        let updated = try call("updateScheduledWorkout",
                               #"{"date": "20270116", "idInPlan": "20270116", "course": \#(intervals), "totalDistance": 10050}"#)
        #expect(updated.contains("Distance: 10.05 km"))
        #expect(!updated.contains("won't count"))
        #expect(store.days["2027-01-16"]?["km"] as? Double == 10.05)
    }

    // MARK: Single workouts

    @Test func aTakenDayIsNotOverwritten() throws {
        try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy)}"#)
        let error = message("createScheduledWorkout", #"{"date": "20270116", "course": \#(intervals)}"#)
        #expect(error?.contains("already has one") == true)
        #expect(store.days["2027-01-16"]?["note"] as? String == "Easy run\nRelaxed.")
    }

    @Test func onlyTodayToAYearAheadCanBePlanned() throws {
        #expect(message("createScheduledWorkout", #"{"date": "20270113", "course": \#(easy)}"#)?.contains("20270114") == true)
        #expect(message("createScheduledWorkout", #"{"date": "20280115", "course": \#(easy)}"#) != nil)
        #expect(message("createScheduledWorkout", #"{"date": "20270230", "course": \#(easy)}"#)?.contains("real date") == true)
        try call("createScheduledWorkout", #"{"date": "20270114", "course": \#(easy)}"#)
        try call("createScheduledWorkout", #"{"date": "20280114", "course": \#(easy)}"#)
    }

    @Test func anIdFromCorosIsRefused() throws {
        try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy)}"#)
        #expect(message("removeScheduledWorkout", #"{"date": "20270116", "idInPlan": "475267437556842796"}"#)?.contains("COROS") == true)
        #expect(store.days["2027-01-16"]?.isEmpty == false)
    }

    @Test func aMissedSessionCanBeMovedButOnlyToAFreeDay() throws {
        store.contents[PlanStore.sessionsKey] = ["2027-01-12": ["km": 8.0], "2027-01-15": ["note": "Gym"]]
        #expect(message("moveScheduledWorkout", #"{"date": "20270112", "idInPlan": "20270112", "newDate": "20270115"}"#) != nil)
        #expect(message("moveScheduledWorkout", #"{"date": "20270112", "idInPlan": "20270112", "newDate": "20270113"}"#) != nil)
        try call("moveScheduledWorkout", #"{"date": "20270112", "idInPlan": "20270112", "newDate": "20270116"}"#)
        #expect(store.days["2027-01-16"]?["km"] as? Double == 8)
    }

    /// For copying to COROS what was typed on the iPhone.
    @Test func aSessionFromTheAppGetsASimpleCourse() throws {
        store.contents[PlanStore.sessionsKey] = [
            "2027-01-15": ["km": 12.5, "pace": 315, "note": "Along the river"], "2027-01-16": ["note": "Gym"], "2027-01-17": ["km": 5]
        ]
        let details = try call("queryScheduledWorkoutDetails", #"{"date": "20270115", "idInPlan": "20270115"}"#)
        #expect(details.contains(json(object("""
            {"courseName": "Along the river", "courseDescription": "Along the river", "sportType": 1, "sections": [
              {"sectionType": 2, "targetType": 1, "targetValue": 12500, "intensityType": 2, "intensityValueStart": 315, "intensityValueEnd": 315}]}
            """))))
        #expect(try call("queryScheduledWorkoutDetails", #"{"date": "20270116", "idInPlan": "20270116"}"#).contains("no course"))
        #expect(try call("queryScheduledWorkoutDetails", #"{"date": "20270117", "idInPlan": "20270117"}"#).contains(#""courseDescription":"5 km""#))
    }

    @Test(arguments: [
        #"{"courseName": "a", "courseDescription": "", "sportType": 1, "sections": [{"targetType": 4}]}"#,
        #"{"courseName": "a", "courseDescription": "b", "sportType": 1, "sections": []}"#,
        #"{"courseName": "a", "courseDescription": "b", "sportType": 1, "sections": [{"targetType": 1}]}"#,
        #"{"courseName": "a", "courseDescription": "b", "sportType": 1, "sections": [{"targetValue": 1000}]}"#,
        #"{"courseName": "a", "courseDescription": "b", "sportType": 1, "sections": [{"intervalGroup": true, "repeats": 3}]}"#,
        #"{"courseName": "a", "courseDescription": "b", "sportType": 3, "sections": [{"targetType": 4}]}"#,
        #"{"courseName": "a", "courseDescription": "b", "sportType": 1, "sections": [{"targetType": 1, "targetValue": 10000, "intensityType": 2, "intensityValueStart": 5, "intensityValueEnd": 6}]}"#,
        #"{"courseName": "a", "sportType": 1}"#
    ])
    func brokenCoursesAreRefused(course: String) {
        #expect(message("createScheduledWorkout", #"{"date": "20270116", "course": \#(course)}"#) != nil)
        #expect(store.days.isEmpty)
    }

    // MARK: Schedule

    @Test func theScheduleShowsTheWeekWithRacesInOrder() throws {
        let race = #"[{"id": "6F1D7C1E-6E0B-4C62-9E0B-0B7C5E1D2A3B", "name": "Half", "date": \#(Self.now.addingTimeInterval(3 * 86400).timeIntervalSinceReferenceDate), "distanceKm": 21.1}]"#
        store.contents["races_v1"] = Data(race.utf8)
        store.contents[PlanStore.sessionsKey] = ["2027-01-11": ["km": 5.0], "2027-01-18": ["km": 6.0], "2027-01-16": ["pace": 300]]
        #expect(try call("queryTrainingSchedule") == """
            kilog training schedule 20270111 to 20270117

            Mon 20270111
            idInPlan: 20270111
            Distance: 5 km
            Pace: not set

            Sat 20270116
            idInPlan: 20270116
            Distance: not set
            Pace: 5:00 /km

            Sun 20270117: race "Half", 21.1 km
            """)
        #expect(try call("createScheduledWorkout", #"{"date": "20270117", "course": \#(easy)}"#).contains("shows the race \"Half\""))
    }

    // MARK: Plans

    private func plan(_ days: [(Int, String)], info: String, more: String = "") -> String {
        let list = days.map { day, course in course.replacingOccurrences(of: #""sportType""#, with: "\"dayNo\": \(day), \"sportType\"") }
        return "{\"planInfo\": \(info), \"courseList\": [\(list.joined(separator: ","))]\(more)}"
    }

    private let rest = #"{"courseName": "Rest", "courseDescription": "Recovery day", "sportType": 4, "sections": []}"#
    private let ride = #"{"courseName": "Ride", "courseDescription": "Easy spin.", "sportType": 2, "sections": [{"targetType": 1, "targetValue": 30000}]}"#

    @Test func aPlanBecomesItsDays() throws {
        let info = #"{"planName": "10K", "planOverview": "Build.", "planStartDate": 20270118, "totalWeeks": 4}"#
        let text = try call("createTrainingPlan", plan([(0, easy), (1, rest), (2, intervals), (3, easy), (3, easy), (4, ride), (4, easy)], info: info,
                                                       more: #", "phaseInfo": {"periodization": []}, "dayDetails": [{"dayNo": 2, "totalDistance": 10000}]"#))
        #expect(text.contains("days: 4."))
        #expect(text.contains("planId for updateTrainingPlan: 20270118"))
        #expect(store.days.keys.sorted() == ["2027-01-18", "2027-01-20", "2027-01-21", "2027-01-22"])
        #expect(store.days["2027-01-20"]?["km"] as? Double == 10)
        // Two runs count together, a ride only as a note.
        #expect(store.days["2027-01-21"]?["km"] as? Double == 20)
        #expect(store.days["2027-01-22"]?["km"] as? Double == 10)
        #expect(store.days["2027-01-22"]?["note"] as? String == "Ride\nEasy spin.\n\nEasy run\nRelaxed.")
        #expect(message("updateScheduledWorkout", #"{"date": "20270121", "idInPlan": "20270121", "course": \#(easy)}"#)?.contains("2 workouts") == true)
    }

    @Test func aPlanReplacesSessionsOnlyWhenAsked() throws {
        store.contents[PlanStore.sessionsKey] = ["2027-01-19": ["note": "Gym"]]
        let info = #"{"planStartDate": 20270118}"#
        let days = [(0, easy), (1, easy)]
        #expect(message("createTrainingPlan", plan(days, info: info))?.contains("20270119") == true)
        #expect(store.days.count == 1)
        try call("createTrainingPlan", plan(days, info: info, more: #", "replaceExisting": true"#))
        #expect(store.days["2027-01-19"]?["km"] as? Double == 10)
    }

    @Test func anUpdateChangesOnlyItsDaysFromTodayOn() throws {
        store.contents[PlanStore.sessionsKey] = ["2027-01-12": ["km": 5.0], "2027-01-15": ["km": 6.0], "2027-01-16": ["km": 7.0], "2027-01-17": ["km": 8.0]]
        let text = try call("updateTrainingPlan", plan([(0, easy), (3, rest), (4, easy)], info: #"{"planId": "20270112"}"#))
        #expect(text.contains("Updated days: 1."))
        #expect(text.contains("Cleared: 20270115"))
        #expect(text.contains("Skipped, in the past: 20270112"))
        #expect(["2027-01-12", "2027-01-16", "2027-01-17"].map { store.days[$0]?["km"] as? Double } == [5, 10, 8])
        #expect(store.days["2027-01-15"]?.isEmpty == true)
    }

    // MARK: Gym

    private let gym = #"{"courseName": "Gym A", "courseDescription": "Row 3 x 10", "sportType": 2, "sections": []}"#

    @Test func aGymSessionIsSavedWithItsTypeAndKeepsItOnAMove() throws {
        #expect(message("createScheduledWorkout", #"{"date": "20270116", "course": \#(gym)}"#)?.contains("sections") == true)
        let text = try call("createScheduledWorkout", #"{"date": "20270116", "course": \#(gym), "sessionType": "gym"}"#)
        #expect(text.contains("sessionType: gym"))
        #expect(!text.contains("Distance"))
        try call("moveScheduledWorkout", #"{"date": "20270116", "idInPlan": "20270116", "newDate": "20270117"}"#)
        let saved = try #require(store.days["2027-01-17"])
        #expect(Set(saved.keys) == ["type", "note", "courses"])
        #expect(saved["type"] as? String == "gym")
        #expect(saved["note"] as? String == "Gym A\nRow 3 x 10")
        let details = try call("queryScheduledWorkoutDetails", #"{"date": "20270117", "idInPlan": "20270117"}"#)
        #expect(details.contains("Course JSON: " + json(object(gym))))
    }

    @Test func anUpdateKeepsTheGymTypeUnlessItBecomesARun() throws {
        store.contents[PlanStore.sessionsKey] = ["2027-01-16": ["type": "gym", "note": "Gym", "km": 3.0]]
        #expect(try !call("queryTrainingSchedule", #"{"startDate": "20270116"}"#).contains("Distance"))
        #expect(try call("queryScheduledWorkoutDetails", #"{"date": "20270116", "idInPlan": "20270116"}"#).contains("gym session"))
        try call("updateScheduledWorkout", #"{"date": "20270116", "idInPlan": "20270116", "course": \#(ride)}"#)
        #expect(store.days["2027-01-16"]?["type"] as? String == "gym")
        try call("updateScheduledWorkout", #"{"date": "20270116", "idInPlan": "20270116", "course": \#(easy)}"#)
        #expect(store.days["2027-01-16"]?["type"] == nil)
        #expect(store.days["2027-01-16"]?["km"] as? Double == 10)
    }

    @Test func aDayWithARunIsNeverAGymSession() throws {
        #expect(message("createScheduledWorkout", #"{"date": "20270116", "course": \#(easy), "sessionType": "gym"}"#)?.contains("is a run") == true)
        #expect(message("createScheduledWorkout", #"{"date": "20270116", "course": \#(ride), "sessionType": "yoga"}"#) != nil)
        #expect(message("createScheduledWorkout", #"{"date": "20270116", "course": \#(ride), "sessionType": "gym", "totalDistance": 5000}"#) != nil)
        let info = #"{"planStartDate": 20270118}"#
        let details = #", "dayDetails": [{"dayNo": 0, "sessionType": "gym"}]"#
        #expect(message("createTrainingPlan", plan([(0, gym), (0, easy)], info: info, more: details))?.contains("is a run") == true)
        #expect(store.days.isEmpty)
        try call("createTrainingPlan", plan([(0, gym), (1, easy)], info: info, more: details))
        #expect(store.days["2027-01-18"]?["type"] as? String == "gym")
        #expect(store.days["2027-01-19"]?["type"] == nil)
    }

    @Test func anUnknownTypeIsKept() throws {
        store.contents[PlanStore.sessionsKey] = ["2027-01-16": ["type": "swim", "note": "Pool", "km": 2.0]]
        try call("moveScheduledWorkout", #"{"date": "20270116", "idInPlan": "20270116", "newDate": "20270117"}"#)
        #expect(store.days["2027-01-17"]?["type"] as? String == "swim")
        #expect(store.days["2027-01-17"]?["km"] as? Double == 2)
    }

    // MARK: Protocol

    private func answer(_ line: String) throws -> [String: Any] {
        object(try #require(MCPServer(tools: tools).answer(to: line)))
    }

    @Test func theServerAnswersAsMCPExpects() throws {
        let start = try answer(#"{"jsonrpc": "2.0", "id": 0, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}}"#)
        #expect((start["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
        #expect(MCPServer(tools: tools).answer(to: #"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#) == nil)

        let failed = try answer(#"{"jsonrpc": "2.0", "id": "a", "method": "tools/call", "params": {"name": "createScheduledWorkout", "arguments": {}}}"#)
        #expect(failed["id"] as? String == "a")
        #expect((failed["result"] as? [String: Any])?["isError"] as? Bool == true)
        #expect(try answer(#"{"jsonrpc": "2.0", "id": 1, "method": "resources/list"}"#)["error"] != nil)
        #expect(try answer("nonsense")["error"] != nil)
    }

    @Test func everyListedToolExists() throws {
        let result = try answer(#"{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}"#)["result"] as? [String: Any]
        let names = try #require(result?["tools"] as? [[String: Any]]).compactMap { $0["name"] as? String }
        #expect(names.count == 8)
        for name in names { #expect(message(name, "{}")?.contains("Unknown tool") != true) }
    }
}
