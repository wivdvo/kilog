//
//  NumberField.swift
//  kilog
//

import SwiftUI

// MARK: - Number Field

/// A reusable numeric input field, implemented the same way as the goal fields
/// in `WeeklyGoalsView`: a plain `numberPad` `TextField` with a local `String`
/// buffer and no keyboard toolbar.
///
/// Two things keep it fast and glitch-free:
/// - It keeps its own private `String` buffer, so typing only invalidates this
///   small view — never the parent list. The parsed value is written back to
///   the caller's binding once, when editing ends (not per keystroke).
/// - It deliberately has **no** `.toolbar(placement: .keyboard)`. That modifier
///   is what caused the input lag and the "Done button only shows on the second
///   focus" bug. The number pad has no return key, so the screen that uses the
///   field shows a Done button in its navigation bar while the field is focused.
struct NumberField: View {
    /// Placeholder shown when the field is empty (e.g. "None").
    let placeholder: String
    /// The committed value. `nil` means empty / unset.
    @Binding var value: Double?
    /// Called after a new value is committed (focus lost), for side effects
    /// such as persistence or recalculation. Not called on every keystroke.
    var onCommit: (() -> Void)? = nil

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .insetPanel()
            .focused($isFocused)
            .onAppear { text = Self.string(from: value) }
            .onChange(of: value) { _, newValue in
                // Reflect external changes only while not actively editing, so
                // we never fight the user's typing.
                if !isFocused { text = Self.string(from: newValue) }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { commit() }
            }
            .onDisappear { commit() }
    }

    // MARK: Commit

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parsed = Double(trimmed)
        let newValue: Double? = (parsed.map { $0 > 0 } == true) ? parsed : nil

        // Normalize the displayed text to the canonical form of the value.
        text = Self.string(from: newValue)

        guard newValue != value else { return }
        value = newValue
        onCommit?()
    }

    private static func string(from value: Double?) -> String {
        guard let value else { return "" }
        return String(format: "%.0f", value)
    }
}
