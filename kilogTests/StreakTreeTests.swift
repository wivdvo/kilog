import Foundation
import Testing
@testable import kilog

@MainActor
struct StreakTreeTests {
    private func growth(_ weeks: Double) -> TreeGrowth { TreeGrowth(weeks: weeks) }

    @Test func woodIsCompleteBeforeAnythingElseGrows() {
        let bare = growth(20)
        #expect(bare.size == 1)
        #expect(bare.thickness == 1)
        for limb in [StreakTree.trunk] + StreakTree.branches {
            #expect(bare.length(of: limb) == 1)
        }
        #expect([bare.sprout, bare.buds, bare.leaves, bare.flowers, bare.fruit] == [0, 0, 0, 0, 0])
    }

    @Test(arguments: [(20.0, 26.0, \TreeGrowth.buds), (26, 38, \.leaves), (38, 45, \.flowers), (45, 52, \.fruit)])
    func stagesFollowEachOther(start: Double, end: Double, part: KeyPath<TreeGrowth, Double>) {
        #expect(growth(start)[keyPath: part] == 0)
        #expect(growth(start + 1)[keyPath: part] > 0)
        #expect(growth(end - 1)[keyPath: part] < 1)
        #expect(growth(end)[keyPath: part] == 1)
    }

    @Test func everyWeekOfTheFirstYearChangesTheTree() {
        func parts(_ week: Int) -> [Double] {
            let tree = growth(Double(week))
            return StreakTree.branches.map(tree.length) + [tree.length(of: StreakTree.trunk), tree.size,
                                                           tree.buds, tree.leaves, tree.flowers, tree.fruit]
        }
        for week in 1...52 { #expect(parts(week) != parts(week - 1)) }
        #expect(parts(53) == parts(52))
        #expect(parts(200) == parts(52))
    }

    @Test func branchesOnlyGrowFromWoodThatIsThere() {
        for branch in StreakTree.branches {
            let tree = growth(branch.firstWeek)
            #expect(tree.length(of: branch) > 0)
            let start = branch.points[0]
            let grown = ([StreakTree.trunk] + StreakTree.branches).filter { $0.firstWeek < branch.firstWeek }
            let nearest: Double = grown.flatMap { limb in
                (0...50).map { limb.point(at: tree.length(of: limb) * Double($0) / 50) }
            }.map { hypot($0.x - start.x, $0.y - start.y) }.min() ?? .infinity
            #expect(nearest < 20)
        }
    }

    @Test func crownStaysInsideItsLayout() {
        #expect(StreakTree.leaves.count == 2720)
        #expect(StreakTree.flowers.count == 64)
        for leaf in StreakTree.leaves {
            #expect(leaf.place.x > StreakTree.base.x - StreakTree.leftExtent)
            #expect(leaf.place.x < StreakTree.base.x + StreakTree.rightExtent)
            #expect(leaf.place.y > StreakTree.base.y - StreakTree.height)
        }
    }
}
