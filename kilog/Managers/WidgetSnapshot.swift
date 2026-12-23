//
//  WidgetSnapshot.swift
//  kilog
//
//  Also compiled into the widget.
//

import Foundation

/// Everything the Home Screen widget shows. The app calculates it and saves it
/// for the widget, which can't read Health data while the iPhone is locked and
/// has no access to the app's goals.
nonisolated struct WidgetSnapshot: Codable, Equatable {
    struct Week: Codable, Equatable {
        let start: Date
        let end: Date
        let distanceInKm: Double
        let goal: Double?
        /// The goal that counts for the streak: the default one, if the user chose that.
        let streakGoal: Double?
        let streak: Int
    }

    /// When the distances were read from Health.
    let updated: Date
    /// This week and the next, so the widget can start a new week by itself.
    /// Nil for an activity that is turned off.
    let run: [Week]?
    let bike: [Week]?

    /// The activity to show: the other one if the chosen one is turned off.
    func shownActivity(for chosen: ActivityMode) -> ActivityMode {
        switch chosen {
        case .run: run == nil && bike != nil ? .bike : .run
        case .bike: bike == nil && run != nil ? .run : .bike
        }
    }

    /// The week containing `date`, or nil once the known weeks are over.
    func week(at date: Date, for activity: ActivityMode) -> Week? {
        (activity == .bike ? bike : run)?.first { $0.start <= date && date < $0.end }
    }

    /// Whether to say how old the distance is: after two days, or as soon as a
    /// new week has started without an update.
    func isOld(at date: Date, in week: Week) -> Bool {
        updated < week.start || date >= oldDate
    }

    private var oldDate: Date { updated.addingTimeInterval(2 * 86_400) }

    /// The moments after `date` at which the widget looks different.
    func changes(after date: Date) -> [Date] {
        let weekEnds = (run ?? bike ?? []).map(\.end)
        return (weekEnds + [oldDate]).filter { $0 > date }.sorted()
    }

    // MARK: Storage

    static let widgetKind = "WeekWidget"

    /// A file in the container that the app and the widget share.
    private static var sharedFile: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: "group.com.willemvandervorst.kilog")?
            .appending(path: "widget.json")
    }

    static func load(from file: URL? = sharedFile) -> WidgetSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to file: URL? = sharedFile) throws {
        guard var file else { return }
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        // Keeps distances from Health out of iCloud backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }
}
