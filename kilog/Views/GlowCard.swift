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
//  Three deliberate differences: the glow is weaker, because these colors are lighter
//  than Health's. The apps have one accent color, so every card glows in it. And overlapping
//  glows don't add up, so the gap between two cards is as bright as the side of one.
//
//  Another color is a signal, such as a warning or a trail grade. Red or orange over
//  green turns olive, so a signal's glow replaces the green around its card instead
//  of mixing with it.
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
    var color = CardGlow.accent
    var opacity = CardGlow.accentOpacity

    static let cornerRadius: CGFloat = 24
    static let blurRadius: CGFloat = 50
    /// Two thirds of Health's 25 %: green is a much lighter color than Health's blue and
    /// red, so the full strength looks too bright.
    static let accentOpacity = 0.25 * 2 / 3
    /// Signals stay a little stronger, so that red and violet can be told apart.
    static let signalOpacity = 0.18
    /// The apps' green (#669D34) at full brightness; the green itself turns murky on black.
    static let accent = Color(red: 166 / 255, green: 255 / 255, blue: 84 / 255)

    var body: some View {
        RoundedRectangle(cornerRadius: Self.cornerRadius)
            .fill(color.opacity(opacity))
            .blur(radius: Self.blurRadius)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The glows of several cards.
private struct CardGlows: View {
    struct Source {
        let frame: CGRect
        let signal: Color?
    }

    let sources: [Source]
    @Environment(\.self) private var environment

    var body: some View {
        ZStack {
            accentGlows
            // All clearings first, so that one signal never clears another's glow.
            ForEach(sources.indices, id: \.self) { index in
                if sources[index].signal != nil {
                    RoundedRectangle(cornerRadius: CardGlow.cornerRadius)
                        .fill(BaseColor())
                        .blur(radius: 20)
                        .placed(in: clearing(around: sources[index].frame))
                }
            }
            ForEach(sources.indices, id: \.self) { index in
                if let signal = sources[index].signal {
                    CardGlow(color: fullBrightness(signal), opacity: CardGlow.signalOpacity).placed(in: sources[index].frame)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Limited to the brightness one card has at its edge. Halfway through a blurred
    /// edge half of the color is left, so that is the limit.
    private var accentGlows: some View {
        ZStack {
            // Blending needs an opaque backdrop as large as the glows reach.
            backdrop
            ForEach(sources.indices, id: \.self) { index in
                if sources[index].signal == nil {
                    CardGlow().placed(in: sources[index].frame)
                }
            }
            ZStack {
                backdrop
                Rectangle().fill(CardGlow.accent.opacity(CardGlow.accentOpacity / 2)).padding(-reach)
            }
            .compositingGroup()
            .blendMode(environment.colorScheme == .dark ? .darken : .lighten)
        }
        .compositingGroup()
    }

    /// Where a signal clears the other glows: a little past the next card above and
    /// below, so that two colors never meet in the open gap between them.
    private func clearing(around frame: CGRect) -> CGRect {
        let above = sources.map { frame.minY - $0.frame.maxY }.filter { $0 >= 0 }.min() ?? 0
        let below = sources.map { $0.frame.minY - frame.maxY }.filter { $0 >= 0 }.min() ?? 0
        let top = max(40, above + 24), bottom = max(40, below + 24)
        return CGRect(x: frame.minX - 40, y: frame.minY - top,
                      width: frame.width + 80, height: top + frame.height + bottom)
    }

    /// Dark colors turn murky on black. A black grade has no hue to brighten: its card
    /// stays without a glow.
    private func fullBrightness(_ color: Color) -> Color {
        let c = color.resolve(in: environment)
        let brightest = max(c.red, c.green, c.blue)
        guard brightest > 0.2 else { return .clear }
        return Color(red: Double(c.red / brightest), green: Double(c.green / brightest), blue: Double(c.blue / brightest))
    }

    private var reach: CGFloat { CardGlow.blurRadius * 3 }

    private var backdrop: some View {
        Rectangle().fill(BaseColor()).padding(-reach)
    }
}

private extension View {
    func placed(in frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}

nonisolated private struct CardAnchor {
    let bounds: Anchor<CGRect>
    let signal: Color?
}

nonisolated private struct CardAnchorsKey: PreferenceKey {
    static let defaultValue: [CardAnchor] = []

    static func reduce(value: inout [CardAnchor], nextValue: () -> [CardAnchor]) {
        value += nextValue()
    }
}

extension View {
    func appBackground() -> some View {
        background { AppBackground() }
    }

    /// Puts the view on a card whose glow bleeds into the background around it.
    /// Needs `cardGlows()` on the container that holds the cards. Pass a `signal` color
    /// only where the color tells something, such as a warning or a trail grade.
    func glowCard(signal: Color? = nil) -> some View {
        background {
            RoundedRectangle(cornerRadius: CardGlow.cornerRadius)
                .fill(CardFill())
                .strokeBorder(CardEdge(), lineWidth: 1)
        }
        .anchorPreference(key: CardAnchorsKey.self, value: .bounds) { [CardAnchor(bounds: $0, signal: signal)] }
    }

    /// Draws the glow of every `glowCard` inside, below all of the cards, so that a
    /// glow never lands on a neighboring card. Apply it to the content of a scroll
    /// view: the glows then scroll with their cards.
    func cardGlows() -> some View {
        backgroundPreferenceValue(CardAnchorsKey.self) { cards in
            GeometryReader { proxy in
                CardGlows(sources: cards.map { .init(frame: proxy[$0.bounds], signal: $0.signal) })
                    // A scroll view's refresh spinner sits right above the content, behind
                    // this layer. Fade out at the top edge so nothing covers it.
                    .mask {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                .frame(height: 40)
                            Color.black
                        }
                        .padding([.horizontal, .bottom], -CardGlow.blurRadius * 3)
                    }
            }
        }
    }
}
