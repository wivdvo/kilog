//
//  ActivityMode.swift
//  kilog
//
//  Also compiled into the widget.
//

/// The kind of activity the overview is currently showing. Running and cycling
/// have independent data and day-type assignments.
nonisolated enum ActivityMode: String, CaseIterable, Sendable {
    case run
    case bike

    var displayName: String {
        switch self {
        case .run:  return "Run"
        case .bike: return "Bike"
        }
    }
}
