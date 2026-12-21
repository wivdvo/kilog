//
//  StreakTree.swift
//  kilog
//
//  The goal streak drawn as a tree: bare wood for the first 20 weeks, then
//  buds, leaves, flowers and apples, complete at 52. Everything of one kind
//  grows across the whole tree at the same speed.
//

import SwiftUI

// MARK: - Growth

/// How far each part of the tree has grown, from 0 to 1. Weeks can be
/// fractional, so the same values drive the animation between two streaks.
struct TreeGrowth {
    static let completeWeek = 52.0

    let weeks: Double
    /// Overall size and limb thickness, relative to the full tree.
    let size: Double
    let thickness: Double
    let sprout: Double
    let buds: Double
    let leaves: Double
    let flowers: Double
    let fruit: Double

    init(weeks: Double) {
        self.weeks = weeks
        let wood = Self.progress(weeks, from: 0, to: 20)
        size = 0.4 + 0.6 * (1 - pow(1 - wood, 3))
        thickness = 0.4 + 0.6 * wood
        sprout = min(Self.progress(weeks, from: 0, to: 1), 1 - Self.progress(weeks, from: 4, to: 6))
        buds = Self.progress(weeks, from: 20, to: 26)
        leaves = Self.progress(weeks, from: 26, to: 38)
        flowers = Self.progress(weeks, from: 38, to: 45)
        fruit = Self.progress(weeks, from: 45, to: Self.completeWeek)
    }

    func length(of limb: StreakTree.Limb) -> Double {
        Self.progress(weeks, from: limb.firstWeek - 1, to: limb.firstWeek - 1 + limb.growthWeeks)
    }

    /// Buds give way to the first leaves, and petals to the first apples.
    var budSize: Double { 1 - Self.progress(weeks, from: 26, to: 30) }
    var petalSize: Double { 1 - Self.progress(weeks, from: 45, to: 49) }

    static func progress(_ value: Double, from start: Double, to end: Double) -> Double {
        min(1, max(0, (value - start) / (end - start)))
    }
}

// MARK: - Shape

/// The fixed shape of the full-grown tree, in the coordinates it was traced in.
enum StreakTree {
    static let base = CGPoint(x: 395, y: 820)
    /// Space the full tree needs around `base`.
    static let height = 690.0
    static let leftExtent = 395.0
    static let rightExtent = 385.0

    struct Limb {
        let firstWeek: Double
        let growthWeeks: Double
        let baseWidth: Double
        let tipWidth: Double
        /// Smoothed centre line from base to tip.
        let points: [CGPoint]

        init(_ firstWeek: Double, _ growthWeeks: Double, _ baseWidth: Double, _ tipWidth: Double, _ traced: [(Double, Double)]) {
            self.firstWeek = firstWeek
            self.growthWeeks = growthWeeks
            self.baseWidth = baseWidth
            self.tipWidth = tipWidth
            points = StreakTree.smooth(traced.map { CGPoint(x: $0.0, y: $0.1) })
        }

        func point(at fraction: Double) -> CGPoint {
            let position = min(1, max(0, fraction)) * Double(points.count - 1)
            let index = min(points.count - 2, Int(position))
            return points[index].mixed(with: points[index + 1], by: position - Double(index))
        }
    }

    struct Leaf {
        let bud: CGPoint
        let place: CGPoint
        let angle: Double
        let length: Double
        let fallDelay: Double
        let shade: Int
        let isInFront: Bool
    }

    static let trunk = Limb(1, 4, 74, 33, [(395, 820), (398, 720), (397, 610), (396, 500)])

    static let branches = [
        Limb(4, 4, 33, 6, [(396, 506), (389, 445), (368, 388), (346, 332), (322, 303), (275, 276), (205, 240)]),
        Limb(5, 4, 32, 7, [(396, 622), (352, 606), (290, 585), (232, 564), (196, 535), (152, 510)]),
        Limb(6, 4, 36, 6, [(398, 592), (455, 564), (520, 530), (590, 484), (622, 470), (670, 459)]),
        Limb(7, 4, 40, 5, [(396, 520), (355, 482), (280, 438), (190, 404), (150, 388), (88, 353)]),
        Limb(8, 4, 34, 7, [(398, 500), (412, 452), (455, 415), (520, 382), (590, 346), (655, 320)]),
        Limb(9, 4, 24, 6, [(374, 404), (388, 376), (440, 344), (500, 308), (540, 275)]),
        Limb(10, 3, 28, 6, [(404, 742), (425, 700), (450, 668), (487, 640)]),
        Limb(11, 2, 20, 7, [(250, 570), (215, 567), (162, 576)]),
        Limb(12, 2, 17, 6, [(590, 484), (610, 462), (627, 430)]),
        Limb(13, 2, 17, 6, [(205, 408), (150, 403), (92, 410)]),
        Limb(14, 2, 17, 6, [(440, 428), (485, 435), (528, 430)]),
        Limb(15, 2, 17, 7, [(312, 298), (265, 290), (205, 286)]),
        Limb(16, 2, 18, 6, [(446, 338), (472, 295), (501, 252)]),
        Limb(17, 2, 20, 6, [(340, 602), (318, 575), (297, 545)]),
        Limb(18, 2, 17, 6, [(478, 556), (530, 565), (590, 563)]),
        Limb(19, 2, 17, 6, [(262, 428), (230, 400), (197, 380)])
    ]

    /// Buds sit about every 24 points along the outer part of each branch, on
    /// alternating sides, with one at the tip.
    static let buds: [CGPoint] = branches.flatMap { limb -> [CGPoint] in
        let length = zip(limb.points, limb.points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        let count = Int((length * 0.8 / 24).rounded())
        return (0...count).map { index in
            let fraction = 0.2 + 0.8 * Double(index) / Double(count)
            let point = limb.point(at: fraction)
            let before = limb.point(at: fraction - 0.03)
            let distance = point.distance(to: before)
            let halfWidth = (limb.tipWidth + (limb.baseWidth - limb.tipWidth) * pow(1 - fraction, 0.85)) / 2
            let offset = index == count ? 0 : halfWidth * (index.isMultiple(of: 2) ? -1 : 1)
            return CGPoint(x: point.x - (point.y - before.y) / distance * offset,
                           y: point.y + (point.x - before.x) / distance * offset)
        }
    }

    /// The crown: leaves scattered around the branches and in the gaps between
    /// them. Each one unfolds from its nearest bud.
    static let leaves: [Leaf] = {
        let onBranches = branches.flatMap { limb in
            limb.firstWeek < 11 ? [limb.point(at: 1), limb.point(at: 0.62)] : [limb.point(at: 1)]
        }
        let gaps = [(600, 520), (300, 410), (480, 475), (240, 330), (560, 400), (330, 520), (400, 335), (375, 225), (440, 250)]
            .map { CGPoint(x: $0.0, y: $0.1) }
        return (onBranches + gaps).enumerated().flatMap { index, center -> [Leaf] in
            let radius = center.y > 540 ? 58.0 : 82.0
            return (0..<85).map { offset -> Leaf in
                let seed = index * 85 + offset
                let angle = random(seed + 300) * 2 * .pi
                let distance = random(seed + 3700).squareRoot() * radius
                let place = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance * 0.85 - 6)
                return Leaf(
                    bud: buds.min { $0.squaredDistance(to: place) < $1.squaredDistance(to: place) } ?? place,
                    place: place,
                    angle: angle + random(seed + 5100) * 2 - 1,
                    length: 26 + random(seed + 7300) * 18,
                    fallDelay: random(seed + 8100),
                    shade: Int(random(seed + 6100) * 3),
                    isInFront: !offset.isMultiple(of: 2)
                )
            }
        }
    }()

    /// Evenly spread over the crown: each flower takes the candidate furthest
    /// from the others. Every flower becomes an apple.
    static let flowers: [CGPoint] = {
        var chosen = [CGPoint(x: 395, y: 330)]
        while chosen.count < 64 {
            let candidates = (0..<120).map {
                leaves[Int(random(chosen.count * 131 + $0 * 17) * Double(leaves.count))].place
            }
            let spacing = candidates.map { candidate in
                chosen.map { $0.squaredDistance(to: candidate) }.min() ?? 0
            }
            guard let best = candidates.indices.max(by: { spacing[$0] < spacing[$1] }) else { break }
            chosen.append(candidates[best])
        }
        return chosen
    }()

    /// A fixed value in 0..<1 for each seed, so the tree always looks the same.
    static func random(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 127.1) * 43758.5453
        return value - value.rounded(.down)
    }

    /// Catmull-Rom curve through the traced points.
    private static func smooth(_ traced: [CGPoint]) -> [CGPoint] {
        var result: [CGPoint] = []
        for index in 0..<(traced.count - 1) {
            let start = traced[index], end = traced[index + 1]
            let before = index > 0 ? traced[index - 1] : start
            let after = index + 2 < traced.count ? traced[index + 2] : end
            for step in 0..<10 {
                let t = Double(step) / 10
                func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    let linear = (c - a) * t
                    let quadratic = (2 * a - 5 * b + 4 * c - d) * t * t
                    let cubic = (3 * b - a - 3 * c + d) * t * t * t
                    return 0.5 * (2 * b + linear + quadratic + cubic)
                }
                result.append(CGPoint(x: curve(before.x, start.x, end.x, after.x),
                                      y: curve(before.y, start.y, end.y, after.y)))
            }
        }
        return result + traced.suffix(1)
    }
}

private extension CGPoint {
    func squaredDistance(to other: CGPoint) -> Double {
        (x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)
    }

    func distance(to other: CGPoint) -> Double { squaredDistance(to: other).squareRoot() }

    func mixed(with other: CGPoint, by fraction: Double) -> CGPoint {
        CGPoint(x: x + (other.x - x) * fraction, y: y + (other.y - y) * fraction)
    }
}

// MARK: - Drawing

/// Draws the tree at one moment of its growth.
struct TreePainter {
    let growth: TreeGrowth
    /// 0 with everything on the tree, 1 with everything on the ground.
    var fall = 0.0
    /// Draws the whole tree in one color, for outlines.
    var flatColor: Color?
    /// Size and thickness come from here when set, so that a preview of the
    /// next week lines up with the current tree.
    var sizedAs: TreeGrowth?

    /// Where the tree's base sits, and how many points one unit takes up.
    static func layout(in size: CGSize) -> (base: CGPoint, scale: Double) {
        let scale = min((size.height - 32) / StreakTree.height,
                        (size.width - 16) / (StreakTree.leftExtent + StreakTree.rightExtent))
        return (CGPoint(x: size.width - 8 - scale * StreakTree.rightExtent, y: size.height - 20), scale)
    }

    func draw(in context: GraphicsContext, size: CGSize) {
        guard growth.weeks > 0 else { return }
        let layout = Self.layout(in: size)
        let reference = sizedAs ?? growth
        var context = context
        context.translateBy(x: layout.base.x, y: layout.base.y)
        context.scaleBy(x: layout.scale * reference.size, y: layout.scale * reference.size)
        context.translateBy(x: -StreakTree.base.x, y: -StreakTree.base.y)

        drawLeaves(in: context, front: false)
        context.fill(woodPath(thickness: reference.thickness), with: .color(flatColor ?? TreeColor.wood.color))
        drawSprout(in: context)
        drawBuds(in: context)
        drawLeaves(in: context, front: true)
        drawFlowersAndFruit(in: context)
    }

    private func woodPath(thickness: Double) -> Path {
        var path = Path()
        addLimb(StreakTree.trunk, isTrunk: true, thickness: thickness, to: &path)
        for branch in StreakTree.branches {
            addLimb(branch, isTrunk: false, thickness: thickness, to: &path)
        }
        return path
    }

    /// Outlines a limb up to its current length, tapering to a round tip.
    private func addLimb(_ limb: StreakTree.Limb, isTrunk: Bool, thickness: Double, to path: inout Path) {
        let length = growth.length(of: limb)
        guard length > 0 else { return }
        let steps = max(2, Int((length * Double(limb.points.count - 1)).rounded(.up)))
        var left: [CGPoint] = [], right: [CGPoint] = [], tip: [CGPoint] = []
        for step in 0...steps {
            let fraction = Double(step) / Double(steps)
            let point = limb.point(at: length * fraction)
            let ahead = limb.point(at: length * fraction + 0.01)
            let behind = limb.point(at: length * fraction - 0.01)
            let distance = max(ahead.distance(to: behind), 0.001)
            let dx = (ahead.x - behind.x) / distance, dy = (ahead.y - behind.y) / distance
            let taper = isTrunk ? pow(1 - fraction, 1.5) * (1 - fraction * 0.1) : pow(1 - fraction, 0.85)
            let width = limb.tipWidth + (limb.baseWidth - limb.tipWidth) * taper
            let radius = width / 2 * thickness * (0.45 + 0.55 * length)
            left.append(CGPoint(x: point.x - dy * radius, y: point.y + dx * radius))
            right.append(CGPoint(x: point.x + dy * radius, y: point.y - dx * radius))
            if step == steps {
                tip = (1..<8).map { corner in
                    let angle = Double(corner) / 8 * .pi
                    return CGPoint(x: point.x + (dx * sin(angle) - dy * cos(angle)) * radius,
                                   y: point.y + (dy * sin(angle) + dx * cos(angle)) * radius)
                }
            }
        }
        path.addLines(left + tip + right.reversed())
        path.closeSubpath()
    }

    /// The two seed leaves on the first shoot.
    private func drawSprout(in context: GraphicsContext) {
        guard growth.sprout > 0 else { return }
        let point = StreakTree.trunk.point(at: growth.length(of: StreakTree.trunk))
        var path = Path()
        Self.addLeaf(at: point, angle: -0.6, length: 62 * growth.sprout, to: &path)
        Self.addLeaf(at: point, angle: -2.54, length: 62 * growth.sprout, to: &path)
        context.fill(path, with: .color(flatColor ?? TreeColor.leaves[1].color))
    }

    private func drawBuds(in context: GraphicsContext) {
        guard growth.buds > 0, growth.budSize > 0 else { return }
        let radius = (3 + 7 * growth.buds) * growth.budSize * min(1, growth.buds * 6)
        var path = Path()
        for bud in StreakTree.buds {
            path.addEllipse(in: CGRect(x: bud.x - radius * 0.8, y: bud.y - radius * 1.15,
                                       width: radius * 1.6, height: radius * 2.3))
        }
        context.fill(path, with: .color(flatColor ?? TreeColor.youngBud.mixed(with: TreeColor.ripeBud, by: growth.buds).color))
    }

    /// One path per shade keeps a full crown to six fills.
    private func drawLeaves(in context: GraphicsContext, front: Bool) {
        guard growth.leaves > 0 else { return }
        var paths = [Path(), Path(), Path()]
        for leaf in StreakTree.leaves where leaf.isInFront == front {
            let place = leaf.bud.mixed(with: leaf.place, by: growth.leaves)
            let dropped = fallProgress(delay: leaf.fallDelay)
            let point = CGPoint(x: place.x + sin(dropped * 7 + leaf.fallDelay * 9) * 26 * dropped,
                                y: fallen(place.y, dropped))
            Self.addLeaf(at: point, angle: leaf.angle + dropped * 4,
                         length: leaf.length * (0.2 + 0.8 * growth.leaves), to: &paths[leaf.shade])
        }
        let young = front ? TreeColor.youngLeaf : TreeColor.youngBackLeaf
        let grown = front ? TreeColor.leaves : TreeColor.backLeaves
        for (shade, path) in paths.enumerated() {
            context.fill(path, with: .color(flatColor ?? young.mixed(with: grown[shade], by: growth.leaves).color))
        }
    }

    private func drawFlowersAndFruit(in context: GraphicsContext) {
        guard growth.flowers > 0 else { return }
        for (index, flower) in StreakTree.flowers.enumerated() {
            let y = fallen(flower.y, fallProgress(delay: StreakTree.random(index)))
            if growth.fruit > 0 {
                // A fixed mix of models, tilts and sizes.
                let model = AppleModel.all[Int(StreakTree.random(index + 431) * Double(AppleModel.all.count))]
                let tilt = (StreakTree.random(index + 871) - 0.5) * 0.8
                let scale = 0.93 + StreakTree.random(index + 1213) * 0.16
                drawApple(model, in: context, at: CGPoint(x: flower.x, y: y + 6 * growth.fruit),
                          radius: (8 + 11 * growth.fruit) * scale, tilt: tilt)
            }
            if growth.petalSize > 0 {
                drawFlower(in: context, at: CGPoint(x: flower.x, y: y), turn: Double(index))
            }
        }
    }

    private func drawFlower(in context: GraphicsContext, at center: CGPoint, turn: Double) {
        let radius = (5 + 16 * growth.flowers) * growth.petalSize
        let opening = 0.35 + 0.65 * growth.flowers
        var petals = Path()
        for petal in 0..<5 {
            let angle = turn + Double(petal) / 5 * 2 * .pi
            petals.addCircle(center: CGPoint(x: center.x + cos(angle) * radius * 0.55 * opening,
                                             y: center.y + sin(angle) * radius * 0.55 * opening),
                             radius: radius * 0.42)
        }
        context.fill(petals, with: .color(flatColor ?? TreeColor.closedFlower.mixed(with: TreeColor.openFlower, by: growth.flowers).color))
        if flatColor == nil, growth.flowers > 0.4 {
            var middle = Path()
            middle.addCircle(center: center, radius: radius * 0.24)
            context.fill(middle, with: .color(TreeColor.flowerCenter.color))
        }
    }

    /// Two shoulders with a dip at the stem, narrowing to a notched base.
    /// Drawn in units of half the apple's width.
    private func drawApple(_ model: AppleModel, in context: GraphicsContext, at center: CGPoint, radius: Double, tilt: Double) {
        var context = context
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: .radians(tilt))
        context.scaleBy(x: radius * model.width, y: radius * model.height)

        var stem = Path()
        stem.move(to: CGPoint(x: 0, y: -0.55))
        stem.addQuadCurve(to: CGPoint(x: model.stemLean, y: -1.25), control: CGPoint(x: model.stemLean * 0.1, y: -1))
        context.stroke(stem, with: .color(flatColor ?? TreeColor.stem.color),
                       style: StrokeStyle(lineWidth: 0.17, lineCap: .round))

        if model.hasLeaf {
            var leaf = Path()
            Self.addLeaf(at: CGPoint(x: 0.08, y: -0.88), angle: -0.45, length: 0.95, to: &leaf)
            context.fill(leaf, with: .color(flatColor ?? TreeColor.appleLeaf.color))
        }

        if let flatColor {
            context.fill(AppleModel.outline, with: .color(flatColor))
        } else {
            let skin = Gradient(stops: zip(model.skin, model.locations).map {
                Gradient.Stop(color: $0.ripened(growth.fruit).color, location: $1)
            })
            context.fill(AppleModel.outline, with: .radialGradient(skin, center: model.patch, startRadius: 0, endRadius: 1.75))
            let shine = Path(ellipseIn: CGRect(x: -0.62, y: -0.55, width: 0.24, height: 0.5))
            context.fill(shine, with: .color(.white.opacity(0.38)))
        }
    }

    // MARK: Falling

    private func fallProgress(delay: Double) -> Double {
        min(1, max(0, fall * 1.6 - delay * 0.6))
    }

    private func fallen(_ y: Double, _ progress: Double) -> Double {
        y + (StreakTree.base.y - 5 - y) * progress * progress
    }

    private static func addLeaf(at base: CGPoint, angle: Double, length: Double, to path: inout Path) {
        let x = cos(angle) * length, y = sin(angle) * length
        let tip = CGPoint(x: base.x + x, y: base.y + y)
        path.move(to: base)
        path.addQuadCurve(to: tip, control: CGPoint(x: base.x + x * 0.5 + y * 0.42, y: base.y + y * 0.5 - x * 0.42))
        path.addQuadCurve(to: base, control: CGPoint(x: base.x + x * 0.5 - y * 0.42, y: base.y + y * 0.5 + x * 0.42))
    }
}

private extension Path {
    mutating func addCircle(center: CGPoint, radius: Double) {
        addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}

// MARK: - Apples

private struct AppleModel {
    let width: Double
    let height: Double
    let hasLeaf: Bool
    let stemLean: Double
    /// Center of the lighter patch, and the skin colors from there outwards.
    let patch: CGPoint
    let skin: [TreeColor]
    var locations = [0, 0.5, 1.0]

    static let all = [
        // Deep red, with a leaf.
        AppleModel(width: 1, height: 1, hasLeaf: true, stemLean: 0.2, patch: CGPoint(x: -0.35, y: -0.5),
                   skin: [TreeColor(0xEE6A4C), TreeColor(0xD3202F), TreeColor(0x9F1522)]),
        // Wide and red, with a green side.
        AppleModel(width: 1.09, height: 0.93, hasLeaf: false, stemLean: -0.16, patch: CGPoint(x: 0.5, y: 0.75),
                   skin: [TreeColor(0xB9CF4E), TreeColor(0xD8483F), TreeColor(0xBD1C2C)]),
        // Tall and yellow, with a red blush.
        AppleModel(width: 0.95, height: 1.05, hasLeaf: false, stemLean: 0.3, patch: CGPoint(x: -0.55, y: -0.1),
                   skin: [TreeColor(0xE2E56E), TreeColor(0xD3DC5C), TreeColor(0xCD4146), TreeColor(0xB92535)],
                   // A narrow edge between yellow and red, which would blend to orange.
                   locations: [0, 0.48, 0.66, 1])
    ]

    static let outline = Path { path in
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        path.move(to: at(0, -0.6))
        path.addCurve(to: at(1, -0.15), control1: at(0.3, -0.95), control2: at(1, -0.9))
        path.addCurve(to: at(0.3, 1), control1: at(1, 0.5), control2: at(0.6, 1))
        path.addCurve(to: at(0, 0.9), control1: at(0.15, 1), control2: at(0.1, 0.9))
        path.addCurve(to: at(-0.3, 1), control1: at(-0.1, 0.9), control2: at(-0.15, 1))
        path.addCurve(to: at(-1, -0.15), control1: at(-0.6, 1), control2: at(-1, 0.5))
        path.addCurve(to: at(0, -0.6), control1: at(-1, -0.9), control2: at(-0.3, -0.95))
    }
}

// MARK: - Colors

private struct TreeColor {
    let red, green, blue: Double

    init(_ hex: Int) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    private init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    func mixed(with other: TreeColor, by fraction: Double) -> TreeColor {
        TreeColor(red: red + (other.red - red) * fraction,
                  green: green + (other.green - green) * fraction,
                  blue: blue + (other.blue - blue) * fraction)
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    static let wood = TreeColor(0xECECEC)
    static let youngBud = TreeColor(0xA9824F)
    static let ripeBud = TreeColor(0x8FC653)
    static let youngLeaf = TreeColor(0xB3DA7E)
    static let youngBackLeaf = TreeColor(0x7DA551)
    static let leaves = [TreeColor(0x669D34), TreeColor(0x7FB84A), TreeColor(0x527F29)]
    static let backLeaves = [TreeColor(0x3F641E), TreeColor(0x4B7526), TreeColor(0x365619)]
    static let closedFlower = TreeColor(0xF08FB0)
    static let openFlower = TreeColor(0xFFE3EC)
    static let flowerCenter = TreeColor(0xF2B01E)
    static let stem = TreeColor(0x5B3A1E)
    static let appleLeaf = TreeColor(0xA6D36C)

    /// This ripe skin color at an earlier moment: green to yellow, then quickly
    /// to its own color, so apples never look orange.
    func ripened(_ ripeness: Double) -> TreeColor {
        let green = TreeColor(0xB9DC5C), yellow = TreeColor(0xDCDC62)
        if ripeness < 0.572 { return green.mixed(with: yellow, by: ripeness / 0.572) }
        let share = ripeness < 0.714
            ? (ripeness - 0.572) / 0.142 * 0.9
            : 0.9 + (ripeness - 0.714) / 0.286 * 0.1
        return yellow.mixed(with: self, by: share)
    }
}
