import Foundation

/// A calendar day, without a time or time zone.
struct Day: Hashable, Comparable {
    private let start: Date

    // Days are counted in UTC, so that a change to summer time can't shift them.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private init(start: Date) { self.start = start }

    /// The day it is at `date` on this Mac.
    init(_ date: Date, in timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        start = Self.utc.date(from: calendar.dateComponents([.year, .month, .day], from: date))!
    }

    /// "20270114", as in the COROS MCP.
    init?(_ text: String) {
        guard text.count == 8, text.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(text) else { return nil }
        self.init(year: number / 10000, month: number / 100 % 100, day: number % 100)
    }

    /// "2027-01-14", as kilog saves it.
    init?(key: String) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    private init?(year: Int, month: Int, day: Int) {
        let parts = DateComponents(year: year, month: month, day: day)
        guard let date = Self.utc.date(from: parts),
              Self.utc.dateComponents([.year, .month, .day], from: date) == parts else { return nil }
        start = date
    }

    private func text(_ format: String) -> String {
        let parts = Self.utc.dateComponents([.year, .month, .day], from: start)
        return String(format: format, parts.year!, parts.month!, parts.day!)
    }

    var id: String { text("%04d%02d%02d") }
    var key: String { text("%04d-%02d-%02d") }

    /// 0 is Monday.
    var weekday: Int { (Self.utc.component(.weekday, from: start) + 5) % 7 }
    var weekdayName: String { ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][weekday] }

    func adding(_ days: Int) -> Day { Day(start: Self.utc.date(byAdding: .day, value: days, to: start)!) }

    static func < (lhs: Day, rhs: Day) -> Bool { lhs.start < rhs.start }
}

enum Format {
    static func km(_ km: Double) -> String { String(format: "%g km", (km * 100).rounded() / 100) }
    static func pace(_ pace: Int) -> String { String(format: "%d:%02d /km", pace / 60, pace % 60) }
}
