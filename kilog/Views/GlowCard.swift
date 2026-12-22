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
//  Two deliberate differences: these apps have one accent color, so every card
//  glows in it (mixing in other hues gave muddy gaps), and overlapping glows don't
//  add up, so the gap between two cards is as bright as the side of one card.
//
//  Cards are content, so they don't use Liquid Glass. Glass stays on the bars and
//  on controls that float above the content (HIG, Materials).
//

import SwiftUI

/// The flat color behind every screen.
nonisolated private struct BaseColor: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .dark ? .black : Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255)
    }
}

struct AppBackground: View {
    var body: some View {
        Rectangle().fill(BaseColor()).ignoresSafeArea()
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
    static let blurRadius: CGFloat = 50
    static let opacity = 0.25
    /// The apps' green (#669D34) at full brightness; the green itself turns murky on black.
    static let color = Color(red: 166 / 255, green: 255 / 255, blue: 84 / 255)

    var body: some View {
        RoundedRectangle(cornerRadius: Self.cornerRadius)
            .fill(Self.color.opacity(Self.opacity))
            .blur(radius: Self.blurRadius)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The glows of several cards, limited to the brightness one card has at its edge.
/// Halfway through a blurred edge half of the color is left, so that is the limit.
private struct CardGlows: View {
    let frames: [CGRect]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            // Blending needs an opaque backdrop as large as the glows reach.
            backdrop
            ForEach(frames.indices, id: \.self) { index in
                CardGlow()
                    .frame(width: frames[index].width, height: frames[index].height)
                    .position(x: frames[index].midX, y: frames[index].midY)
            }
            ZStack {
                backdrop
                Rectangle().fill(CardGlow.color.opacity(CardGlow.opacity / 2)).padding(-reach)
            }
            .compositingGroup()
            .blendMode(colorScheme == .dark ? .darken : .lighten)
        }
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var reach: CGFloat { CardGlow.blurRadius * 3 }

    private var backdrop: some View {
        Rectangle().fill(BaseColor()).padding(-reach)
    }
}

nonisolated private struct CardBoundsKey: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value += nextValue()
    }
}

extension View {
    func appBackground() -> some View {
        background { AppBackground() }
    }

    /// Puts the view on a card whose glow bleeds into the background around it.
    /// Needs `cardGlows()` on the container that holds the cards.
    func glowCard() -> some View {
        background {
            RoundedRectangle(cornerRadius: CardGlow.cornerRadius)
                .fill(CardFill())
                .strokeBorder(CardEdge(), lineWidth: 1)
        }
        .anchorPreference(key: CardBoundsKey.self, value: .bounds) { [$0] }
    }

    /// Draws the glow of every `glowCard` inside, below all of the cards, so that a
    /// glow never lands on a neighboring card. Apply it to the content of a scroll
    /// view: the glows then scroll with their cards.
    func cardGlows() -> some View {
        backgroundPreferenceValue(CardBoundsKey.self) { bounds in
            GeometryReader { proxy in
                CardGlows(frames: bounds.map { proxy[$0] })
            }
        }
    }
}
