//
//  Theme.swift
//  kilog
//
//  Styles shared by the screens, next to the cards in GlowCard.swift.
//

import SwiftUI

extension Color {
    /// The glow around every card: the app's green (#669D34) at full brightness,
    /// because the green itself turns murky on black. One color for all cards, so
    /// that neighboring glows never mix into another hue.
    static let cardGlow = Color(hex: 0xA6FF54)
}

extension View {
    /// An inset panel inside a card (selection details, summaries).
    func insetPanel() -> some View {
        background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 8))
    }
}
