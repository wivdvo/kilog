import Foundation

/// Something the agent can correct. The text is returned to it.
struct ToolError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

// MARK: - Course

/// A workout as the COROS MCP describes it: meters, seconds, and seconds per km.
/// Only what kilog uses is read; the rest is kept as it came, see `CourseEntry`.
struct Course: Codable, Equatable {
    struct Section: Codable, Equatable {
        // 1 warm-up, 2 training, 3 recovery, 4 cool-down.
        var sectionType: Int?
        // 1 distance, 2 time, 3 climb, 4 open.
        var targetType: Int?
        var targetValue: Int?
        // 1 heart rate, 2 pace, 3 effort pace, 4 power.
        var intensityType: Int?
        var intensityValueStart: Int?
        var intensityValueEnd: Int?
        var intervalGroup: Bool?
        var repeats: Int?
        var sets: [Section]?
    }

    static let running = 1, cycling = 2, rest = 4, trailRunning = 5

    var courseName: String
    var courseDescription: String
    var sportType: Int
    var sections: [Section]
    var dayNo: Int?

    var isRest: Bool { sportType == Self.rest }
    var isRun: Bool { sportType == Self.running || sportType == Self.trailRunning }

    /// Checks what would make the session wrong in kilog. COROS checks more.
    /// Only gym work, which COROS has no sections for, can do without them.
    func validate(needsSections: Bool = true) throws {
        func fail(_ text: String) -> ToolError { ToolError("\"\(courseName)\": \(text)") }

        guard !courseName.trimmed.isEmpty else { throw ToolError("courseName must not be empty.") }
        guard !courseDescription.trimmed.isEmpty else { throw fail("courseDescription must not be empty.") }
        guard isRun || isRest || sportType == Self.cycling else {
            throw fail("sportType must be 1 (running), 2 (cycling), 4 (rest) or 5 (trail running).")
        }
        if isRest {
            guard sections.isEmpty else { throw fail("A rest course must have no sections.") }
            return
        }
        guard !needsSections || !sections.isEmpty else { throw fail("sections must not be empty.") }

        func check(_ section: Section) throws {
            guard let type = section.targetType, (1...4).contains(type) else {
                throw fail("Every plain section needs a targetType from 1 to 4.")
            }
            guard type == 4 || (section.targetValue ?? 0) > 0 else {
                throw fail("targetType \(type) needs a positive targetValue.")
            }
            if section.intensityType == 2, section.intensityValueStart != nil || section.intensityValueEnd != nil {
                guard let start = section.intensityValueStart, let end = section.intensityValueEnd,
                      paceRange.contains(start), paceRange.contains(end) else {
                    throw fail("A pace range needs intensityValueStart and intensityValueEnd, "
                               + "each from 120 to 1499 seconds per km.")
                }
            }
        }
        for section in sections {
            guard section.intervalGroup == true else { try check(section); continue }
            guard let repeats = section.repeats, (1...20).contains(repeats) else {
                throw fail("An interval group needs repeats from 1 to 20.")
            }
            guard let sets = section.sets, !sets.isEmpty, !sets.contains(where: { $0.intervalGroup == true }) else {
                throw fail("An interval group needs sets, without groups in them.")
            }
            try sets.forEach(check)
        }
    }

    // MARK: Totals

    struct Totals: Equatable {
        var meters: Int?
        var pace: Int?
    }

    /// The distance and average pace of the whole workout, each only if every
    /// section says enough: kilog compares them with the run, so half a workout's
    /// distance would make a good run look far off.
    var totals: Totals {
        var meters: Double? = 0, seconds: Double? = 0
        for section in sections {
            let times = section.intervalGroup == true ? section.repeats ?? 1 : 1
            for part in section.intervalGroup == true ? section.sets ?? [] : [section] {
                let length = part.length
                meters = meters.flatMap { sum in length.meters.map { sum + $0 * Double(times) } }
                seconds = seconds.flatMap { sum in length.seconds.map { sum + $0 * Double(times) } }
            }
        }
        guard let meters, meters > 0 else { return Totals() }
        return Totals(meters: Int(meters.rounded()), pace: seconds.map { Int(($0 / meters * 1000).rounded()) })
    }
}

let paceRange = 120...1499

private extension Course.Section {
    /// The middle of a pace range in seconds per km. Zones and percentages depend on
    /// the athlete's thresholds, which kilog doesn't know.
    var pace: Double? {
        guard intensityType == 2, let start = intensityValueStart, let end = intensityValueEnd else { return nil }
        return Double(start + end) / 2
    }

    var length: (meters: Double?, seconds: Double?) {
        let value = targetValue.map(Double.init)
        switch targetType {
        case 1: return (value, value.flatMap { value in pace.map { value / 1000 * $0 } })
        case 2: return (value.flatMap { value in pace.map { value / $0 * 1000 } }, value)
        default: return (nil, nil)
        }
    }
}

// MARK: - Course Entry

/// A course together with the JSON it came in, so that reading it back gives
/// exactly what was sent, also the fields kilog doesn't know.
struct CourseEntry: Equatable {
    let course: Course
    let json: String

    init(_ value: Any?, needsSections: Bool = true) throws {
        guard var object = value as? [String: Any] else { throw ToolError("course must be an object.") }
        do {
            course = try JSONDecoder().decode(Course.self, from: JSONSerialization.data(withJSONObject: object))
        } catch {
            throw ToolError("The course can't be read. It needs courseName, courseDescription, sportType and sections, "
                            + "with whole numbers in meters and seconds.")
        }
        try course.validate(needsSections: needsSections)
        // The day belongs to the plan, not to the workout.
        object["dayNo"] = nil
        json = try JSONText.string(object)
    }

    init(course: Course) throws {
        try self.init(JSONSerialization.jsonObject(with: JSONEncoder().encode(course)))
    }

    /// Entries as saved: one JSON array.
    static func text(_ entries: [CourseEntry]) -> String { "[" + entries.map(\.json).joined(separator: ",") + "]" }

    static func entries(_ text: String) -> [CourseEntry]? {
        guard let list = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any] else { return nil }
        return try? list.map { try CourseEntry($0, needsSections: false) }
    }
}

enum JSONText {
    static func string(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
