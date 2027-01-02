import Foundation

// MARK: - Key-Value Store

/// The part of `NSUbiquitousKeyValueStore` that is used, so tests can do without iCloud.
protocol KeyValueStore: AnyObject {
    /// Everything kilog syncs. Empty until iCloud has delivered it to this Mac.
    var contents: [String: Any] { get }
    func set(_ value: [String: Any], forKey key: String)
    func synchronize()
}

// MARK: - Session

/// One day in kilog's plan.
struct Session: Equatable {
    var km: Double?
    var pace: Int?
    var note = ""
    /// `gym`, or nil for anything else. A type this version doesn't know is kept.
    var type: String?
    /// What the session was made from. Gone once it is edited in the app, which
    /// saves only the distance, pace and note.
    var courses: [CourseEntry] = []

    static let gym = "gym"
    var isGym: Bool { type == Self.gym }

    var isEmpty: Bool { km == nil && pace == nil && note.isEmpty }

    /// All workouts of a day, since kilog has one session per day.
    init(courses: [CourseEntry], totals: Course.Totals? = nil, type: String? = nil) {
        let training = courses.filter { !$0.course.isRest }
        let runs = training.filter { $0.course.isRun }.map(\.course.totals)
        var known = Course.Totals()
        // kilog also compares all runs of a day together with the session.
        if !runs.isEmpty, runs.allSatisfy({ $0.meters != nil }) {
            let meters = runs.reduce(0) { $0 + $1.meters! }
            known.meters = meters
            if runs.allSatisfy({ $0.pace != nil }) {
                let seconds = runs.reduce(0.0) { $0 + Double($1.meters!) * Double($1.pace!) }
                known.pace = Int((seconds / Double(meters)).rounded())
            }
        }
        km = (totals?.meters ?? known.meters).map { (Double($0) / 10).rounded() / 100 }
        pace = totals?.pace ?? known.pace
        note = training.map { entry in
            let name = entry.course.courseName.trimmed, text = entry.course.courseDescription.trimmed
            return name == text ? name : name + "\n" + text
        }.joined(separator: "\n\n")
        self.courses = training
        self.type = type
    }

    /// The keys are the ones of `PlannedSession` in the app, which ignores "courses".
    init(stored: [String: Any]) {
        type = stored["type"] as? String
        // As in the app: a gym day has neither, whatever is stored.
        km = type == Self.gym ? nil : (stored["km"] as? NSNumber)?.doubleValue
        pace = type == Self.gym ? nil : (stored["pace"] as? NSNumber)?.intValue
        note = stored["note"] as? String ?? ""
        courses = (stored["courses"] as? String).flatMap(CourseEntry.entries) ?? []
    }

    var stored: [String: Any] {
        var stored: [String: Any] = [:]
        stored["km"] = km
        stored["pace"] = pace
        if !note.isEmpty { stored["note"] = note }
        stored["type"] = type
        if !courses.isEmpty { stored["courses"] = CourseEntry.text(courses) }
        return stored
    }

    /// A simple workout for a session typed in the app. Nil for only a note, which
    /// has nothing a watch could follow.
    var simpleCourse: CourseEntry? {
        guard km != nil || pace != nil else { return nil }
        let lines = note.split(separator: "\n", maxSplits: 1).map { String($0).trimmed }
        let target = [km.map { Format.km($0) }, pace.map { Format.pace($0) }].compactMap { $0 }.joined(separator: " at ")
        let name = lines.first.flatMap { $0.isEmpty ? nil : String($0.prefix(100)) } ?? target
        var section = Course.Section(sectionType: 2, targetType: km == nil ? 4 : 1, targetValue: km.map { Int(($0 * 1000).rounded()) })
        if let pace {
            section.intensityType = 2
            section.intensityValueStart = pace
            section.intensityValueEnd = pace
        }
        let text = note.trimmed.isEmpty ? target : note.trimmed
        return try? CourseEntry(course: Course(courseName: name, courseDescription: text,
                                               sportType: Course.running, sections: [section]))
    }
}

// MARK: - Race

/// A race from kilog's Races tab, shown on its day instead of a session.
struct PlannedRace: Decodable, Equatable {
    let name: String
    let date: Date
    let distanceKm: Double?
}

// MARK: - Plan Store

/// Reads and writes kilog's planned sessions, in the format of `TrainingPlanManager`.
final class PlanStore {
    static let sessionsKey = "plannedSessions_v1"
    private let store: KeyValueStore
    private let now: () -> Date

    init(store: KeyValueStore, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
    }

    var today: Day { Day(now()) }

    /// Fails while nothing has arrived: an empty plan can't be told from a missing
    /// one then, and writing would start from the wrong state.
    private func contents() throws -> [String: Any] {
        store.synchronize()
        let contents = store.contents
        guard !contents.isEmpty else {
            throw ToolError("iCloud hasn't delivered kilog's data to this Mac yet, so nothing was read or changed. "
                            + "The Mac and the iPhone need the same Apple Account with iCloud on. "
                            + "Open kilog on the iPhone once and try again in a minute.")
        }
        return contents
    }

    func sessions() throws -> [Day: Session] {
        var sessions: [Day: Session] = [:]
        for (key, value) in try contents()[Self.sessionsKey] as? [String: Any] ?? [:] {
            guard let day = Day(key: key), let stored = value as? [String: Any] else { continue }
            let session = Session(stored: stored)
            if !session.isEmpty { sessions[day] = session }
        }
        return sessions
    }

    func races() throws -> [Day: PlannedRace] {
        guard let data = try contents()["races_v1"] as? Data,
              let races = try? JSONDecoder().decode([PlannedRace].self, from: data) else { return [:] }
        return Dictionary(races.map { (Day($0.date), $0) }) { first, _ in first }
    }

    /// Nil removes a day. It stays as an empty dictionary, because the app combines
    /// the days of all devices and would otherwise bring it back.
    func save(_ changes: [Day: Session?]) throws {
        var stored = try contents()[Self.sessionsKey] as? [String: Any] ?? [:]
        for (day, session) in changes { stored[day.key] = session?.stored ?? [String: Any]() }

        // iCloud holds 1 MB for the whole app. Old workouts keep what the app shows.
        let old = today.adding(-30)
        for (key, value) in stored {
            guard let day = Day(key: key), day < old, var session = value as? [String: Any],
                  session.removeValue(forKey: "courses") != nil else { continue }
            stored[key] = session
        }
        store.set(stored, forKey: Self.sessionsKey)
        store.synchronize()
    }
}
