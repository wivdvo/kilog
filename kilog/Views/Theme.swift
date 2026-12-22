//
//  Theme.swift
//  kilog
//
//  Styles shared by the screens, next to the cards in GlowCard.swift.
//

import SwiftUI

extension View {
    /// An inset panel inside a card (selection details, summaries).
    func insetPanel() -> some View {
        background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 8))
    }
}
