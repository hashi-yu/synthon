import Foundation
import SynthonCore

/// The 68 behavior cases from `prototype/test/regress.js`, driven through the
/// same editor entry point the app uses.
final class EditorRegressionChecks {
    let report = TestReporter()

    func runAll() -> Int32 {
        print("RUN  prototype regression cases")
        let sequence = Sequence(report: report)
        sequence.run()
        return report.finish()
    }
}

private final class Sequence {
    let report: TestReporter
    var editor = EditorDriver()

    init(report: TestReporter) {
        self.report = report
    }

    func run() {
        // A0 placement setting
        editor.clear()
        editor.click(200, 200)
        var s = editor.snapshot
        report.verify(
            "default click places one single bond",
            s.atoms.count == 2 && s.bonds.count == 1
                && s.bonds[0].order == .single
                && Int(s.bonds[0].length.rounded()) == 36,
            "\(s.atoms.count) atoms \(s.bonds.count) bonds \(s.bonds.map(\.order))"
        )
        report.verify(
            "default bond points 30 degrees above horizontal",
            angle(s.atoms[0].point, s.atoms[1].point) == -30
                && abs(s.atoms[0].point.x - 200) < 1
                && abs(s.atoms[0].point.y - 200) < 1,
            "\(s.atoms[0].point) \(s.atoms[1].point)"
        )

        editor.clear()
        editor.move(200, 200)
        editor.keys(["2"])
        editor.click(200, 200)
        s = editor.snapshot
        report.verify(
            "2 then click places a double bond",
            s.atoms.count == 2 && s.bonds.count == 1 && s.bonds[0].order == .double,
            "\(s.bonds.map(\.order))"
        )

        editor.clear()
        editor.move(200, 200)
        editor.keys(["6"])
        editor.click(200, 200)
        s = editor.snapshot
        report.verify(
            "6 once places cyclohexane",
            s.atoms.count == 6 && s.ringSizes == [6] && s.bonds.allSatisfy { $0.order == .single },
            "\(s.atoms.count) atoms rings \(s.ringSizes) \(s.bonds.map(\.order))"
        )

        editor.clear()
        editor.move(200, 200)
        editor.keys(["1", "6", "6"])
        editor.click(200, 200)
        s = editor.snapshot
        report.verify(
            "6 twice places benzene",
            s.atoms.count == 6 && s.ringSizes == [6]
                && s.bonds.filter { $0.order == .double }.count == 3,
            "\(s.atoms.count) atoms rings \(s.ringSizes) \(s.bonds.map(\.order))"
        )

        let ringCount = s.atoms.count
        let firstBond = s.bonds[0]
        let firstAtom = s.atoms.first { $0.id == firstBond.a }!
        let secondAtom = s.atoms.first { $0.id == firstBond.b }!
        let centerX = s.atoms.map(\.point.x).reduce(0, +) / Double(s.atoms.count)
        let centerY = s.atoms.map(\.point.y).reduce(0, +) / Double(s.atoms.count)
        let midX = (firstAtom.point.x + secondAtom.point.x) / 2
        let midY = (firstAtom.point.y + secondAtom.point.y) / 2
        var normalX = -(secondAtom.point.y - firstAtom.point.y) / firstBond.length
        var normalY = (secondAtom.point.x - firstAtom.point.x) / firstBond.length
        if (midX - centerX) * normalX + (midY - centerY) * normalY < 0 {
            normalX = -normalX
            normalY = -normalY
        }
        let besideX = midX + normalX * 14
        let besideY = midY + normalY * 14
        editor.keys(["1"])
        editor.move(besideX, besideY)
        report.verify(
            "bond setting shows no preview beside a bond",
            editor.hoverName == "none",
            editor.hoverName
        )
        editor.click(besideX, besideY)
        s = editor.snapshot
        report.verify(
            "bond setting click beside a bond does nothing",
            s.atoms.count == ringCount,
            "\(s.atoms.count)"
        )

        // A place
        editor.clear()
        editor.move(150, 200)
        editor.keys(["6", "6"])
        editor.click(150, 200)
        s = editor.snapshot
        report.verify(
            "click places benzene",
            s.atoms.count == 6 && s.ringSizes == [6] && s.bonds.filter { $0.order == .double }.count == 3,
            "\(s.atoms.count) atoms rings \(s.ringSizes)"
        )

        let maxX = s.atoms.map(\.point.x).max() ?? 0
        // The prototype samples this edge at the ring's mid height. Swift's
        // reaction handle sits over that point, so shift 12 pt down the same
        // vertical edge to keep the reference path.
        let fuseY = 200.0 - 12
        editor.move(maxX + 18 * DocumentEngine.structuralScale, fuseY)
        editor.keys(["5"])
        editor.click(maxX + 18 * DocumentEngine.structuralScale, fuseY)
        s = editor.snapshot
        report.verify(
            "5 then click fuses a five-ring",
            s.atoms.count == 9 && s.rings == [6, 5],
            "\(s.atoms.count) atoms rings \(s.rings)"
        )

        let five = s.atoms.suffix(3)
        let low = five.max { $0.point.y < $1.point.y } ?? five.first!
        editor.move(low.point.x, low.point.y)
        editor.keys(["n", "Enter"])
        s = editor.snapshot
        report.verify(
            "n replaces the atom",
            s.labels == "N:2" && s.atoms.count == 9,
            s.labels
        )

        let top6 = s.atoms.prefix(6).min { $0.point.y < $1.point.y }!
        editor.move(top6.point.x, top6.point.y)
        editor.down(top6.point.x, top6.point.y)
        editor.move(top6.point.x, top6.point.y - 26)
        editor.up(top6.point.x, top6.point.y - 26)
        editor.keys(["o", "m", "e", "Enter"])
        s = editor.snapshot
        report.verify(
            "pull then type replaces the tip",
            s.labels == "N:2 OMe:1" && s.atoms.count == 10,
            s.labels
        )

        editor.move(330, 330)
        editor.down(330, 330)
        editor.move(330 + 36 * 4.4, 332)
        editor.up(330 + 36 * 4.4, 332)
        s = editor.snapshot
        report.verify(
            "drag lays a zigzag chain",
            s.atoms.count == 16 && s.bonds.allSatisfy { abs($0.length - 36) < 0.1 },
            "\(s.atoms.count) atoms lengths \(s.bonds.map(\.length))"
        )

        let chain = Array(s.atoms.suffix(6)).sorted { $0.point.x < $1.point.x }
        editor.click(chain[0].point.x, chain[0].point.y)
        report.verify(
            "click on atom arms the pen",
            editor.isPenLatched,
            editor.modeName
        )

        editor.move(chain[0].point.x - 40, chain[0].point.y + 20)
        editor.down(chain[0].point.x - 40, chain[0].point.y + 20)
        editor.up(chain[0].point.x - 40, chain[0].point.y + 20)
        s = editor.snapshot
        report.verify(
            "tracing and clicking commits and exits the pen",
            s.atoms.count == 17 && !editor.isPenActive,
            "\(s.atoms.count) \(editor.modeName)"
        )

        let tip = s.atoms[16]
        editor.click(tip.point.x, tip.point.y)
        report.verify(
            "clicking the new tip arms the pen again",
            editor.isPenLatched,
            editor.modeName
        )

        editor.move(tip.point.x - 40, tip.point.y - 20)
        editor.keys(["Enter"])
        s = editor.snapshot
        report.verify(
            "tracing and pressing Enter commits and exits the pen",
            s.atoms.count == 18 && !editor.isPenActive,
            "\(s.atoms.count) \(editor.modeName)"
        )

        let tip2 = s.atoms[17]
        editor.click(tip2.point.x, tip2.point.y)
        editor.down(tip2.point.x, tip2.point.y)
        editor.up(tip2.point.x, tip2.point.y)
        s = editor.snapshot
        report.verify(
            "clicking without moving stops the latch cleanly",
            s.atoms.count == 18 && !editor.isPenActive,
            "\(s.atoms.count) \(editor.modeName)"
        )

        editor.undo()
        s = editor.snapshot
        report.verify(
            "one undo removes a committed latch stroke",
            s.atoms.count == 17,
            "\(s.atoms.count)"
        )

        // C typing grammar
        let mid = chain[2]
        editor.move(mid.point.x, mid.point.y)
        editor.keys(["=", "o", "Enter"])
        s = editor.snapshot
        report.verify(
            "=o adds a carbonyl",
            s.labels.contains("O:1") && s.bonds.filter { $0.order == .double }.count == 4,
            "\(s.labels) doubles \(s.bonds.filter { $0.order == .double }.count)"
        )

        let end = chain[chain.count - 1]
        editor.move(end.point.x, end.point.y)
        editor.keys([" ", "#", "n", "Enter"])
        s = editor.snapshot
        report.verify(
            "space #n adds C then N triple",
            s.atoms.count == 20 && s.bonds.contains { $0.order == .triple },
            "\(s.atoms.count) atoms"
        )

        editor.move(chain[4].point.x, chain[4].point.y)
        editor.keys(["-"])
        s = editor.snapshot
        report.verify(
            "- no longer starts a bond",
            s.atoms.count == 20 && !editor.isTyping,
            "\(s.atoms.count) \(editor.modeName)"
        )
        editor.keys(["Escape"])

        editor.move(chain[4].point.x, chain[4].point.y)
        editor.keys([" ", " ", "o", "h", "Enter"])
        s = editor.snapshot
        let singleOxygens = s.labels.split(separator: " ").filter { $0 == "O:1" }.count
        report.verify(
            "two spaces then oh",
            s.atoms.count == 22 && singleOxygens == 2,
            "\(s.atoms.count) atoms \(s.labels)"
        )

        editor.move(chain[3].point.x, chain[3].point.y)
        editor.keys([" ", " ", "Backspace", "Enter"])
        s = editor.snapshot
        report.verify(
            "backspace removes one bond",
            s.atoms.count == 23,
            "\(s.atoms.count)"
        )

        // D enter only
        // The editor is a pure reducer: no timer exists, so elapsed time cannot
        // commit anything. The prototype's timeout only clears a half-typed name.
        editor.move(chain[1].point.x, chain[1].point.y)
        editor.keys([" "])
        s = editor.snapshot
        report.verify(
            "waiting does not commit",
            s.atoms.count == 23 && editor.modeName == "typing",
            "\(s.atoms.count) \(editor.modeName)"
        )

        editor.keys(["Enter"])
        s = editor.snapshot
        report.verify("Enter commits", s.atoms.count == 24, "\(s.atoms.count)")

        editor.move(chain[1].point.x, chain[1].point.y)
        editor.keys([" ", "o", "m", "e"])
        editor.click(640, 80)
        s = editor.snapshot
        let omeCount = s.labels.split(separator: " ").filter { $0 == "OMe:1" }.count
        report.verify(
            "click elsewhere drops unconfirmed typing",
            omeCount == 1 && !editor.isTyping,
            "\(s.labels) \(editor.modeName)"
        )

        // E erase
        editor.undo()
        let before = editor.snapshot.atoms.count
        editor.move(mid.point.x, mid.point.y)
        editor.rightClick(mid.point.x, mid.point.y)
        report.verify(
            "right-click does not erase",
            editor.snapshot.atoms.count == before,
            "\(editor.snapshot.atoms.count)"
        )

        editor.keys(["Delete"])
        s = editor.snapshot
        report.verify("Delete erases the hovered atom", s.atoms.count < before, "\(s.atoms.count)")
        editor.undo()

        // F mirrored second substituent + arrows
        editor.clear()
        editor.move(200, 200)
        editor.keys(["6"])
        editor.click(200, 200)
        s = editor.snapshot
        let top = s.atoms.min { $0.point.y < $1.point.y }!
        editor.move(top.point.x, top.point.y)
        editor.keys([" ", "ArrowLeft", "Enter"])
        s = editor.snapshot
        let firstSubstituent = s.atoms[6]
        let a1 = angle(top.point, firstSubstituent.point)

        editor.move(top.point.x, top.point.y)
        editor.keys([" ", "Enter"])
        s = editor.snapshot
        let secondSubstituent = s.atoms[7]
        let a2 = angle(top.point, secondSubstituent.point)
        report.verify(
            "second substituent mirrors the first",
            a1 == -120 && a2 == -60,
            "[\(a1), \(a2)]"
        )

        // G duplicate and move
        let n0 = s.atoms.count
        let c0 = s.atoms[2]
        editor.move(c0.point.x, c0.point.y)
        editor.down(c0.point.x, c0.point.y, modifiers: [.option])
        editor.move(c0.point.x + 200, c0.point.y + 60, modifiers: [.option])
        editor.up(c0.point.x + 200, c0.point.y + 60, modifiers: [.option])
        s = editor.snapshot
        report.verify(
            "alt-drag duplicates the molecule",
            s.atoms.count == 2 * n0 && s.bonds.count == 16 && s.ringSizes == [6, 6],
            "\(s.atoms.count) atoms \(s.bonds.count) bonds rings \(s.ringSizes)"
        )

        let moved0 = s.atoms[n0]
        editor.move(moved0.point.x, moved0.point.y)
        editor.down(moved0.point.x, moved0.point.y, modifiers: [.command])
        editor.move(moved0.point.x + 50, moved0.point.y + 100, modifiers: [.command])
        editor.up(moved0.point.x + 50, moved0.point.y + 100, modifiers: [.command])
        s = editor.snapshot
        let dx = s.atoms[n0].point.x - moved0.point.x
        let dy = s.atoms[n0].point.y - moved0.point.y
        report.verify(
            "cmd-drag moves the molecule",
            s.atoms.count == 2 * n0
                && abs(dx - 50) <= 1
                && abs(dy - 100) <= 1
                && abs(s.atoms[0].point.x - top.point.x) < 0.001,
            "[\(dx), \(dy)] original \(s.atoms[0].point.x)"
        )

        editor.undo()
        editor.undo()
        s = editor.snapshot
        report.verify("undo restores before duplicate", s.atoms.count == n0, "\(s.atoms.count)")

        // H skeleton by name
        editor.move(560, 400)
        editor.keys(["i", "n", "d", "o", "l", "e"])
        editor.click(560, 400)
        s = editor.snapshot
        report.verify(
            "typed indole places the skeleton",
            s.atoms.count == n0 + 9 && s.labels == "N:2",
            "\(s.atoms.count) atoms \(s.labels)"
        )

        // I stereo
        editor.clear()
        editor.move(200, 200)
        editor.keys(["6", "6"])
        editor.click(200, 200)
        s = editor.snapshot
        let tp = s.atoms.min { $0.point.y < $1.point.y }!
        editor.move(tp.point.x, tp.point.y)
        editor.keys([" ", "ArrowUp", "ArrowDown", "o", "h", "Enter"])
        s = editor.snapshot
        var bond = s.bonds.last!
        report.verify(
            "up and down arrows while growing leave the sprout plain",
            bond.stereo == .none && bond.a == tp.id && s.labels == "O:1",
            "\(bond.stereo) a=\(bond.a) labels=\(s.labels)"
        )

        let oxygen = s.atoms.last!
        editor.move(
            tp.point.x + (oxygen.point.x - tp.point.x) * 0.4,
            tp.point.y + (oxygen.point.y - tp.point.y) * 0.4
        )
        editor.keys(["ArrowDown"])
        s = editor.snapshot
        bond = s.bonds.last!
        report.verify(
            "down arrow on a hovered bond does nothing",
            bond.stereo == .none && bond.a == tp.id,
            "\(bond.stereo) a=\(bond.a)"
        )

        editor.keys(["ArrowUp"])
        s = editor.snapshot
        bond = s.bonds.last!
        report.verify(
            "up arrow on a hovered bond does nothing",
            bond.stereo == .none && bond.a == tp.id,
            "\(bond.stereo) a=\(bond.a)"
        )

        // J skeleton on an atom
        let bottom = s.atoms.prefix(6).max { $0.point.y < $1.point.y }!
        let n1 = s.atoms.count
        editor.move(bottom.point.x, bottom.point.y)
        editor.keys([" ", "p", "y", "Enter"])
        s = editor.snapshot
        report.verify(
            "space py attaches pyridine by one bond",
            s.atoms.count == n1 + 6
                && s.ringSizes == [6, 6]
                && s.labels.contains("N:2")
                && s.bonds.allSatisfy { abs($0.length - 36) < 0.1 },
            "\(s.atoms.count) atoms rings \(s.ringSizes) \(s.labels) lengths \(s.bonds.map(\.length))"
        )

        let nitrogenA = s.atoms.first { $0.label == "N" }!
        editor.undo()
        editor.move(bottom.point.x, bottom.point.y)
        editor.keys([" ", "p", "y", "Tab", "Enter"])
        s = editor.snapshot
        let nitrogenB = s.atoms.first { $0.label == "N" }!
        report.verify(
            "Tab changes the attachment atom",
            s.atoms.count == n1 + 6
                && (abs(nitrogenA.point.x - nitrogenB.point.x) > 0.001
                    || abs(nitrogenA.point.y - nitrogenB.point.y) > 0.001),
            "\(nitrogenA.point) vs \(nitrogenB.point)"
        )

        editor.move(oxygen.point.x, oxygen.point.y)
        editor.keys(["Delete"])
        editor.move(tp.point.x, tp.point.y)
        editor.keys([" ", "Enter"])
        s = editor.snapshot
        let methyl = s.atoms.last!
        let n2 = s.atoms.count
        editor.move(methyl.point.x, methyl.point.y)
        editor.keys(["i", "n", "d", "o", "l", "e", "Enter"])
        s = editor.snapshot
        report.verify(
            "a name alone turns the atom into a skeleton atom",
            s.atoms.count == n2 + 8 && s.ringSizes == [5, 6, 6, 6],
            "\(s.atoms.count) atoms rings \(s.ringSizes)"
        )

        // K adjust a drawn bond
        editor.clear()
        editor.move(200, 300)
        editor.down(200, 300)
        editor.move(200 + 36 * 4.4, 302)
        editor.up(200 + 36 * 4.4, 302)
        s = editor.snapshot
        let s0 = s
        let ids = s0.atoms.sorted { $0.point.x < $1.point.x }.map(\.id)
        report.verify("chain for adjusting", ids.count == 6, "\(ids.count)")

        func point(_ snapshot: Snapshot, _ index: Int) -> AtomView {
            snapshot.atoms.first { $0.id == ids[index] }!
        }
        func span(_ snapshot: Snapshot, _ first: Int, _ second: Int) -> Double {
            point(snapshot, first).point.distance(to: point(snapshot, second).point)
        }
        func direction(_ snapshot: Snapshot, _ from: Int, _ to: Int) -> Double {
            let a = point(snapshot, from).point
            let b = point(snapshot, to).point
            return atan2(b.y - a.y, b.x - a.x) * 180 / .pi
        }
        func same(_ before: Snapshot, _ after: Snapshot, _ index: Int) -> Bool {
            abs(point(before, index).point.x - point(after, index).point.x) < 0.01
                && abs(point(before, index).point.y - point(after, index).point.y) < 0.01
        }
        func near(_ value: Double, _ target: Double, _ tolerance: Double) -> Bool {
            var delta = (value - target).truncatingRemainder(dividingBy: 360)
            if delta > 180 { delta -= 360 }
            if delta <= -180 { delta += 360 }
            return abs(delta) <= tolerance
        }
        func grab(_ snapshot: Snapshot, _ first: Int, _ second: Int) -> Point2D {
            let a = point(snapshot, first).point
            let b = point(snapshot, second).point
            return Point2D(x: a.x + (b.x - a.x) * 0.62, y: a.y + (b.y - a.y) * 0.62)
        }
        func dragBond(
            _ snapshot: Snapshot,
            _ first: Int,
            _ second: Int,
            _ dx: Double,
            _ dy: Double,
            modifiers: EditorModifiers = []
        ) {
            let start = grab(snapshot, first, second)
            editor.move(start.x, start.y, modifiers: modifiers)
            editor.down(start.x, start.y, modifiers: modifiers)
            editor.move(start.x + dx, start.y + dy, modifiers: modifiers)
            editor.up(start.x + dx, start.y + dy, modifiers: modifiers)
        }

        dragBond(s0, 4, 5, 6, -22)
        var s1 = editor.snapshot
        report.verify(
            "dragging an end bond moves only the end atom",
            !same(s0, s1, 5) && (0...4).allSatisfy { same(s0, s1, $0) },
            "\(point(s1, 5).point)"
        )

        editor.undo()
        dragBond(s0, 2, 3, 4, -26)
        s1 = editor.snapshot
        report.verify(
            "rigid: atoms beyond move, the rest stay",
            (3...5).allSatisfy { !same(s0, s1, $0) } && (0...2).allSatisfy { same(s0, s1, $0) },
            ""
        )
        report.verify(
            "rigid: lengths beyond are kept",
            abs(span(s1, 3, 4) - 36) < 0.01 && abs(span(s1, 4, 5) - 36) < 0.01,
            "\(span(s1, 3, 4)) \(span(s1, 4, 5))"
        )
        report.verify(
            "rigid: the angle at the moved atom is kept",
            near(
                direction(s1, 3, 4) - direction(s1, 2, 3),
                direction(s0, 3, 4) - direction(s0, 2, 3),
                0.01
            ),
            ""
        )

        editor.undo()
        dragBond(s0, 2, 3, 4, -26, modifiers: [.shift])
        s1 = editor.snapshot
        report.verify(
            "shift-drag: bonds beyond keep their direction and length",
            near(direction(s1, 3, 4), direction(s0, 3, 4), 0.01)
                && abs(span(s1, 4, 5) - 36) < 0.01
                && !same(s0, s1, 5)
                && same(s0, s1, 2),
            ""
        )

        editor.undo()
        let downStart = grab(s0, 2, 3)
        editor.move(downStart.x, downStart.y)
        editor.keys(
            ["ArrowRight", "ArrowRight", "ArrowRight", "ArrowRight"],
            modifiers: [.option]
        )
        s1 = editor.snapshot
        report.verify(
            "option arrow on a downward bond keeps the direction beyond",
            near(direction(s1, 2, 3), direction(s0, 2, 3) - 4, 0.01)
                && near(direction(s1, 3, 4), direction(s0, 3, 4), 0.01)
                && point(s1, 3).point.x > point(s0, 3).point.x,
            "\(direction(s1, 2, 3) - direction(s0, 2, 3)) \(point(s1, 3).point.x - point(s0, 3).point.x)"
        )

        editor.undo()
        editor.move(downStart.x + 1, downStart.y)
        editor.move(downStart.x, downStart.y)
        editor.keys(["ArrowRight", "ArrowRight", "ArrowRight", "ArrowRight", "ArrowRight"])
        s1 = editor.snapshot
        report.verify(
            "right arrow turns a downward bond counterclockwise",
            near(direction(s1, 2, 3), direction(s0, 2, 3) - 5, 0.01)
                && point(s1, 3).point.x > point(s0, 3).point.x,
            "\(direction(s1, 2, 3) - direction(s0, 2, 3)) \(point(s1, 3).point.x - point(s0, 3).point.x)"
        )

        editor.keys(["ArrowRight", "ArrowRight", "ArrowRight"], modifiers: [.shift])
        s1 = editor.snapshot
        report.verify(
            "shift arrow changes the length one point per press",
            abs(span(s1, 2, 3) - (36 + 3 * 36.0 / 34.0)) < 0.01 && abs(span(s1, 3, 4) - 36) < 0.01,
            "\(span(s1, 2, 3))"
        )

        editor.undo()
        s1 = editor.snapshot
        report.verify(
            "one undo restores all key nudges",
            (0...5).allSatisfy { same(s0, s1, $0) },
            ""
        )

        let upStart = grab(s0, 1, 2)
        editor.move(upStart.x + 1, upStart.y)
        editor.move(upStart.x, upStart.y)
        editor.keys(["ArrowRight", "ArrowRight", "ArrowRight", "ArrowRight", "ArrowRight"])
        s1 = editor.snapshot
        report.verify(
            "right arrow turns an upward bond clockwise",
            near(direction(s1, 1, 2), direction(s0, 1, 2) + 5, 0.01)
                && point(s1, 2).point.x > point(s0, 2).point.x,
            "\(direction(s1, 1, 2) - direction(s0, 1, 2)) \(point(s1, 2).point.x - point(s0, 2).point.x)"
        )

        editor.undo()
        editor.move(downStart.x + 1, downStart.y)
        editor.move(downStart.x, downStart.y)
        var monotonic: [Double] = []
        for _ in 0..<4 {
            editor.keys(Array(repeating: "ArrowRight", count: 10))
            monotonic.append(direction(editor.snapshot, 2, 3))
        }
        report.verify(
            "crossing horizontal in one nudge run stays monotonic",
            monotonic.enumerated().allSatisfy { index, value in
                near(value, direction(s0, 2, 3) - Double((index + 1) * 10), 0.01)
            },
            "\(direction(s0, 2, 3)) \(monotonic)"
        )

        editor.undo()

        let dragStart = grab(s0, 4, 5)
        let bondAngle = direction(s0, 4, 5) * .pi / 180
        let nx = -sin(bondAngle)
        let ny = cos(bondAngle)
        editor.move(dragStart.x, dragStart.y)
        editor.down(dragStart.x, dragStart.y)
        editor.move(dragStart.x + nx * 13, dragStart.y + ny * 13)
        let midTune = editor.tunePreview
        editor.move(dragStart.x + nx * 2.2, dragStart.y + ny * 2.2)
        let heldTune = editor.tunePreview
        editor.up(dragStart.x + nx * 2.2, dragStart.y + ny * 2.2)
        s1 = editor.snapshot
        report.verify(
            "a drag off the standard angle is not locked",
            midTune?.onAngle == false,
            "\(String(describing: midTune))"
        )
        report.verify(
            "near the standard angle and length the bond locks and reports it",
            heldTune?.onAngle == true && heldTune?.onLength == true && same(s0, s1, 5),
            "\(String(describing: heldTune))"
        )
        report.verify(
            "the readout gives the bond angle at the pivot",
            abs((heldTune?.bondAngle ?? -1) - 120) < 0.01,
            "\(String(describing: heldTune?.bondAngle))"
        )

        editor.click(520, 150)
        s = editor.snapshot
        let ring = Array(s.atoms.suffix(6))
        let r0 = ring[0]
        let r1 = ring[1]
        let ringStart = Point2D.midpoint(r0.point, r1.point)
        editor.move(ringStart.x, ringStart.y)
        editor.down(ringStart.x, ringStart.y)
        editor.move(ringStart.x + 15, ringStart.y - 15)
        editor.up(ringStart.x + 15, ringStart.y - 15)
        s1 = editor.snapshot
        let ringAfter = Array(s1.atoms.suffix(6))
        report.verify(
            "a ring bond does not move",
            zip(ring, ringAfter).allSatisfy {
                abs($0.point.x - $1.point.x) < 0.01 && abs($0.point.y - $1.point.y) < 0.01
            } && s1.atoms.count == s.atoms.count,
            ""
        )

        func degrees(_ radians: Double) -> Int {
            var value = radians * 180 / .pi
            value = value.truncatingRemainder(dividingBy: 360)
            if value > 180 { value -= 360 }
            if value <= -180 { value += 360 }
            return Int(value.rounded())
        }

        // L make room for a second substituent
        editor.clear()
        editor.move(200, 200)
        editor.keys(["3", "6"])
        editor.click(200, 200)
        s = editor.snapshot
        let top2 = s.atoms.min { $0.point.y < $1.point.y }!
        editor.move(top2.point.x, top2.point.y)
        editor.keys([" ", "Enter"])
        s = editor.snapshot
        let first2 = s.atoms.last!
        let before2 = angle(top2.point, first2.point)
        report.verify("first substituent sits on the outward axis", before2 == -90, "\(before2)")

        editor.move(top2.point.x, top2.point.y)
        editor.keys([" "])
        let room = editor.roomPreview
        report.verify(
            "second Space preview makes room",
            room.map { degrees($0.angle) == -120 && degrees($0.newAngle) == -60 } ?? false,
            String(describing: room.map { (degrees($0.angle), degrees($0.newAngle)) })
        )

        editor.keys(["Enter"])
        s = editor.snapshot
        let firstMoved = s.atoms.first { $0.id == first2.id }!
        let second2 = s.atoms.last!
        report.verify(
            "second Space on a ring atom gives outward-30 and outward+30",
            angle(top2.point, firstMoved.point) == -120 && angle(top2.point, second2.point) == -60,
            "[\(angle(top2.point, firstMoved.point)), \(angle(top2.point, second2.point))]"
        )
        report.verify(
            "the first substituent moves to make room",
            firstMoved.point.distance(to: first2.point) > 1,
            "\(first2.point) \(firstMoved.point)"
        )

        editor.undo()
        s = editor.snapshot
        let restored = s.atoms.first { $0.id == first2.id }!
        report.verify(
            "one undo removes the new bond and restores the first",
            s.atoms.count == 7
                && !s.atoms.contains { $0.id == second2.id }
                && angle(top2.point, restored.point) == -90,
            "\(s.atoms.count) \(angle(top2.point, restored.point))"
        )

        editor.move(top2.point.x, top2.point.y)
        editor.keys([" "])
        editor.keys(["ArrowRight"])
        report.verify(
            "turning the new bond with an arrow restores the first",
            editor.roomPreview == nil,
            String(describing: editor.roomPreview)
        )
        editor.keys(["Enter"])
        s = editor.snapshot
        let firstAfter = s.atoms.first { $0.id == first2.id }!
        let turned = s.atoms.last!
        report.verify(
            "turned bond leaves the first on the outward axis",
            angle(top2.point, firstAfter.point) == -90
                && angle(top2.point, turned.point) != -120
                && angle(top2.point, turned.point) != -60,
            "\(angle(top2.point, firstAfter.point)) \(angle(top2.point, turned.point))"
        )

        // M off-axis first substituent keeps the mirror rule
        editor.clear()
        editor.move(200, 200)
        editor.keys(["3", "6"])
        editor.click(200, 200)
        s = editor.snapshot
        let top3 = s.atoms.min { $0.point.y < $1.point.y }!
        editor.move(top3.point.x, top3.point.y)
        editor.keys([" ", "ArrowLeft", "Enter"])
        s = editor.snapshot
        let first3 = s.atoms.last!
        let a3 = angle(top3.point, first3.point)
        editor.move(top3.point.x, top3.point.y)
        editor.keys([" "])
        report.verify(
            "off-axis first substituent makes no room",
            editor.roomPreview == nil,
            String(describing: editor.roomPreview)
        )
        editor.keys(["Enter"])
        s = editor.snapshot
        let second3 = s.atoms.last!
        let kept3 = s.atoms.first { $0.id == first3.id }!
        report.verify(
            "off-axis first substituent still mirrors with nothing moved",
            a3 == -120 && angle(top3.point, second3.point) == -60
                && kept3.point.x == first3.point.x
                && kept3.point.y == first3.point.y,
            "\(a3) \(angle(top3.point, second3.point)) \(kept3.point) \(first3.point)"
        )

        // Downward sprout turn follows the screen direction
        editor.clear()
        editor.move(200, 200)
        editor.keys(["6"])
        editor.click(200, 200)
        s = editor.snapshot
        let bottomN = s.atoms.max { $0.point.y < $1.point.y }!
        editor.move(bottomN.point.x, bottomN.point.y)
        editor.keys([" ", "ArrowRight", "Enter"])
        s = editor.snapshot
        let addedN = s.atoms.last!
        report.verify(
            "downward Space then ArrowRight moves the sprout rightward",
            angle(bottomN.point, addedN.point) == 60 && addedN.point.x > bottomN.point.x,
            "\(angle(bottomN.point, addedN.point)) \(bottomN.point) \(addedN.point)"
        )

        // N ring discovery follows the prototype's bounded alternate paths.
        editor.clear()
        editor.move(200, 200)
        editor.keys(["8"])
        editor.click(200, 200)
        s = editor.snapshot
        let eight = Array(s.atoms.suffix(8))
        let sharedEdge = edgePoint(eight[0], eight[1], 14)
        editor.keys(["3"])
        editor.click(sharedEdge.x, sharedEdge.y)
        s = editor.snapshot
        report.verify(
            "fusing a triangle to an eight-ring makes two rings",
            s.ringSizes == [3, 8],
            "\(s.rings)"
        )
        let sharedMid = Point2D.midpoint(eight[0].point, eight[1].point)
        let center8 = Point2D(
            x: eight.map(\.point.x).reduce(0, +) / 8,
            y: eight.map(\.point.y).reduce(0, +) / 8
        )
        editor.move(sharedMid.x, sharedMid.y)
        editor.keys(["Delete"])
        editor.move(center8.x, center8.y)
        s = editor.snapshot
        report.verify(
            "erasing the shared bond leaves a nine-membered ring",
            s.rings == [9] && editor.hoverRing?.count == 9,
            "\(s.rings) hover \(String(describing: editor.hoverRing?.count))"
        )
        editor.click(center8.x, center8.y)
        s = editor.snapshot
        report.verify(
            "clicking inside the nine-membered ring aromatizes it",
            s.atoms.count == 9 && s.bonds.count == 9
                && s.bonds.filter { $0.order == .double }.count == 4,
            "\(s.atoms.count) atoms \(s.bonds.count) bonds \(s.bonds.filter { $0.order == .double }.count) doubles"
        )

        editor.clear()
        editor.move(200, 200)
        editor.keys(["5"])
        editor.click(200, 200)
        s = editor.snapshot
        let fiveRing = Array(s.atoms.suffix(5))
        let fiveEdge = edgePoint(fiveRing[2], fiveRing[3], 14)
        editor.keys(["3"])
        editor.click(fiveEdge.x, fiveEdge.y)
        s = editor.snapshot
        report.verify(
            "a fused five and three supply only the two shortest rings",
            s.rings.count == 2 && s.ringSizes == [3, 5],
            "\(s.rings)"
        )

        // O Return only commits typed input, as in the prototype.
        editor.clear()
        editor.move(400, 300)
        editor.down(400, 300)
        editor.move(429, 317)
        s = editor.snapshot
        report.verify(
            "a pen drag is provisional before Return",
            s.atoms.count == 2 && editor.isPenDragging,
            "\(s.atoms.count) \(editor.modeName)"
        )
        editor.keys(["Enter"])
        s = editor.snapshot
        report.verify(
            "Return leaves a pen drag active",
            editor.isPenDragging && s.atoms.count == 2,
            "\(s.atoms.count) \(editor.modeName)"
        )
        editor.keys(["Escape"])
        s = editor.snapshot
        report.verify(
            "Escape after Return cancels the pen",
            s.atoms.isEmpty && !editor.isPenActive,
            "\(s.atoms.count) \(editor.modeName)"
        )

        editor.clear()
        editor.move(200, 200)
        editor.keys(["1"])
        editor.click(200, 200)
        s = editor.snapshot
        let grabAtom = s.atoms[0]
        editor.move(grabAtom.point.x, grabAtom.point.y)
        editor.down(grabAtom.point.x, grabAtom.point.y, modifiers: [.option])
        editor.move(grabAtom.point.x + 40, grabAtom.point.y + 10, modifiers: [.option])
        report.verify(
            "a grab is active before Return",
            editor.modeName == "grabbing",
            editor.modeName
        )
        editor.keys(["Enter"])
        report.verify(
            "Return does not commit a grab",
            editor.modeName == "grabbing",
            editor.modeName
        )
        editor.keys(["Escape"])
        s = editor.snapshot
        report.verify(
            "Escape after Return restores the grabbed molecule",
            s.atoms.count == 2 && s.atoms[0].point.distance(to: grabAtom.point) < 1e-9,
            "\(s.atoms.count) atoms"
        )

        editor.clear()
        editor.move(200, 300)
        editor.down(200, 300)
        editor.move(200 + 36 * 4.4, 302)
        editor.up(200 + 36 * 4.4, 302)
        s = editor.snapshot
        let tuneAtoms = s.atoms
        let tuneGrab = Point2D(
            x: tuneAtoms[0].point.x + (tuneAtoms[1].point.x - tuneAtoms[0].point.x) * 0.6,
            y: tuneAtoms[0].point.y + (tuneAtoms[1].point.y - tuneAtoms[0].point.y) * 0.6
        )
        editor.move(tuneGrab.x, tuneGrab.y)
        editor.down(tuneGrab.x, tuneGrab.y)
        editor.move(tuneGrab.x + 10, tuneGrab.y + 16)
        report.verify(
            "Return leaves a bond adjustment active",
            editor.modeName == "tuning",
            editor.modeName
        )
        editor.keys(["Enter"])
        report.verify(
            "Return does not commit a bond adjustment",
            editor.modeName == "tuning",
            editor.modeName
        )
        editor.keys(["Escape"])
        s = editor.snapshot
        report.verify(
            "Escape after Return restores the adjusted bond",
            zip(s.atoms, tuneAtoms).allSatisfy {
                $0.point.distance(to: $1.point) < 1e-9
            },
            "\(s.atoms.map(\.point))"
        )

        // P native key decoding.
        func decode(_ code: UInt16, _ characters: String, _ shift: Bool) -> EditorKey? {
            EditorKeyDecoder.key(keyCode: code, characters: characters, shift: shift)
        }
        report.verify(
            "JIS Shift+minus decodes as a double bond",
            decode(27, "=", true) == .equals,
            String(describing: decode(27, "=", true))
        )
        report.verify(
            "ANSI equals decodes as a double bond",
            decode(24, "=", false) == .equals,
            String(describing: decode(24, "=", false))
        )
        report.verify(
            "a caret on the equals key is not a double bond",
            decode(24, "^", true) == nil,
            String(describing: decode(24, "^", true))
        )
        report.verify(
            "a tilde on the equals key is not a double bond",
            decode(24, "~", true) == nil,
            String(describing: decode(24, "~", true))
        )
        report.verify(
            "JIS Shift+3 decodes as a triple bond",
            decode(20, "#", true) == .hash,
            String(describing: decode(20, "#", true))
        )
        report.verify(
            "an input method fallback still decodes JIS Shift+minus",
            decode(27, "", true) == .equals,
            String(describing: decode(27, "", true))
        )
        report.verify(
            "letters decode by key code under a Japanese input source",
            decode(45, "ん", false) == .letter("n"),
            String(describing: decode(45, "ん", false))
        )

        // Q the hot pen tip stays the typing target until an event clears it.
        editor.clear()
        editor.move(200, 200)
        editor.keys(["1"])
        editor.down(200, 200)
        editor.move(236, 200)
        editor.up(236, 200)
        s = editor.snapshot
        report.verify(
            "a short release leaves the pen committed and the pointer off the tip",
            s.atoms.count >= 2 && !editor.isPenActive && editor.hoverName != "atom",
            "\(s.atoms.count) \(editor.modeName) \(editor.hoverName)"
        )
        editor.keys(["n", "Enter"])
        s = editor.snapshot
        report.verify(
            "the first typed letter replaces the hot tip",
            s.atoms.last?.label == "N",
            s.labels
        )
        editor.keys(["o", "Enter"])
        s = editor.snapshot
        report.verify(
            "the hot tip stays the typing target for the next letter",
            s.atoms.last?.label == "O",
            s.labels
        )

        editor.clear()
        editor.move(250, 240)
        editor.keys(["1"])
        editor.click(250, 240)
        editor.click(250, 240)
        report.verify("clicking an atom latches the pen", editor.isPenLatched, editor.modeName)
        editor.click(250, 240)
        s = editor.snapshot
        report.verify(
            "clicking a latched pen without moving stops the latch",
            !editor.isPenActive && s.atoms.count == 2,
            "\(s.atoms.count) \(editor.modeName)"
        )
        editor.click(250, 240)
        editor.move(250, 276)
        editor.keys(["Enter"])
        s = editor.snapshot
        report.verify(
            "Return commits a latched pen",
            !editor.isPenActive && s.atoms.count == 3,
            "\(s.atoms.count) \(editor.modeName)"
        )

        // R screen thresholds divide by zoom; structural clearances do not.
        editor.clear()
        editor.zoom = 1
        editor.move(250, 240)
        editor.down(250, 240)
        editor.up(250, 240)
        editor.zoom = 2
        editor.move(250, 240)
        editor.down(250, 240)
        editor.move(247, 240)
        editor.up(247, 240)
        report.verify(
            "the latch threshold is four screen points at any zoom",
            !editor.isPenActive && editor.hoverName == "atom",
            "\(editor.modeName) \(editor.hoverName)"
        )
        editor.zoom = 1

        let centerAtom = Atom(localPosition: .zero)
        let rightAtom = Atom(localPosition: Point2D(x: 36, y: 0))
        let upperRightAtom = Atom(localPosition: Point2D(x: 18, y: 31.176))
        let leftAtom = Atom(localPosition: Point2D(x: -36, y: 0))
        let lowerLeftAtom = Atom(localPosition: Point2D(x: -18, y: -31.176))
        let blockerAtom = Atom(localPosition: Point2D(x: -21, y: 36.373))
        let crowded = Molecule(
            atoms: [centerAtom, rightAtom, upperRightAtom, leftAtom, lowerLeftAtom, blockerAtom],
            bonds: [
                Bond(a: centerAtom.id, b: rightAtom.id),
                Bond(a: centerAtom.id, b: upperRightAtom.id),
                Bond(a: centerAtom.id, b: leftAtom.id),
                Bond(a: centerAtom.id, b: lowerLeftAtom.id)
            ]
        )
        editor.state = EditorState(document: Document(molecules: [crowded]))
        editor.zoom = 2
        editor.move(0, 0)
        editor.keys([" "])
        let sproutPreview = Editor.preview(editor.state, zoom: editor.zoom).typed
        if case .sprout(_, let points, _, _, _, _) = sproutPreview {
            let first = points.first?.point
            report.verify(
                "sprout clearance stays structural at zoom",
                first.map { abs($0.x - 18) < 0.1 && abs($0.y + 31.176) < 0.1 } ?? false,
                String(describing: first)
            )
        } else {
            report.verify("sprout clearance stays structural at zoom", false, "no sprout preview")
        }
        editor.zoom = 1
        editor.state = EditorState()

        // S modifier combinations do nothing except Option+Left/Right on a bond.
        editor.clear()
        editor.move(250, 240)
        editor.keys(["1"])
        editor.click(250, 240)
        s = editor.snapshot
        let modAtom = s.atoms[0]
        let modLabels = s.labels
        editor.move(modAtom.point.x, modAtom.point.y)
        editor.keys(["n"], modifiers: [.option])
        report.verify(
            "Option+letter does not start typing",
            !editor.isTyping && editor.snapshot.labels == modLabels,
            "\(editor.modeName) \(editor.snapshot.labels)"
        )
        editor.keys(["n"])
        report.verify("a typed letter starts typing", editor.isTyping, editor.modeName)
        editor.keys(["Enter"], modifiers: [.option])
        report.verify(
            "Option+Return does not commit typing",
            editor.isTyping && editor.snapshot.atoms.count == s.atoms.count,
            "\(editor.modeName)"
        )
        editor.keys(["Escape"], modifiers: [.option])
        report.verify("Option+Escape does not cancel typing", editor.isTyping, editor.modeName)
        editor.keys(["Escape"])
        report.verify("Escape cancels typing", !editor.isTyping, editor.modeName)
        editor.keys(["z"], modifiers: [.control])
        report.verify(
            "Control+letter does not start typing",
            !editor.isTyping && editor.snapshot.labels == modLabels,
            "\(editor.modeName) \(editor.snapshot.labels)"
        )
        let modBond = s.bonds[0]
        editor.move(
            (s.atoms[0].point.x + s.atoms[1].point.x) / 2,
            (s.atoms[0].point.y + s.atoms[1].point.y) / 2
        )
        report.verify("the pointer hovers the bond", editor.hoverName == "bond", editor.hoverName)
        editor.keys(["ArrowUp"], modifiers: [.option])
        report.verify(
            "Option+Up does not make a wedge",
            editor.snapshot.bonds.first { $0.id == modBond.id }?.stereo == BondStereo.none,
            String(describing: editor.snapshot.bonds.first { $0.id == modBond.id }?.stereo)
        )

        // T the label reversal threshold scales with the bond length.
        editor.clear()
        editor.zoom = 1
        editor.move(250, 240)
        editor.keys(["1"])
        editor.click(250, 240)
        s = editor.snapshot
        let labelA = s.atoms[0].point
        let labelB = s.atoms[1].point
        let labelStart = Point2D(
            x: labelA.x + (labelB.x - labelA.x) * 0.6,
            y: labelA.y + (labelB.y - labelA.y) * 0.6
        )
        let desired = Point2D(
            x: 2.95 * DocumentEngine.structuralScale,
            y: -33.87 * DocumentEngine.structuralScale
        )
        let labelTarget = Point2D(
            x: labelStart.x + desired.x - (labelB.x - labelA.x),
            y: labelStart.y + desired.y - (labelB.y - labelA.y)
        )
        editor.move(labelStart.x, labelStart.y)
        editor.down(labelStart.x, labelStart.y)
        editor.move(labelTarget.x, labelTarget.y)
        editor.up(labelTarget.x, labelTarget.y)
        editor.move(labelA.x, labelA.y)
        editor.keys(["c", "o", "2", "e", "t", "Enter"])
        s = editor.snapshot
        let labelAtom = s.atoms.min { $0.point.distance(to: labelA) < $1.point.distance(to: labelA) }!
        let layout = editor.state.document.molecules[0].labelLayout(for: labelAtom.id)
        report.verify(
            "a 2.95-unit label offset is forward at the scaled threshold",
            layout?.groups.map { $0.text + $0.sub } == ["C", "O2", "Et"] && layout?.anchor == 0,
            String(describing: layout?.groups.map { $0.text + $0.sub }) + " anchor \(String(describing: layout?.anchor))"
        )

        // U an absurd hydrogen count is invalid, not zero hydrogens.
        editor.clear()
        editor.move(250, 240)
        editor.keys(["1"])
        editor.click(250, 240)
        s = editor.snapshot
        editor.move(s.atoms[0].point.x, s.atoms[0].point.y)
        editor.keys(["n", "h", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9"])
        let overPreview = Editor.preview(editor.state, zoom: editor.zoom).typed
        let overBad: Bool
        if case .replace(_, _, _, let bad) = overPreview {
            overBad = bad
        } else {
            overBad = false
        }
        report.verify(
            "a hydrogen count above Int.max is drawn invalid",
            overBad,
            String(describing: overPreview)
        )

        // V zero-bond latch and typed follow-up
        editor.clear()
        editor.move(200, 200)
        editor.keys(["1"])
        editor.click(200, 200)
        s = editor.snapshot
        let latchZero = s.atoms[0]
        editor.move(latchZero.point.x, latchZero.point.y)
        editor.click(latchZero.point.x, latchZero.point.y)
        report.verify(
            "0-bond latch arms the pen before Enter",
            editor.isPenLatched,
            editor.modeName
        )
        editor.keys(["Enter"])
        s = editor.snapshot
        report.verify(
            "0-bond latch then Enter exits the pen without adding atoms",
            !editor.isPenActive && s.atoms.count == 2,
            "\(s.atoms.count) \(editor.modeName)"
        )

        editor.clear()
        editor.move(300, 300)
        editor.keys(["1"])
        editor.click(300, 300)
        s = editor.snapshot
        let latchTrace = s.atoms[0]
        editor.move(latchTrace.point.x, latchTrace.point.y)
        editor.click(latchTrace.point.x, latchTrace.point.y)
        editor.move(latchTrace.point.x - 24, latchTrace.point.y + 24)
        editor.keys(["Enter"])
        s = editor.snapshot
        let tracedTip = s.atoms.last!
        let hoverOnTip = editor.hoverName == "atom"
            && editor.state.pointer.distance(to: tracedTip.point) <= 11
        editor.keys(["n", "Enter"])
        s = editor.snapshot
        report.verify(
            "a committed traced latch updates hover and a typed letter relabels the tip",
            !editor.isPenActive && s.atoms.count == 3 && hoverOnTip
                && s.atoms.last?.label == "N",
            "\(s.atoms.count) \(editor.modeName) \(hoverOnTip) \(s.labels)"
        )

        // W downward two-Space chain turns visually left
        var leftArc: [Int] = []
        for turns in 0..<3 {
            editor.clear()
            editor.move(200, 200)
            editor.keys(["6"])
            editor.click(200, 200)
            s = editor.snapshot
            let bottomTurn = s.atoms.max { $0.point.y < $1.point.y }!
            editor.move(bottomTurn.point.x, bottomTurn.point.y)
            editor.keys([" ", " "])
            if turns > 0 {
                editor.keys(Array(repeating: "ArrowLeft", count: turns))
            }
            editor.keys(["Enter"])
            s = editor.snapshot
            leftArc.append(angle(s.atoms[s.atoms.count - 2].point, s.atoms[s.atoms.count - 1].point))
        }
        report.verify(
            "downward two-Space chain turns left through 30, 90, and 150",
            leftArc == [30, 90, 150],
            "\(leftArc)"
        )
    }

    private func edgePoint(_ a: AtomView, _ b: AtomView, _ offset: Double) -> Point2D {
        let length = a.point.distance(to: b.point)
        return Point2D(
            x: (a.point.x + b.point.x) / 2 + (b.point.y - a.point.y) * offset / length,
            y: (a.point.y + b.point.y) / 2 - (b.point.x - a.point.x) * offset / length
        )
    }

    private func angle(_ from: Point2D, _ to: Point2D) -> Int {
        Int((atan2(to.y - from.y, to.x - from.x) * 180 / .pi).rounded())
    }
}

// MARK: - Driver

private struct AtomView {
    var id: AtomID
    var tokens: [String]?
    var point: Point2D
    var degree: Int

    var label: String { tokens?.joined() ?? "C" }
}

private struct BondView {
    var id: BondID
    var a: AtomID
    var b: AtomID
    var order: BondOrder
    var stereo: BondStereo
    var length: Double
}

private struct Snapshot {
    var atoms: [AtomView]
    var bonds: [BondView]
    /// Ring sizes in the prototype's discovery order.
    var rings: [Int]

    var ringSizes: [Int] { rings.sorted() }

    var labels: String {
        atoms
            .filter { $0.label != "C" }
            .map { "\($0.label):\($0.degree)" }
            .sorted()
            .joined(separator: " ")
    }
}

private final class EditorDriver {
    var state = EditorState()
    var zoom = 1.0

    var snapshot: Snapshot {
        let atoms = state.document.molecules.flatMap { molecule in
            molecule.atoms.map { atom in
                AtomView(
                    id: atom.id,
                    tokens: atom.tokens,
                    point: molecule.worldPosition(of: atom),
                    degree: molecule.degree(of: atom.id)
                )
            }
        }
        let bonds = state.document.molecules.flatMap { molecule in
            molecule.bonds.compactMap { bond -> BondView? in
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { return nil }
                return BondView(
                    id: bond.id,
                    a: bond.a,
                    b: bond.b,
                    order: bond.order,
                    stereo: bond.stereo,
                    length: a.distance(to: b)
                )
            }
        }
        let rings = state.document.molecules.flatMap { molecule in
            molecule.rings(maxLength: 9).map(\.count)
        }
        return Snapshot(atoms: atoms, bonds: bonds, rings: rings)
    }

    var hoverRing: [AtomID]? {
        if case .ring(let ids) = state.hover { return ids }
        return nil
    }

    var isPenLatched: Bool {
        if case .pen(let pen) = state.mode { return pen.phase == .latch }
        return false
    }

    var isPenActive: Bool {
        if case .pen = state.mode { return true }
        return false
    }

    var isPenDragging: Bool {
        if case .pen(let pen) = state.mode { return pen.phase == .drag }
        return false
    }

    var isTyping: Bool {
        if case .typing = state.mode { return true }
        return false
    }

    var modeName: String {
        switch state.mode {
        case .idle: return "idle"
        case .pressing: return "pressing"
        case .pen(let pen): return "pen:\(pen.phase)"
        case .typing: return "typing"
        case .naming: return "naming"
        case .grabbing: return "grabbing"
        case .tuning: return "tuning"
        }
    }

    var tunePreview: TunePreview? {
        Editor.preview(state, zoom: zoom).tune
    }

    var roomPreview: RoomPreview? {
        Editor.preview(state, zoom: zoom).room
    }

    var hoverName: String {
        state.hover.kindName
    }

    func send(_ event: EditorEvent) {
        Editor.handle(event, state: &state, zoom: zoom)
    }

    func move(_ x: Double, _ y: Double, modifiers: EditorModifiers = []) {
        send(.pointerMove(point: Point2D(x: x, y: y), modifiers: modifiers))
    }

    func down(_ x: Double, _ y: Double, button: EditorButton = .left, modifiers: EditorModifiers = []) {
        send(.pointerDown(point: Point2D(x: x, y: y), button: button, modifiers: modifiers))
    }

    func up(_ x: Double, _ y: Double, button: EditorButton = .left, modifiers: EditorModifiers = []) {
        send(.pointerUp(point: Point2D(x: x, y: y), button: button, modifiers: modifiers))
    }

    func click(_ x: Double, _ y: Double, button: EditorButton = .left) {
        move(x, y)
        down(x, y, button: button)
        up(x, y, button: button)
    }

    func rightClick(_ x: Double, _ y: Double) {
        move(x, y)
        down(x, y, button: .right)
        up(x, y, button: .right)
    }

    func keys(_ list: [String], modifiers: EditorModifiers = []) {
        for key in list {
            if let event = keyEvent(key) { send(.key(event, modifiers: modifiers)) }
        }
    }

    func undo() {
        send(.undo)
    }

    func clear() {
        send(.clear)
    }

    private func keyEvent(_ key: String) -> EditorKey? {
        switch key {
        case " ": return .space
        case "=": return .equals
        case "#": return .hash
        case "Enter": return .returnKey
        case "Escape": return .escape
        case "Backspace": return .backspace
        case "Delete": return .forwardDelete
        case "ArrowLeft": return .arrowLeft
        case "ArrowRight": return .arrowRight
        case "ArrowUp": return .arrowUp
        case "ArrowDown": return .arrowDown
        case "Tab": return .tab(shift: false)
        case "-": return .minus
        default:
            guard key.count == 1, let character = key.first else { return nil }
            if let digit = character.wholeNumberValue, character.isNumber {
                return .digit(digit)
            }
            return .letter(character)
        }
    }
}
