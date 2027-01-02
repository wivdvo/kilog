import Foundation

/// The tools, named and shaped like the ones of the COROS MCP, so that an agent can
/// send the same workout to both.
struct PlanTools {
    let store: PlanStore

    func call(_ name: String, _ arguments: [String: Any]) throws -> String {
        let arguments = Arguments(values: arguments)
        switch name {
        case "queryTrainingSchedule": return try query(arguments)
        case "queryScheduledWorkoutDetails": return try details(arguments)
        case "createScheduledWorkout": return try create(arguments)
        case "updateScheduledWorkout": return try update(arguments)
        case "moveScheduledWorkout": return try move(arguments)
        case "removeScheduledWorkout": return try remove(arguments)
        case "createTrainingPlan": return try createPlan(arguments)
        case "updateTrainingPlan": return try updatePlan(arguments)
        default: throw ToolError("Unknown tool \(name).")
        }
    }

    // MARK: Reading

    private func query(_ arguments: Arguments) throws -> String {
        let today = store.today
        var start = try arguments.optionalDay("startDate"), end = try arguments.optionalDay("endDate")
        if start == nil, end == nil {
            start = today.adding(-today.weekday)
            end = start?.adding(6)
        }
        // As in the COROS MCP: a missing start is today, a missing end is the start.
        let first = start ?? today, last = end ?? first
        let range = min(first, last)...max(first, last)

        let sessions = try store.sessions().filter { range.contains($0.key) }
        let races = try store.races().filter { range.contains($0.key) }
        var lines = ["kilog training schedule \(range.lowerBound.id) to \(range.upperBound.id)"]
        for day in Set(sessions.keys).union(races.keys).sorted() {
            lines.append("")
            if let race = races[day] {
                lines.append("\(day.weekdayName) \(day.id): race \"\(race.name)\""
                             + (race.distanceKm.map { ", " + Format.km($0) } ?? ""))
            }
            if let session = sessions[day] { lines.append(summary(session, on: day)) }
        }
        if sessions.isEmpty, races.isEmpty { lines.append("Nothing planned.") }
        return lines.joined(separator: "\n")
    }

    private func details(_ arguments: Arguments) throws -> String {
        let day = try arguments.scheduledDay()
        let session = try existing(on: day)
        var lines = [summary(session, on: day), "Editable: " + (day >= store.today ? "yes" : "no, the day is in the past")]
        if !session.courses.isEmpty {
            lines += session.courses.map { "Course JSON: " + $0.json }
        } else if let course = session.simpleCourse {
            lines.append("Entered or edited in the kilog app, which has no sections. The course is made from the "
                         + "distance, pace and note.")
            lines.append("Course JSON: " + course.json)
        } else {
            lines.append("Only a \(session.isGym ? "gym session" : "note") without sections, so there is no course.")
        }
        return lines.joined(separator: "\n")
    }

    private func summary(_ session: Session, on day: Day) -> String {
        var lines = ["\(day.weekdayName) \(day.id)", "idInPlan: \(day.id)"]
        if let type = session.type { lines.append("sessionType: " + type) }
        if !session.isGym {
            lines.append("Distance: " + (session.km.map(Format.km) ?? "not set"))
            lines.append("Pace: " + (session.pace.map(Format.pace) ?? "not set"))
        }
        if !session.note.isEmpty { lines.append("Note: " + session.note) }
        return lines.joined(separator: "\n")
    }

    private func existing(on day: Day) throws -> Session {
        guard let session = try store.sessions()[day] else {
            throw ToolError("kilog has no session on \(day.id). Use queryTrainingSchedule to find it.")
        }
        return session
    }

    // MARK: One Workout

    private func create(_ arguments: Arguments) throws -> String {
        let day = try writableDay(arguments.day("date"))
        let session = try session(arguments)
        if let other = try store.sessions()[day] {
            throw ToolError("kilog has one session per day, and \(day.id) already has one. Nothing was changed. "
                            + "To replace it use updateScheduledWorkout. To have both, use updateTrainingPlan with "
                            + "every workout of the day.\n\n" + summary(other, on: day))
        }
        try store.save([day: session])
        return try result("Added.", [day: session])
    }

    private func update(_ arguments: Arguments) throws -> String {
        let day = try writableDay(arguments.scheduledDay())
        let old = try existing(on: day)
        guard old.courses.count <= 1 else {
            throw ToolError("\(day.id) has \(old.courses.count) workouts, and this would replace them all. Nothing was "
                            + "changed. Use updateTrainingPlan with every workout of the day.")
        }
        var session = try session(arguments)
        // Easy to forget when only the text changes.
        if session.type == nil, old.isGym, session.courses.allSatisfy({ !$0.course.isRun }) { session.type = old.type }
        try store.save([day: session])
        return try result("Replaced.", [day: session])
    }

    private func session(_ arguments: Arguments) throws -> Session {
        let type = try sessionType(arguments.values)
        let entry = try CourseEntry(arguments.values["course"], needsSections: type == nil)
        guard !entry.course.isRest else {
            throw ToolError("A day without a session is a rest day in kilog. Use removeScheduledWorkout to clear one.")
        }
        return try session([entry], totals: try totals(arguments.values), type: type)
    }

    private func session(_ courses: [CourseEntry], totals: Course.Totals?, type: String?) throws -> Session {
        if type != nil, let run = courses.first(where: { $0.course.isRun }) {
            throw ToolError("\"\(run.course.courseName)\" is a run, and a gym session has no distance, so the run wouldn't "
                            + "count. Leave sessionType out for a day with a run and describe the gym work in the text.")
        }
        guard type == nil || totals?.meters == nil && totals?.pace == nil else {
            throw ToolError("A gym session has no totalDistance or averagePace.")
        }
        return Session(courses: courses, totals: totals, type: type)
    }

    private func move(_ arguments: Arguments) throws -> String {
        let day = try arguments.scheduledDay()
        let newDay = try writableDay(arguments.day("newDate"))
        let session = try existing(on: day)
        guard try store.sessions()[newDay] == nil else {
            throw ToolError("\(newDay.id) already has a session. Nothing was changed.")
        }
        try store.save([day: nil, newDay: session])
        return try result("Moved from \(day.id).", [newDay: session])
    }

    private func remove(_ arguments: Arguments) throws -> String {
        let day = try arguments.scheduledDay()
        let session = try existing(on: day)
        try store.save([day: nil])
        return "Removed from kilog:\n" + summary(session, on: day)
    }

    // MARK: Plan

    private func createPlan(_ arguments: Arguments) throws -> String {
        let info = Arguments(values: arguments.values["planInfo"] as? [String: Any] ?? [:])
        let start = try writableDay(info.day("planStartDate"))
        let days = try planDays(arguments, start: start).filter { !$0.value.isEmpty }
        guard !days.isEmpty else { throw ToolError("courseList has no workouts.") }
        for day in days.keys { _ = try writableDay(day) }

        if arguments.values["replaceExisting"] as? Bool != true {
            let taken = try store.sessions().keys.filter { days[$0] != nil }.sorted()
            guard taken.isEmpty else {
                throw ToolError("These days already have a session in kilog: \(list(taken)). Nothing was saved. Ask the "
                                + "user whether to replace them, then send replaceExisting true, or leave those days out.")
            }
        }
        try store.save(days.mapValues { $0 })
        return try result("Added to kilog, days: \(days.count). planId for updateTrainingPlan: \(start.id).", days)
    }

    private func updatePlan(_ arguments: Arguments) throws -> String {
        let info = Arguments(values: arguments.values["planInfo"] as? [String: Any] ?? [:])
        let start = try info.day("planId")
        let days = try planDays(arguments, start: start)
        // As in the COROS MCP, days that can't change any more don't stop the others.
        let skipped = days.keys.filter { $0 < store.today }.sorted()
        let changes = days.filter { $0.key >= store.today }
        for day in changes.keys { _ = try writableDay(day) }
        let cleared = changes.filter(\.value.isEmpty).keys.sorted()

        if !changes.isEmpty { try store.save(changes.mapValues { $0.isEmpty ? nil : $0 }) }
        var text = "Updated days: \(changes.count - cleared.count)."
        if !cleared.isEmpty { text += "\nCleared: \(list(cleared))." }
        if !skipped.isEmpty { text += "\nSkipped, in the past: \(list(skipped))." }
        return try result(text, changes.filter { !$0.value.isEmpty })
    }

    /// The sessions of `courseList` by day. A rest day is an empty session.
    private func planDays(_ arguments: Arguments, start: Day) throws -> [Day: Session] {
        guard let list = arguments.values["courseList"] as? [Any], !list.isEmpty else {
            throw ToolError("courseList must not be empty.")
        }
        var types: [Int: String] = [:], totals: [Int: Course.Totals] = [:]
        for value in arguments.values["dayDetails"] as? [[String: Any]] ?? [] {
            guard let dayNo = (value["dayNo"] as? NSNumber)?.intValue else {
                throw ToolError("Each entry of dayDetails needs a dayNo.")
            }
            totals[dayNo] = try self.totals(value)
            types[dayNo] = try sessionType(value)
        }

        var courses: [Int: [CourseEntry]] = [:]
        for value in list {
            let dayNo = ((value as? [String: Any])?["dayNo"] as? NSNumber)?.intValue
            let entry = try CourseEntry(value, needsSections: dayNo.flatMap { types[$0] } == nil)
            guard let dayNo = entry.course.dayNo, (0..<16 * 7).contains(dayNo) else {
                throw ToolError("\"\(entry.course.courseName)\": dayNo must be from 0 to 111. dayNo 0 is \(start.id).")
            }
            courses[dayNo, default: []].append(entry)
        }

        guard totals.keys.allSatisfy({ courses[$0] != nil }) else {
            throw ToolError("Each dayNo of dayDetails must also be in courseList.")
        }
        return Dictionary(uniqueKeysWithValues: try courses.map {
            (start.adding($0.key), try session($0.value, totals: totals[$0.key], type: types[$0.key]))
        })
    }

    // MARK: Helpers

    private func sessionType(_ values: [String: Any]) throws -> String? {
        guard let value = values["sessionType"], !(value is NSNull) else { return nil }
        guard value as? String == Session.gym else { throw ToolError("sessionType can only be \"gym\", or left out.") }
        return Session.gym
    }

    private func totals(_ values: [String: Any]) throws -> Course.Totals {
        func number(_ name: String, _ range: ClosedRange<Int>, _ unit: String) throws -> Int? {
            guard let value = values[name], !(value is NSNull) else { return nil }
            guard let number = (value as? NSNumber)?.intValue, range.contains(number) else {
                throw ToolError("\(name) must be from \(range.lowerBound) to \(range.upperBound) \(unit).")
            }
            return number
        }
        // 500 km is also the most the app accepts.
        return Course.Totals(meters: try number("totalDistance", 1...500_000, "meters"),
                             pace: try number("averagePace", paceRange, "seconds per km"))
    }

    /// The app's calendar goes a year ahead.
    private func writableDay(_ day: Day) throws -> Day {
        guard (store.today...store.today.adding(365)).contains(day) else {
            throw ToolError("\(day.id) can't be planned: the day must be from today (\(store.today.id)) to a year ahead.")
        }
        return day
    }

    /// What was saved, with what the agent or the user should know about it.
    private func result(_ text: String, _ days: [Day: Session]) throws -> String {
        var lines = [text]
        let races = try store.races()
        for (day, session) in days.sorted(by: { $0.key < $1.key }) {
            lines.append("")
            lines.append(summary(session, on: day))
            if let race = races[day] {
                lines.append("Note for the user: kilog shows the race \"\(race.name)\" on this day instead of the session.")
            }
        }
        if days.values.contains(where: { $0.km == nil && $0.courses.contains { $0.course.isRun } }) {
            lines.append("")
            lines.append("Where the distance is not set, it doesn't follow from the sections, so the run won't count "
                         + "toward the week's planned total. If you can estimate it, update the day with a total distance.")
        }
        return lines.joined(separator: "\n")
    }

    private func list(_ days: [Day]) -> String { days.map(\.id).joined(separator: ", ") }
}

// MARK: - Arguments

struct Arguments {
    let values: [String: Any]

    func optionalDay(_ name: String) throws -> Day? {
        guard let value = values[name], !(value is NSNull) else { return nil }
        // The COROS MCP takes dates as text in some tools and as numbers in others.
        let text = value as? String ?? (value as? NSNumber)?.stringValue ?? ""
        guard let day = Day(text) else { throw ToolError("\(name) must be a real date as yyyyMMdd, for example 20270114.") }
        return day
    }

    func day(_ name: String) throws -> Day {
        guard let day = try optionalDay(name) else { throw ToolError("\(name) is required, as yyyyMMdd.") }
        return day
    }

    /// A session's date and idInPlan. They are the same here, but an id from COROS
    /// must not change a session in kilog.
    func scheduledDay() throws -> Day {
        let day = try day("date")
        guard let id = values["idInPlan"] as? String ?? (values["idInPlan"] as? NSNumber)?.stringValue else {
            throw ToolError("idInPlan is required. Take it from kilog's queryTrainingSchedule.")
        }
        guard id == day.id else {
            throw ToolError("idInPlan \(id) isn't kilog's id for \(day.id). Ids from COROS don't work here; take it from "
                            + "kilog's queryTrainingSchedule.")
        }
        return day
    }
}
