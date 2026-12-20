//
//  Theme.swift
//  kilog
//
//  Shared backdrop and card styles: a gray-to-black gradient behind every
//  screen, with Liquid Glass cards floating on top.
//

import SwiftUI

/// Full-screen backdrop for every screen. Starts at the launch screen's gray
/// so the first frame matches, then fades to black toward the bottom.
struct AppBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(white: 0.12), .black], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

extension Color {
    /// Translucent fill for list rows and panels inside cards, so the gradient
    /// shows through instead of a flat gray.
    static let cardFill = Color.white.opacity(0.08)
}

extension View {
    func appBackground() -> some View {
        background { AppBackground() }
    }

    /// A padded Liquid Glass card, used for the top-level blocks on a screen.
    func glassCard() -> some View {
        padding()
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    /// An inset panel inside a glass card (selection details, summaries).
    func insetPanel() -> some View {
        background(Color.cardFill, in: .rect(cornerRadius: 8))
    }
}
