//
//  PaceCalculator.swift
//  kilog
//

import Foundation

/// The arithmetic behind the pace calculator screen, separate from the view so
/// it can be tested.
enum PaceCalculator {
    /// Parses a distance typed on the decimal pad, which shows a comma or a
    /// point depending on the region. Nil unless it is a positive number.
    static func distance(from text: String) -> Double? {
        let normalized = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard let km = Double(normalized), km.isFinite, km > 0 else { return nil }
        return km
    }

    /// Adds up the fields without a limit on minutes or seconds, so 90 minutes
    /// is 1:30:00. Empty fields count as 0.
    static func seconds(hours: String = "", minutes: String, seconds: String) -> Double {
        Double(Int(hours) ?? 0) * 3600 + Double(Int(minutes) ?? 0) * 60 + Double(Int(seconds) ?? 0)
    }

    /// "m:ss", or "h:mm:ss" from one hour up, rounded to the nearest second.
    static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, (total % 3600) / 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}
