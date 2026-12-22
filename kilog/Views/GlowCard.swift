//
//  GlowCard.swift
//
//  Card and background style after the redesigned Apple Health app (iOS 27.3).
//  The same file is used in AlarmSync, kilog and dustin-map; keep the copies equal.
//
//  Apple hasn't published how Health does this. The values are measured from
//  Health screenshots in light and dark mode: a flat base color, and behind each
//  card a copy of its shape in the card's color at 25 %, blurred by 50 pt. That
//  model reproduces the pixels around the cards to within about one step of 255.
//
//  Cards are content, so they don't use Liquid Glass. Glass stays on the bars and
//  on controls that float above the content (HIG, Materials).
//

import SwiftUI

/// The flat color behind every screen.
struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        (colorScheme == .dark ? Color.black : Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255))
            .ignoresSafeArea()
    }
}

/// Neutral card surface that lets a little of the glow behind it through.
nonisolated struct CardFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        let isDark = environment.colorScheme == .dark
        let opacity = environment.accessibilityReduceTransparency ? 1 : (isDark ? 0.88 : 0.83)
        return Color(white: isDark ? 0.137 : 1).opacity(opacity)
    }
}

/// The slightly brighter rim of a card.
nonisolated private struct CardEdge: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        if environment.colorSchemeContrast == .increased { return .primary.opacity(0.4) }
        return .white.opacity(environment.colorScheme == .dark ? 0.035 : 0.5)
    }
}

/// The light a card casts on the background. Size it like the card.
struct CardGlow: View {
    static let cornerRadius: CGFloat = 24

    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: Self.cornerRadius)
            .fill(color.opacity(0.25))
            .blur(radius: 50)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

nonisolated private struct GlowSource {
    let color: Color
    let bounds: Anchor<CGRect>
}

nonisolated private struct GlowSourcesKey: PreferenceKey {
    static let defaultValue: [GlowSource] = []

    static func reduce(value: inout [GlowSource], nextValue: () -> [GlowSource]) {
        value += nextValue()
    }
}

extension View {
    func appBackground() -> some View {
        background { AppBackground() }
    }

    /// Puts the view on a card whose `color` bleeds into the background around it.
    /// Needs `cardGlows()` on the container that holds the cards.
    func glowCard(_ color: Color) -> some View {
        background {
            RoundedRectangle(cornerRadius: CardGlow.cornerRadius)
                .fill(CardFill())
                .strokeBorder(CardEdge(), lineWidth: 1)
        }
        .anchorPreference(key: GlowSourcesKey.self, value: .bounds) {
            [GlowSource(color: color, bounds: $0)]
        }
    }

    /// Draws the glow of every `glowCard` inside, below all of the cards, so that a
    /// glow never lands on a neighboring card. Apply it to the content of a scroll
    /// view: the glows then scroll with their cards.
    func cardGlows() -> some View {
        backgroundPreferenceValue(GlowSourcesKey.self) { sources in
            GeometryReader { proxy in
                ForEach(sources.indices, id: \.self) { index in
                    let frame = proxy[sources[index].bounds]
                    CardGlow(color: sources[index].color)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }
}
