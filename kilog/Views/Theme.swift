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
    /// For what is at the top of a page with a list, as the header of a section without
    /// rows: a list cuts off a row's content at the rounded corners of the section.
    func pageHeader() -> some View {
        // As tall as a row at least, so that a title alone keeps its distance to the next section.
        frame(minHeight: 52, alignment: .top)
            // Instead of the style of a section header.
            .font(.body)
            .foregroundStyle(.primary)
            .listRowInsets(EdgeInsets())
    }
}

/// A pill in the style of the cards, as wide as the space it gets.
struct PillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(PillLabelStyle())
            .fontWeight(.medium)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(CardFill(), in: .capsule)
            .contentShape(.capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }

    /// Looks the same inside a list, which would spread icon and title apart.
    private struct PillLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 8) {
                configuration.icon.foregroundStyle(.tint)
                configuration.title
            }
        }
    }
}
