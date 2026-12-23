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

/// The large title at the top of a page. It is part of the content and scrolls with it.
struct PageTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.largeTitle)
            .bold()
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Shows rows of a list without the list's own card, for what is at the top of a page.
    func pageHeaderRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
    }
}

/// A pill in the style of the cards, as wide as the space it gets.
struct PillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(CardFill(), in: .capsule)
            .contentShape(.capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }
}
