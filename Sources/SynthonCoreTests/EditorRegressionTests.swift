import Foundation
import SynthonCore

/// The behavior cases from `prototype/test/regress.js`, driven through the
/// same editor entry point the app uses. Names and order match the prototype.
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
    let scale = DocumentEngine.structuralScale

    init(report: TestReporter) {
        self.report = report
    }

    func run() {
        var s = editor.snapshot

        // A0 placement setting
        editor.clear()
        editor.click(200, 200)
        s = editor.snapshot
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

        editor.clear()
        editor.move(200, 200)
        editor.keys(["1", "6"])
        editor.click(200, 200)
        let hoverIn = editor.snapshot.hover
        editor.click(200, 200)
        let toggledOn = editor.snapshot.bonds.map { "\($0.order.rawValue)" }.joined(separator: ",")
        editor.click(200, 200)
        s = editor.snapshot
        report.verify(
            "click inside a ring toggles the alternating double bonds",
            hoverIn == "ring" && toggledOn == "1,2,1,2,1,2"
                && s.bonds.allSatisfy { $0.order == .single } && s.atoms.count == 6,
            "\(hoverIn) \(toggledOn) \(s.bonds.map(\.order))"
        )
        editor.keys(["1"])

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
        editor.move(maxX + 18 * scale, 200)
        editor.keys(["5"])
        editor.click(maxX + 18 * scale, 200)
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
        editor.move(330 + 30 * 5.2 * scale, 332, steps: 40)
        editor.up(330 + 30 * 5.2 * scale, 332)
        s = editor.snapshot
        report.verify(
            "drag lays a zigzag chain",
            s.atoms.count == 16 && s.bonds.allSatisfy { standardLength($0.length) },
            "\(s.atoms.count) atoms lengths \(s.bonds.map(\.length))"
        )

        let chain = Array(s.atoms.suffix(6)).sorted { $0.point.x < $1.point.x }

        // C typing grammar
        let mid = chain[2]
        editor.click(mid.point.x, mid.point.y)
        editor.keys(["=", "o", "Enter"])
        s = editor.snapshot
        report.verify(
            "=o adds a carbonyl",
            s.labels.contains("O:1") && s.bonds.filter { $0.order == .double }.count == 4,
            "\(s.labels) doubles \(s.bonds.filter { $0.order == .double }.count)"
        )

        let end = chain[chain.count - 1]
        editor.click(end.point.x, end.point.y)
        editor.keys([" ", "#", "n", "Enter"])
        s = editor.snapshot
        report.verify(
            "space #n adds C then N triple",
            s.atoms.count == 19 && s.bonds.contains { $0.order == .triple },
            "\(s.atoms.count) atoms"
        )

        editor.move(chain[4].point.x, chain[4].point.y)
        editor.keys(["-", "Escape"])
        s = editor.snapshot
        report.verify(
            "- no longer starts a bond",
            s.atoms.count == 19 && !editor.isTyping,
            "\(s.atoms.count) \(editor.modeName)"
        )

        editor.click(chain[4].point.x, chain[4].point.y)
        editor.keys([" ", " ", "o", "h", "Enter"])
        s = editor.snapshot
        let singleOxygens = s.labels.split(separator: " ").filter { $0 == "O:1" }.count
        report.verify(
            "two spaces then oh",
            s.atoms.count == 21 && singleOxygens == 2,
            "\(s.atoms.count) atoms \(s.labels)"
        )

        editor.click(chain[3].point.x, chain[3].point.y)
        editor.keys([" ", " ", "Backspace", "Enter"])
        s = editor.snapshot
        report.verify(
            "backspace removes one bond",
            s.atoms.count == 22,
            "\(s.atoms.count)"
        )

        // D enter only
        editor.click(chain[1].point.x, chain[1].point.y)
        editor.keys([" "])
        editor.wait(2.6)
        s = editor.snapshot
        report.verify(
            "waiting does not commit",
            s.atoms.count == 22 && editor.modeName == "typing",
            "\(s.atoms.count) \(editor.modeName)"
        )

        editor.keys(["Enter"])
        s = editor.snapshot
        report.verify("Enter commits", s.atoms.count == 23, "\(s.atoms.count)")

        editor.keys(["Escape"])
        editor.move(chain[1].point.x, chain[1].point.y)
        editor.keys([" ", "o", "m", "e"])
        let onHover = editor.typingText
        editor.click(640, 80)
        s = editor.snapshot
        let omeCount = s.labels.split(separator: " ").filter { $0 == "OMe:1" }.count
        report.verify(
            "click elsewhere drops unconfirmed typing",
            onHover != nil && omeCount == 1 && !editor.isTyping,
            "\(String(describing: onHover)) \(s.labels) \(editor.modeName)"
        )

        // E erase
        editor.undo()
        let before = editor.snapshot.atoms.count
        editor.keys(["Escape"])
        editor.move(mid.point.x, mid.point.y)
        editor.rightClick(mid.point.x, mid.point.y)
        report.verify(
            "right-click does not erase",
            editor.snapshot.atoms.count == before,
            "\(editor.snapshot.atoms.count)"
        )

        editor.move(mid.point.x, mid.point.y)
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
        editor.keys([" ", "Comma", "Enter"])
        s = editor.snapshot
        let firstSubstituent = s.atoms[6]
        let a1 = angle(top.point, firstSubstituent.point)

        editor.click(top.point.x, top.point.y)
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
        editor.move(moved0.point.x + 50 * scale, moved0.point.y + 100 * scale, steps: 10, modifiers: [.command])
        editor.up(moved0.point.x + 50 * scale, moved0.point.y + 100 * scale, modifiers: [.command])
        s = editor.snapshot
        let dx = s.atoms[n0].point.x - moved0.point.x
        let dy = s.atoms[n0].point.y - moved0.point.y
        report.verify(
            "cmd-drag moves the molecule",
            s.atoms.count == 2 * n0
                && abs(dx - 50 * scale) <= scale
                && abs(dy - 100 * scale) <= scale
                && abs(s.atoms[0].point.x - top.point.x) < 0.001,
            "[\(dx), \(dy)] original \(s.atoms[0].point.x)"
        )

        editor.undo()
        editor.undo()
        s = editor.snapshot
        report.verify("undo restores before duplicate", s.atoms.count == n0, "\(s.atoms.count)")

        // H skeleton by name
        editor.keys(["Escape"])
        editor.move(560, 400)
        editor.keys(["i", "n", "d", "o", "l", "e"])
        editor.click(560, 400)
        s = editor.snapshot
        report.verify(
            "typed indole places the skeleton",
            s.atoms.count == n0 + 9 && s.labels == "N:2",
            "\(s.atoms.count) atoms \(s.labels)"
        )

        do {
            func dragRing(_ modifier: EditorModifiers) -> Snapshot {
                editor.clear()
                editor.move(200, 200)
                editor.keys(["1", "6"])
                editor.click(200, 200)
                editor.down(200, 200, modifiers: modifier)
                for step in 1...24 {
                    let t = Double(step) / 24
                    editor.move(200 + 120 * t, 200 + 30 * t, modifiers: modifier)
                }
                editor.up(320, 230, modifiers: modifier)
                return editor.snapshot
            }
            s = dragRing([.option])
            report.verify(
                "alt-drag from inside a ring duplicates the ring",
                s.atoms.count == 12 && s.bonds.count == 12 && s.rings == [6, 6] && s.caret == nil,
                "\(s.atoms.count) \(s.bonds.count) \(s.rings) \(String(describing: s.caret))"
            )
            s = dragRing([.command])
            let meanX = s.atoms.map(\.point.x).reduce(0, +) / Double(max(s.atoms.count, 1))
            let meanY = s.atoms.map(\.point.y).reduce(0, +) / Double(max(s.atoms.count, 1))
            report.verify(
                "cmd-drag from inside a ring moves the ring",
                s.atoms.count == 6 && s.bonds.count == 6 && abs(meanX - 320) < 1 && abs(meanY - 230) < 1
                    && s.caret == nil,
                "\(s.atoms.count) \(s.bonds.count) \(meanX) \(meanY) \(String(describing: s.caret))"
            )
        }

        // I skeleton on an atom
        editor.clear()
        editor.move(200, 200)
        editor.keys(["6", "6"])
        editor.click(200, 200)
        s = editor.snapshot
        let tp = s.atoms.min { $0.point.y < $1.point.y }!
        editor.move(tp.point.x, tp.point.y)
        editor.keys([" ", "o", "h", "Enter"])
        s = editor.snapshot
        let oxygen = s.atoms.last!

        // J skeleton on an atom
        let bottom = s.atoms.prefix(6).max { $0.point.y < $1.point.y }!
        let n1 = s.atoms.count
        editor.click(bottom.point.x, bottom.point.y)
        editor.keys([" ", "p", "y", "Enter"])
        s = editor.snapshot
        report.verify(
            "space py attaches pyridine by one bond",
            s.atoms.count == n1 + 6
                && s.ringSizes == [6, 6]
                && s.labels.contains("N:2")
                && s.bonds.allSatisfy { standardLength($0.length) },
            "\(s.atoms.count) atoms rings \(s.ringSizes) \(s.labels) lengths \(s.bonds.map(\.length))"
        )

        let nitrogenA = s.atoms.first { $0.label == "N" }!
        editor.undo()
        editor.click(bottom.point.x, bottom.point.y)
        editor.keys([" ", "p", "y", "Tab", "Enter"])
        s = editor.snapshot
        let nitrogenB = s.atoms.first { $0.label == "N" }!
        report.verify(
            "Tab changes the attachment atom",
            s.atoms.count == n1 + 6
                && (px(nitrogenA.point.x) != px(nitrogenB.point.x) || px(nitrogenA.point.y) != px(nitrogenB.point.y)),
            "\(nitrogenA.point) vs \(nitrogenB.point)"
        )

        editor.click(oxygen.point.x, oxygen.point.y)
        editor.keys(["Delete"])
        editor.click(tp.point.x, tp.point.y)
        editor.keys([" ", "Enter"])
        s = editor.snapshot
        let methyl = s.atoms.last!
        let n2 = s.atoms.count
        editor.click(methyl.point.x, methyl.point.y)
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

        // A missing atom reads as NaN, so the case fails instead of the run.
        func point(_ snapshot: Snapshot, _ index: Int) -> AtomView {
            snapshot.atoms.first { $0.id == ids[index] }
                ?? AtomView(id: ids[index], tokens: nil, point: Point2D(x: .nan, y: .nan), degree: -1, shown: "")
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
        editor.keys(["Period", "Period", "Period", "Period"], modifiers: [.option])
        s1 = editor.snapshot
        report.verify(
            "option . on a downward bond keeps the direction beyond",
            near(direction(s1, 2, 3), direction(s0, 2, 3) - 4, 0.01)
                && near(direction(s1, 3, 4), direction(s0, 3, 4), 0.01)
                && point(s1, 3).point.x > point(s0, 3).point.x,
            "\(direction(s1, 2, 3) - direction(s0, 2, 3)) \(point(s1, 3).point.x - point(s0, 3).point.x)"
        )

        editor.undo()
        editor.move(downStart.x + 1, downStart.y)
        editor.move(downStart.x, downStart.y)
        editor.keys(["Period", "Period", "Period", "Period", "Period"])
        s1 = editor.snapshot
        report.verify(
            "period turns a downward bond counterclockwise",
            near(direction(s1, 2, 3), direction(s0, 2, 3) - 5, 0.01)
                && point(s1, 3).point.x > point(s0, 3).point.x,
            "\(direction(s1, 2, 3) - direction(s0, 2, 3)) \(point(s1, 3).point.x - point(s0, 3).point.x)"
        )

        editor.keys(["Period", "Period", "Period"], modifiers: [.shift])
        s1 = editor.snapshot
        report.verify(
            "shift period changes the length one point per press",
            abs(span(s1, 2, 3) - (36 + 3 * scale)) < 0.01 && abs(span(s1, 3, 4) - 36) < 0.01,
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
        editor.keys(["Period", "Period", "Period", "Period", "Period"])
        s1 = editor.snapshot
        report.verify(
            "period turns an upward bond clockwise",
            near(direction(s1, 1, 2), direction(s0, 1, 2) + 5, 0.01)
                && point(s1, 2).point.x > point(s0, 2).point.x,
            "\(direction(s1, 1, 2) - direction(s0, 1, 2)) \(point(s1, 2).point.x - point(s0, 2).point.x)"
        )

        editor.undo()
        editor.move(downStart.x + 1, downStart.y)
        editor.move(downStart.x, downStart.y)
        var monotonic: [Double] = []
        for _ in 0..<4 {
            editor.keys(Array(repeating: "Period", count: 10))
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

        editor.click(top2.point.x, top2.point.y)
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
            hypot(Double(px(firstMoved.point.x) - px(first2.point.x)), Double(px(firstMoved.point.y) - px(first2.point.y))) > 1,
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
        editor.keys(["Period"])
        report.verify(
            "turning the new bond with . restores the first",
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
        editor.keys([" ", "Comma", "Enter"])
        s = editor.snapshot
        let first3 = s.atoms.last!
        let a3 = angle(top3.point, first3.point)
        editor.click(top3.point.x, top3.point.y)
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

        // N downward sprout turn follows the screen direction
        editor.clear()
        editor.move(200, 200)
        editor.keys(["6"])
        editor.click(200, 200)
        s = editor.snapshot
        let bottomN = s.atoms.max { $0.point.y < $1.point.y }!
        editor.move(bottomN.point.x, bottomN.point.y)
        editor.keys([" ", "Period", "Enter"])
        s = editor.snapshot
        let addedN = s.atoms.last!
        report.verify(
            "downward Space then . moves the sprout rightward",
            angle(bottomN.point, addedN.point) == 60 && addedN.point.x > bottomN.point.x,
            "\(angle(bottomN.point, addedN.point)) \(bottomN.point) \(addedN.point)"
        )

        // P downward two-Space chain turns visually left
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
                editor.keys(Array(repeating: "Comma", count: turns))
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

        // ---- Caret and typed-tree cases
        editor.clear()
        editor.move(200, 200)
        editor.keys(["1"])
        editor.click(200, 200)
        s = editor.snapshot
        let caret0 = s.atoms[0]
        let d0 = s.atoms[1]
        editor.click(caret0.point.x, caret0.point.y)
        s = editor.snapshot
        report.verify(
            "click focus: a click on an atom places the focus and starts no pen",
            s.caret == caret0.id && !editor.isPenActive && s.atoms.count == 2,
            "\(String(describing: s.caret)) \(editor.modeName) \(s.atoms.count)"
        )
        editor.move(d0.point.x, d0.point.y)
        s = editor.snapshot
        let stays = s.caret
        editor.keys([" ", "o", "m", "e", "Enter"])
        s = editor.snapshot
        let ome = s.atoms.first { $0.label == "OMe" }
        let omeBond = ome.flatMap { atom in s.bonds.first { $0.a == atom.id || $0.b == atom.id } }
        report.verify(
            "click focus: typing goes to the focus even while the pointer is over another atom",
            stays == caret0.id && omeBond.map { $0.a == caret0.id || $0.b == caret0.id } == true,
            "\(String(describing: stays)) \(String(describing: omeBond))"
        )
        editor.click(d0.point.x, d0.point.y)
        s = editor.snapshot
        report.verify(
            "click focus: a click on another atom moves the focus there",
            s.caret == d0.id,
            String(describing: s.caret)
        )
        editor.move(d0.point.x, d0.point.y)
        editor.down(d0.point.x, d0.point.y)
        editor.move(d0.point.x + 60, d0.point.y + 40)
        editor.up(d0.point.x + 60, d0.point.y + 40)
        s = editor.snapshot
        report.verify(
            "click focus: a drag from an atom still pulls a chain",
            s.atoms.count >= 4 && !editor.isPenActive,
            "\(s.atoms.count) \(editor.modeName)"
        )
        editor.keys(["Escape"])
        s = editor.snapshot
        report.verify("click focus: Esc removes the focus", s.caret == nil, String(describing: s.caret))

        do {
            let (g0, _) = fresh()
            let at = editor.snapshot
            editor.click(g0.point.x, g0.point.y)
            s = editor.snapshot
            editor.move(g0.point.x + 130, g0.point.y + 110)
            s = editor.snapshot
            report.verify(
                "pointer movement never removes the caret",
                s.caret == g0.id,
                "\(String(describing: at.caret)) \(String(describing: s.caret))"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            let g1 = s.atoms[1]
            editor.click(g1.point.x, g1.point.y)
            editor.keys(["o", "Enter"])
            s = editor.snapshot
            let o = s.atoms.first { $0.label == "O" }!
            editor.click(g0.point.x, g0.point.y)
            s = editor.snapshot
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "Delete with nothing typed erases the caret atom and moves the caret to a neighbor",
                s.atoms.count == 1 && s.atoms[0].id == o.id && s.caret == o.id,
                "\(s.atoms.count) \(String(describing: s.caret)) \(o.id)"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            let g1 = s.atoms[1]
            editor.click(g0.point.x, g0.point.y)
            s = editor.snapshot
            editor.move(g1.point.x, g1.point.y)
            editor.down(g1.point.x, g1.point.y)
            editor.move(g1.point.x, g1.point.y - 40)
            editor.up(g1.point.x, g1.point.y - 40)
            s = editor.snapshot
            let tip = s.atoms.last!
            editor.keys(["o", "Enter"])
            s = editor.snapshot
            let tipAtom = s.atoms.first { $0.id == tip.id }!
            report.verify(
                "a drag moves the caret to the pulled tip and typing stays there",
                s.caret == tip.id && tipAtom.label == "O" && tipAtom.degree == 1,
                "\(String(describing: s.caret)) \(tip.id) \(tipAtom.label) \(tipAtom.degree)"
            )
        }

        do {
            editor.clear()
            editor.move(200, 200)
            editor.keys(["1"])
            editor.down(200, 200)
            editor.move(200 + 40 * scale, 200 + 18 * scale, steps: 8)
            s = editor.snapshot
            let first = s.overlay
            editor.move(200 + 120 * scale, 200 + 30 * scale, steps: 16)
            s = editor.snapshot
            let longer = s.overlay
            editor.up(200 + 120 * scale, 200 + 30 * scale)
            let carbon = longer.railCarbonText
            report.verify(
                "drag shows the live rail preview and carbon count",
                !first.railCandidates.isEmpty && first.railGuide != nil && first.railTip != nil
                    && !longer.railCandidates.isEmpty && longer.railGuide != nil && longer.railTip != nil
                    && carbon == "C5",
                "first \(first.railCandidates.count) guide \(first.railGuide != nil) tip \(first.railTip != nil) longer \(longer.railCandidates.count) carbon \(String(describing: carbon))"
            )
        }

        do {
            editor.clear()
            editor.move(200, 200)
            editor.keys(["1"])
            editor.click(200, 200)
            editor.down(200, 200)
            editor.move(260, 230)
            editor.keys(["Delete"])
            s = editor.snapshot
            let afterOne = s
            editor.keys(["Delete"])
            s = editor.snapshot
            editor.up(260, 230)
            report.verify(
                "Delete cancels a held drag without erasing the molecule",
                !afterOne.pen && afterOne.atoms.count == 2 && s.atoms.count == 2 && s.bonds.count == 1,
                "\(afterOne.pen) \(afterOne.atoms.count) \(s.atoms.count) \(s.bonds.count)"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            let g1 = s.atoms[1]
            editor.click(g0.point.x, g0.point.y)
            s = editor.snapshot
            editor.move(g1.point.x, g1.point.y)
            editor.down(g1.point.x, g1.point.y)
            editor.move(g1.point.x, g1.point.y - 40)
            editor.up(g1.point.x, g1.point.y - 40)
            s = editor.snapshot
            let tip = s.atoms.last!
            let marksOverTip = s.ringMarks.count
            editor.move(tip.point.x + 80, tip.point.y + 80)
            s = editor.snapshot
            let ringMarks = s.ringMarks
            report.verify(
                "a committed drag leaves one caret on the tip and no rail",
                s.caret == tip.id && ringMarks.count == 1 && marksOverTip == 1
                    && abs((ringMarks.first?.x ?? -999) - tip.point.x) < 0.5
                    && abs((ringMarks.first?.y ?? -999) - tip.point.y) < 0.5
                    && s.rail == nil && !editor.isPenActive,
                "\(String(describing: s.caret)) \(tip.id) \(ringMarks) \(String(describing: s.rail))"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            let g1 = s.atoms[1]
            editor.click(g0.point.x, g0.point.y)
            s = editor.snapshot
            editor.move(g1.point.x, g1.point.y)
            editor.down(g1.point.x, g1.point.y)
            editor.move(g1.point.x, g1.point.y - 40 * scale, steps: 8)
            editor.up(g1.point.x, g1.point.y - 40 * scale)
            s = editor.snapshot
            let tip = s.atoms.last!
            editor.keys(["Escape"])
            s = editor.snapshot
            editor.move(tip.point.x + 30 * scale, tip.point.y)
            editor.keys(["o", "Enter"])
            s = editor.snapshot
            let tipAtom = s.atoms.first { $0.id == tip.id }!
            report.verify(
                "a typing fallback near the last drag tip is gone",
                s.caret == nil && tipAtom.label == "C",
                "\(String(describing: s.caret)) \(String(describing: s.typed)) \(tipAtom.label)"
            )
        }

        do {
            editor.clear()
            editor.move(200, 200)
            editor.keys(["1"])
            editor.click(200, 200)
            editor.click(200, 268)
            editor.click(200, 200)
            s = editor.snapshot
            let other = s.atoms.first {
                Int($0.point.x.rounded()) == 200 && Int($0.point.y.rounded()) == 268
            }
            func ringAt(_ x: Double, _ y: Double) -> Bool {
                for _ in 0..<12 {
                    let current = editor.snapshot
                    if let ring = current.overlay.runCaret,
                       abs(ring.point.x - x) < 0.5, abs(ring.point.y - y) < 0.5 {
                        return true
                    }
                    editor.keys(["Comma"])
                }
                return false
            }
            editor.keys([" "])
            let firstOk = ringAt(200, 200 + 36)
            editor.keys([" "])
            let secondOk = ringAt(200, 200 + 72)
            editor.keys(["Enter"])
            s = editor.snapshot
            let newCaret = s.caret
            editor.keys(["o", "Enter"])
            s = editor.snapshot
            let freshAtom = s.atoms.first { $0.id == newCaret }
            let otherAtom = s.atoms.first { $0.id == other?.id }
            report.verify(
                "Return rests the caret on the new run atom, not a coincident atom",
                firstOk && secondOk && other != nil && newCaret != nil && newCaret != other?.id
                    && freshAtom?.label == "O" && otherAtom?.label == "C",
                "\(firstOk) \(secondOk) \(String(describing: other?.id)) \(String(describing: newCaret)) \(String(describing: freshAtom)) \(String(describing: otherAtom))"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            let a1 = s.atoms[1]
            editor.click(a1.point.x, a1.point.y)
            editor.keys([" ", "Enter"])
            s = editor.snapshot
            let a2 = s.atoms.last!
            editor.keys([" ", "Enter"])
            s = editor.snapshot
            editor.click(g0.point.x, g0.point.y)
            s = editor.snapshot
            let n0 = s.atoms.count
            let nb0 = s.bonds.count
            editor.move((a1.point.x + a2.point.x) / 2, (a1.point.y + a2.point.y) / 2)
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "Delete over a bond erases the bond even with a caret",
                s.bonds.count == nb0 - 1 && s.atoms.count == n0 && s.caret == g0.id,
                "\(s.bonds.count) \(nb0) \(s.atoms.count) \(n0) \(String(describing: s.caret))"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", "o", "Enter"])
            s = editor.snapshot
            let o = s.atoms.first { $0.label == "O" }!
            editor.click(g0.point.x, g0.point.y)
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "Delete on the caret atom skips a pruned neighbor and lands on a survivor",
                s.atoms.count == 1 && s.atoms[0].id == o.id && s.caret == o.id,
                "\(s.atoms.count) \(String(describing: s.caret)) \(o.id)"
            )
        }

        do {
            editor.clear()
            editor.move(300, 240)
            editor.keys(["6"])
            editor.click(300, 240)
            s = editor.snapshot
            // The prototype sorts by x, then by id, which is creation order.
            // Two ring atoms share the rightmost x up to rounding.
            let right = s.atoms.enumerated().sorted {
                let (u, v) = (($0.element.point.x * 1e6).rounded(), ($1.element.point.x * 1e6).rounded())
                return u != v ? u > v : $0.offset < $1.offset
            }[0].element
            let nb = nbs(s, right.id)
            let first = s.atoms.first { $0.id == nb[0] }!
            editor.click(right.point.x, right.point.y)
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "Delete on the caret atom moves the caret to the first surviving neighbor in document order",
                nb.count == 2 && s.caret == nb[0]
                    && Int(first.point.x.rounded()) == 300 && Int(first.point.y.rounded()) == Int((240 - 34 * scale).rounded())
                    && s.atoms.contains { $0.id == nb[1] },
                "\(right.id) \(nb) \(first.point) \(String(describing: s.caret))"
            )
            editor.keys(["1"])
        }

        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "o"])
            editor.move(g0.point.x, g0.point.y + 17 * scale)
            editor.keys(["Enter"])
            s = editor.snapshot
            let o = s.atoms.first { $0.label == "O" }!
            let nb0 = s.bonds.count
            let hoverAfterReturn = s.hover
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "Delete right after Return erases the new bond under the pointer",
                hoverAfterReturn == "bond" && s.bonds.count == nb0 - 1
                    && s.atoms.contains { $0.id == o.id && $0.label == "O" },
                "\(hoverAfterReturn) \(s.bonds.count) \(nb0) \(s.atoms.map(\.label))"
            )
        }

        do {
            let g0 = placeBond()
            let g1 = editor.snapshot.atoms[1]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "Enter"])
            editor.click(g1.point.x, g1.point.y)
            let c0 = editor.snapshot.caret
            editor.move((g0.point.x + g1.point.x) / 2, (g0.point.y + g1.point.y) / 2)
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "a bond Delete that prunes the caret atom moves the caret to the surviving neighbor",
                c0 == g1.id && !s.atoms.contains { $0.id == g1.id } && s.caret == g0.id,
                "\(String(describing: c0)) \(g1.id) \(String(describing: s.caret)) \(g0.id) \(s.atoms.count)"
            )
        }

        do {
            editor.clear()
            editor.move(200, 200)
            editor.keys(["6"])
            editor.click(200, 200)
            editor.click(200, 200 - 34 * scale)
            s = editor.snapshot
            let c0 = s.caret
            let n0 = s.atoms.count
            editor.move(200, 200)
            let hv0 = editor.snapshot.hover
            editor.keys(["Delete"])
            s = editor.snapshot
            // Page only: painted pixels have no Swift counterpart. The preview
            // the canvas draws must no longer name the erased ring.
            let drawn = Editor.preview(editor.state, zoom: editor.zoom).hover
            report.verify(
                "Delete on the caret atom of the hovered ring paints at once and drops the ring as hover target",
                c0 != nil && hv0 == "ring" && s.atoms.count == n0 - 1 && s.rings.isEmpty
                    && s.hover != "ring" && drawn.ring == nil,
                "\(String(describing: c0)) \(hv0) \(s.atoms.count) \(s.rings) \(s.hover)"
            )
            editor.keys(["1"])
        }

        do {
            let g0 = placeBond()
            let g1 = editor.snapshot.atoms[1]
            let x = (g0.point.x + g1.point.x) / 2, y = (g0.point.y + g1.point.y) / 2
            editor.move(x, y)
            editor.down(x, y)
            editor.keys(["Delete"])
            editor.up(x, y)
            s = editor.snapshot
            report.verify(
                "Delete during a press on a bond erases it and the release changes nothing",
                s.atoms.isEmpty && s.bonds.isEmpty,
                "\(s.atoms.count) \(s.bonds.count)"
            )
        }

        do {
            let g0 = placeBond()
            let g1 = editor.snapshot.atoms[1]
            editor.click(g0.point.x, g0.point.y)
            editor.keys(["6"])
            let len = g0.point.distance(to: g1.point)
            let nx = -(g1.point.y - g0.point.y) / len, ny = (g1.point.x - g0.point.x) / len
            let x = (g0.point.x + g1.point.x) / 2 + nx * 20 * scale
            let y = (g0.point.y + g1.point.y) / 2 + ny * 20 * scale
            editor.move(x, y)
            let hv = editor.snapshot.hover
            editor.down(x, y)
            editor.keys(["Delete"])
            editor.up(x, y)
            s = editor.snapshot
            report.verify(
                "a ring stamp pressed before Delete erased its bond places nothing on release",
                hv == "stamp:fused" && s.atoms.isEmpty && s.bonds.isEmpty,
                "\(hv) \(s.atoms.count) \(s.bonds.count)"
            )
            editor.keys(["1"])
        }

        do {
            let g0 = placeBond()
            s = editor.snapshot
            let g1 = s.atoms[1], before = s.shape
            let x = (g0.point.x + g1.point.x) / 2, y = (g0.point.y + g1.point.y) / 2
            editor.move(x, y)
            editor.down(x, y)
            editor.move(x + 12 * scale, y + 20 * scale, steps: 6)
            let moved = editor.snapshot.shape
            editor.keys(["Delete"])
            editor.move(x + 40 * scale, y + 30 * scale, steps: 4)
            editor.up(x + 40 * scale, y + 30 * scale)
            let left = editor.snapshot.atoms.count
            editor.undo()
            let u1 = editor.snapshot.shape
            editor.undo()
            let u2 = editor.snapshot.shape
            report.verify(
                "Delete during a bond adjustment ends it, erases the bond, and undo steps back through both",
                moved != before && left == 0 && u1 == moved && u2 == before,
                "\(before) | \(moved) | \(left) | \(u1) | \(u2)"
            )
        }

        do {
            let g0 = placeBond()
            let before = editor.snapshot.shape
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x + 30 * scale, g0.point.y + 20 * scale, steps: 6)
            let moved = editor.snapshot.shape
            editor.keys(["Delete"])
            editor.move(g0.point.x + 60 * scale, g0.point.y + 40 * scale, steps: 4)
            editor.up(g0.point.x + 60 * scale, g0.point.y + 40 * scale)
            let left = editor.snapshot.atoms.count
            editor.undo()
            let u1 = editor.snapshot.shape
            editor.undo()
            let u2 = editor.snapshot.shape
            report.verify(
                "Delete during a molecule move ends it, erases the atom, and undo steps back through both",
                moved != before && left == 0 && u1 == moved && u2 == before,
                "\(before) | \(moved) | \(left) | \(u1) | \(u2)"
            )
        }

        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.undo()
            editor.move(g0.point.x + 40 * scale, g0.point.y + 30 * scale, steps: 6)
            editor.up(g0.point.x + 40 * scale, g0.point.y + 30 * scale)
            s = editor.snapshot
            report.verify(
                "undo during a held molecule move takes back the placement and leaves nothing to move",
                s.atoms.isEmpty && s.bonds.isEmpty,
                "\(s.atoms.count) \(s.bonds.count)"
            )
        }

        do {
            let g0 = placeBond()
            let before = editor.snapshot.shape
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x + 30 * scale, g0.point.y + 20 * scale, steps: 6)
            let moved = editor.snapshot.shape
            editor.undo()
            let back = editor.snapshot.shape
            editor.move(g0.point.x + 60 * scale, g0.point.y + 40 * scale, steps: 4)
            editor.up(g0.point.x + 60 * scale, g0.point.y + 40 * scale)
            s = editor.snapshot
            report.verify(
                "undo during a molecule move takes back the move and nothing before it",
                moved != before && back == before && s.shape == before,
                "\(before) | \(moved) | \(back) | \(s.shape)"
            )
        }

        do {
            let g0 = placeBond()
            s = editor.snapshot
            let g1 = s.atoms[1], before = s.shape
            let x = (g0.point.x + g1.point.x) / 2, y = (g0.point.y + g1.point.y) / 2
            editor.move(x, y)
            editor.down(x, y)
            editor.move(x + 12 * scale, y + 20 * scale, steps: 6)
            let moved = editor.snapshot.shape
            editor.keys(["Escape"])
            let back = editor.snapshot.shape
            editor.up(x + 12 * scale, y + 20 * scale)
            s = editor.snapshot
            // Page only: painted pixels have no Swift counterpart; the state is asserted.
            report.verify(
                "Escape on a bond adjustment puts the bond back and repaints",
                moved != before && back == before && s.shape == before,
                "\(before) | \(moved) | \(back) | \(s.shape)"
            )
        }

        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.option])
            editor.move(g0.point.x + 60 * scale, g0.point.y + 50 * scale, steps: 6, modifiers: [.option])
            let copied = editor.snapshot.atoms.count
            editor.keys(["Escape"])
            s = editor.snapshot
            editor.up(g0.point.x + 60 * scale, g0.point.y + 50 * scale)
            // Page only: painted pixels have no Swift counterpart; the state is asserted.
            report.verify(
                "Escape on a held molecule copy removes the copy and repaints",
                copied == 4 && s.atoms.count == 2,
                "\(copied) \(s.atoms.count)"
            )
        }

        do {
            editor.clear()
            editor.keys(["1"])
            editor.move(200, 300)
            editor.down(200, 300)
            editor.move(200 + 30 * 5.2 * scale, 302, steps: 30)
            let out = editor.snapshot.atoms.count
            editor.move(200 + 30 * 2.2 * scale, 302, steps: 20)
            let back = editor.snapshot.atoms.count
            editor.up(200 + 30 * 2.2 * scale, 302)
            s = editor.snapshot
            // Page only: painted pixels have no Swift counterpart; the state is asserted.
            report.verify(
                "a drag that backs up over its own atoms keeps only the bonds it ends on",
                out > back && s.atoms.count == back && s.bonds.count == back - 1,
                "\(out) \(back) \(s.atoms.count) \(s.bonds.count)"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let g0 = s.atoms[0]
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", "Enter"])
            s = editor.snapshot
            let tip = s.caret
            editor.undo()
            s = editor.snapshot
            let dropped = s.caret
            editor.click(440, 230)
            s = editor.snapshot
            report.verify(
                "undo drops the caret when its atom is gone",
                tip != nil && dropped == nil && s.caret == nil,
                "\(String(describing: tip)) \(String(describing: dropped)) \(String(describing: s.caret))"
            )
        }

        do {
            editor.clear()
            editor.move(200, 200)
            editor.keys(["1"])
            editor.click(200, 200)
            s = editor.snapshot
            let g0 = s.atoms[0]
            editor.move(g0.point.x + 1, g0.point.y)
            editor.keys([" "])
            s = editor.snapshot
            let start = s.overlay.startDot
            let at = s.atoms.first { $0.id == g0.id }!
            report.verify(
                "a run started from hover shows the start dot",
                s.caret == nil && s.grow == 0
                    && abs((start?.point.x ?? -999) - at.point.x) < 0.5 * scale
                    && abs((start?.point.y ?? -999) - at.point.y) < 0.5 * scale,
                "\(String(describing: s.caret)) \(String(describing: start)) \(at.point) \(String(describing: s.grow))"
            )
        }

        editor.clear()
        editor.move(400, 300)
        editor.keys(["b", "e", "n", "z", "e", "n", "e", "Enter"])
        s = editor.snapshot
        report.verify(
            "K: a skeleton placed by Enter gets the focus",
            s.atoms.count == 6 && s.caret != nil && s.caret == s.atoms[0].id,
            "\(s.atoms.count) \(String(describing: s.caret))"
        )
        let f1 = s.caret!
        editor.keys([" ", "c", "o", "o", "h", "Enter"])
        s = editor.snapshot
        report.verify(
            "K: typing goes to the focus and the focus stays",
            s.labels == "COOH:1" && s.caret == f1,
            "\(s.labels) \(String(describing: s.caret))"
        )
        editor.keys(["ArrowRight"])
        s = editor.snapshot
        let f2 = s.caret
        report.verify(
            "K: an arrow key moves the focus to a neighbor",
            f2 != nil && f2 != f1 && s.bonds.contains {
                ($0.a == f1 && $0.b == f2) || ($0.a == f2 && $0.b == f1)
            },
            "\(String(describing: f1)) \(String(describing: f2))"
        )
        editor.keys([" ", "o", "a", "c", "Enter"])
        s = editor.snapshot
        report.verify(
            "K: aspirin substituents without the mouse",
            s.labels == "COOH:1 OAc:1" && s.atoms.count == 8,
            "\(s.labels) \(s.atoms.count)"
        )

        editor.clear()
        editor.move(300, 300)
        editor.keys(["b", "e", "n", "z", "e", "n", "e", "Enter"])
        s = editor.snapshot
        editor.keys([" ", "Enter"])
        s = editor.snapshot
        let hub0 = s.atoms.first { $0.degree == 3 }!
        editor.click(hub0.point.x, hub0.point.y)
        editor.keys([" ", "Enter"])
        s = editor.snapshot
        let hub = s.atoms.first { $0.degree == 4 }!
        let leaf = s.atoms.first { $0.degree == 1 }!
        var arrowIDs: [AtomID?] = []
        for key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"] {
            editor.click(hub.point.x, hub.point.y)
            editor.keys([key])
            arrowIDs.append(editor.snapshot.caret)
        }
        report.verify(
            "nav assign: four neighbors get four different arrows",
            arrowIDs.allSatisfy { $0 != nil }
                && Set(arrowIDs.compactMap { $0 }).count == 4
                && arrowIDs.compactMap { $0 }.allSatisfy { nbs(s, hub.id).contains($0) },
            "\(arrowIDs)"
        )
        let reachable = reachFrom(hub.id)
        report.verify(
            "nav assign: every atom of the molecule can be reached",
            reachable == s.atoms.count,
            "\(reachable) \(s.atoms.count)"
        )
        var hits: [AtomID?] = []
        for key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"] {
            editor.click(leaf.point.x, leaf.point.y)
            editor.keys([key])
            hits.append(editor.snapshot.caret)
        }
        report.verify(
            "nav assign: a lone neighbor answers to both arrows on its side",
            hits.filter { $0 == hub.id }.count >= 2,
            "\(hits)"
        )

        do {
            editor.clear()
            editor.move(60, 200)
            editor.keys(["1"])
            editor.click(60, 200)
            editor.click(200, 200)
            editor.click(200, 200)
            s = editor.snapshot
            let g0 = s.atoms.first { Int($0.point.x.rounded()) == 200 }!
            let far = s.atoms.filter { $0.point.x < 150 }.map(\.id)
            editor.click(g0.point.x, g0.point.y)
            editor.keys(["ArrowLeft"])
            s = editor.snapshot
            report.verify(
                "nav assign: an arrow with no bonded neighbor leads to an unbonded atom in its cone",
                s.caret.map { far.contains($0) } == true
                    && !nbs(s, g0.id).contains(where: { $0 == s.caret }),
                "\(far) \(String(describing: s.caret))"
            )
        }

        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys(["n", " ", " ", "o", "h", "Enter"])
            s = editor.snapshot
            report.verify(
                "cont on: n Space Space oh relabels the atom and grows from it",
                s.labels == "N:2 O:1" && s.atoms.count == 4,
                "\(s.labels) \(s.atoms.count)"
            )
            editor.undo()
            s = editor.snapshot
            report.verify(
                "cont on: one undo removes the whole run",
                s.labels == "" && s.atoms.count == 2,
                "\(s.labels) \(s.atoms.count)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "o", " ", "Enter"])
            s = editor.snapshot
            report.verify(
                "cont on: Space o Space grows an ether",
                s.labels == "O:2" && s.atoms.count == 4,
                "\(s.labels) \(s.atoms.count)"
            )
        }

        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys(["n"])
            s = editor.snapshot
            let sh1 = editor.shown(g0.id)
            editor.keys([" "])
            s = editor.snapshot
            let sh2 = editor.shown(g0.id)
            editor.keys(["Enter"])
            s = editor.snapshot
            let sh3 = editor.shown(g0.id)
            report.verify(
                "cont on: n shows NH2, and Space drops one H at once",
                ["NH2", "H2N"].contains(sh1) && ["NH", "HN"].contains(sh2)
                    && ["NH", "HN"].contains(sh3),
                "\(sh1) \(sh2) \(sh3)"
            )
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" "])
            s = editor.snapshot
            let sh4 = editor.shown(g0.id)
            report.verify(
                "a bond previewed from an existing N drops its H at once",
                sh4 == "N",
                sh4
            )
        }

        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "=", "o", " ", "o", "m", "e", "Enter"])
            s = editor.snapshot
            let o = s.atoms.first { $0.label == "O" }!
            let ome = s.atoms.first { $0.label == "OMe" }!
            let carbonID = nbs(s, o.id)[0]
            let points = nbs(s, carbonID).compactMap { id in s.atoms.first { $0.id == id } }
            let carbon = s.atoms.first { $0.id == carbonID }!
            let dirs = points.map {
                Int((atan2($0.point.y - carbon.point.y, $0.point.x - carbon.point.x) * 180 / .pi).rounded())
            }.sorted()
            let gaps = dirs.indices.map { index in
                ((dirs[(index + 1) % dirs.count] - dirs[index]) + 360) % 360
            }
            report.verify(
                "back free: Space =o Space ome writes an ester on the carbonyl carbon",
                o.degree == 1 && ome.degree == 1 && nbs(s, ome.id)[0] == carbonID
                    && carbon.degree == 3 && gaps.allSatisfy { $0 == 120 },
                "\(s.labels) \(gaps)"
            )
        }

        do {
            let (g0, _) = fresh()
            editor.keys([" ", "=", "o", " ", "o", "m", "e", "Enter"])
            s = editor.snapshot
            editor.undo()
            s = editor.snapshot
            report.verify(
                "back free: one undo removes the whole run",
                s.atoms.count == 2,
                "\(s.atoms.count)"
            )
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", "o", " ", "Enter"])
            s = editor.snapshot
            report.verify(
                "back free: Space o Space still grows an ether from the O",
                s.labels == "O:2" && s.atoms.count == 4,
                "\(s.labels) \(s.atoms.count)"
            )
            editor.undo()
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", "#", "n", " ", "Enter"])
            s = editor.snapshot
            let n = s.atoms.first { $0.label == "N" }
            let neighbour = n.flatMap { atom in nbs(s, atom.id).first }.flatMap { id in s.atoms.first { $0.id == id } }
            let g0Atom = s.atoms.first { $0.id == g0.id }
            report.verify(
                "back free: Space after #n skips the full nitrile carbon too",
                n?.degree == 1 && s.atoms.count == 5 && neighbour?.degree == 2 && g0Atom?.degree == 3,
                "\(s.labels) \(s.atoms.count)"
            )
            editor.undo()
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", " ", "Backspace", "Enter"])
            s = editor.snapshot
            report.verify(
                "back free: Backspace peels a linear run back to one bond",
                s.labels == "" && s.atoms.count == 3,
                "\(s.labels) \(s.atoms.count)"
            )
        }

        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "y"])
            s = editor.snapshot
            let beforeTyped = s.typed
            editor.keys([" "])
            s = editor.snapshot
            report.verify(
                "a bond symbol after a skeleton name is ignored",
                s.typed == beforeTyped && s.atoms.count == 2 && s.previewMode == "skeleton",
                "\(String(describing: beforeTyped)) \(String(describing: s.typed)) \(s.atoms.count) \(String(describing: s.previewMode))"
            )
        }

        do {
            let (g0, _) = fresh()
            editor.keys(["n", "ArrowRight", "ArrowLeft", "ArrowUp", "ArrowDown"])
            s = editor.snapshot
            report.verify(
                "grow ring: arrows do nothing while only a label is typed",
                s.typed == "n" && s.grow == nil && s.caret == g0.id,
                "\(String(describing: s.typed)) \(String(describing: s.grow)) \(String(describing: s.caret))"
            )
        }

        do {
            let (g0, _) = fresh()
            editor.keys([" ", " ", " "])
            s = editor.snapshot
            let auto = s.grow
            editor.keys(["ArrowLeft"])
            s = editor.snapshot
            let one = s.grow
            editor.keys(["ArrowLeft"])
            s = editor.snapshot
            let two = s.grow
            editor.keys(["ArrowLeft"])
            s = editor.snapshot
            report.verify(
                "grow ring: arrows step back from the tip along the run",
                auto == 2 && one == 1 && two == 0 && s.grow == 0 && s.caret == g0.id && s.atoms.count == 2,
                "\(String(describing: auto)) \(String(describing: one)) \(String(describing: two)) \(String(describing: s.grow)) \(String(describing: s.caret)) \(s.atoms.count)"
            )
        }

        do {
            let (_, gf) = fresh()
            editor.keys([" ", " ", " "])
            editor.keys(["ArrowLeft", "ArrowLeft"])
            editor.keys([" "])
            s = editor.snapshot
            let afterSp = s.grow
            editor.keys(["Backspace"])
            s = editor.snapshot
            let back1 = s.grow
            editor.keys(["Backspace"])
            s = editor.snapshot
            let back2 = s.grow
            report.verify(
                "grow ring: Space moves it to the new atom, Backspace puts it back and stops at an atom with a branch",
                afterSp == 3 && back1 == 0 && back2 == 0 && s.typed == "␣␣␣",
                "\(String(describing: afterSp)) \(String(describing: back1)) \(String(describing: back2)) \(String(describing: s.typed))"
            )
            editor.keys([" ", "Enter"])
            s = editor.snapshot
            report.verify(
                "grow ring: a bond typed after moving branches from that atom",
                s.atoms.count == 6 && s.atoms.filter { $0.degree == 3 }.count == 1
                    && s.caret != gf && s.atoms.first { $0.id == s.caret }?.degree == 1,
                "\(s.atoms.count) \(s.atoms.map(\.degree)) \(String(describing: s.caret))"
            )
            editor.undo()
            s = editor.snapshot
            report.verify(
                "grow ring: a branched run is one undo",
                s.atoms.count == 2,
                "\(s.atoms.count)"
            )
        }

        do {
            let (g0, _) = fresh()
            editor.keys([" ", "=", "o", " ", "o", "m", "e", "Enter"])
            s = editor.snapshot
            let ref = s.shape
            editor.undo()
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", "=", "o"])
            s = editor.snapshot
            let onO = s.grow
            editor.keys(["ArrowLeft"])
            s = editor.snapshot
            let toC = s.grow == 0
            editor.keys([" ", "o", "m", "e", "Enter"])
            s = editor.snapshot
            report.verify(
                "grow ring: stays on O while it is typed, and going back to C by hand gives the same ester",
                onO == 1 && toC && s.shape == ref,
                "\(String(describing: onO)) \(toC) \(s.shape) \(ref)"
            )
        }

        do {
            let (_, _) = fresh()
            editor.keys([" ", " "])
            s = editor.snapshot
            let at1 = s.grow == 1
            editor.keys(["ArrowLeft"])
            s = editor.snapshot
            let at0 = s.grow == 0
            editor.keys(["o"])
            s = editor.snapshot
            let t1 = s.typed
            editor.keys(["ArrowUp"])
            s = editor.snapshot
            let atStart = s.grow == -1
            editor.keys(["n"])
            s = editor.snapshot
            let t2 = s.typed
            editor.keys(["ArrowDown"])
            s = editor.snapshot
            let back0 = s.grow == 0
            editor.keys(["ArrowRight"])
            s = editor.snapshot
            let back1 = s.grow == 1
            editor.keys(["c", "l", "Enter"])
            s = editor.snapshot
            report.verify(
                "letters go to the atom the ring is on",
                at1 && at0 && t1 == "␣o␣" && atStart && t2 == "n␣o␣" && back0 && back1
                    && s.labels == "Cl:1 N:2 O:2",
                "\(at1) \(at0) \(String(describing: t1)) \(atStart) \(String(describing: t2)) \(back0) \(back1) \(s.labels)"
            )
        }

        do {
            let g0 = placeBond()
            editor.click(g0.point.x, g0.point.y)
            editor.keys(["n", " ", "n", " "])
            s = editor.snapshot
            report.verify(
                "a preview label faces away from the bond that grows from it",
                s.previewLabels.first == "N" && s.previewShown.first == "HN",
                "\(s.previewLabels) \(s.previewShown)"
            )
        }

        do {
            let (g0, _) = fresh()
            editor.keys([" ", " "])
            editor.keys(["ArrowLeft", "ArrowUp"])
            s = editor.snapshot
            let onStart = s.grow == -1
            var stayed = s.caret == g0.id
            for key in ["ArrowRight", "ArrowLeft", "ArrowUp", "ArrowDown", "ArrowRight", "ArrowLeft"] {
                editor.keys([key])
                stayed = stayed && editor.snapshot.caret == g0.id
            }
            s = editor.snapshot
            report.verify(
                "grow ring: reaches the start atom and never leaves the run",
                onStart && (s.grow ?? -9) >= -1 && (s.grow ?? 9) <= 1
                    && s.caret == g0.id && s.atoms.count == 2 && stayed,
                "\(onStart) \(String(describing: s.grow)) \(String(describing: s.caret)) \(s.atoms.count)"
            )
        }

        do {
            _ = fresh()
            editor.keys([" ", "p", "y"])
            s = editor.snapshot
            let typed = s.typed
            let grow = s.grow
            for key in ["ArrowRight", "ArrowLeft", "ArrowUp", "ArrowDown"] {
                editor.keys([key])
            }
            s = editor.snapshot
            report.verify(
                "grow ring: arrows do nothing while the newest atom is a skeleton name",
                s.typed == typed && s.grow == grow && s.atoms.count == 2,
                "\(String(describing: typed)) \(String(describing: grow)) \(String(describing: s.typed)) \(String(describing: s.grow))"
            )
        }

        do {
            _ = fresh()
            editor.keys([" ", " ", "Escape"])
            s = editor.snapshot
            let e1 = [s.typed, s.grow.map(String.init)]
            editor.keys(["Escape"])
            s = editor.snapshot
            report.verify(
                "two marks: Esc sends the ring back to the start and keeps the run",
                e1[0] == "␣␣" && e1[1] == "-1" && s.typed == "␣␣" && s.grow == -1 && s.atoms.count == 2,
                "\(String(describing: e1)) \(String(describing: s.typed)) \(String(describing: s.grow)) \(s.atoms.count)"
            )
        }

        do {
            let g0 = placeBond()
            editor.click(g0.point.x, g0.point.y)
            editor.keys([" ", " ", "p", "h"])
            let g1 = editor.snapshot.grow
            editor.keys(["Escape"])
            s = editor.snapshot
            report.verify(
                "two marks: Esc does nothing while the newest atom is the name ph",
                g1 == 1 && s.grow == 1 && s.typed == "␣␣ph",
                "\(String(describing: g1)) \(String(describing: s.grow)) \(String(describing: s.typed))"
            )
        }

        do {
            let (g0, _) = fresh()
            editor.keys([" ", " ", "Escape", "o"])
            editor.undo()
            s = editor.snapshot
            let z1 = [s.typed, s.grow.map(String.init)]
            editor.undo()
            s = editor.snapshot
            let z2 = s.typed
            editor.undo()
            s = editor.snapshot
            report.verify(
                "two marks: Cmd+Z steps back one key, then leaves the run, and undoes nothing else",
                z1[0] == "␣␣" && z1[1] == "-1" && z2 == "␣" && s.typed == nil
                    && s.caret == g0.id && s.atoms.count == 2,
                "\(String(describing: z1)) \(String(describing: z2)) \(String(describing: s.typed)) \(String(describing: s.caret)) \(s.atoms.count)"
            )
        }

        do {
            var (_, gf1) = fresh()
            gf1 = editor.snapshot.caret
            editor.keys([" ", " ", "Enter"])
            s = editor.snapshot
            let endId = s.caret
            let endDeg = s.atoms.first { $0.id == s.caret }?.degree
            editor.undo()
            let r = fresh()
            _ = r
            let gf2 = editor.snapshot.caret
            editor.keys([" ", " ", "Escape", "Enter"])
            s = editor.snapshot
            let escId = s.caret
            let escN = s.atoms.count
            editor.undo()
            _ = fresh()
            let gf3 = editor.snapshot.caret
            editor.keys([" ", "o", "h", "Enter"])
            s = editor.snapshot
            report.verify(
                "two marks: Enter leaves the ring where it is",
                endId != gf1 && endDeg == 1 && escId == gf2 && escN == 4 && s.caret == gf3,
                "\(String(describing: endId)) \(String(describing: gf1)) \(String(describing: endDeg)) \(String(describing: escId)) \(String(describing: gf2)) \(escN) \(String(describing: s.caret)) \(String(describing: gf3))"
            )
        }

        do {
            let (_, gf) = fresh()
            editor.keys(["n", "Escape"])
            s = editor.snapshot
            report.verify(
                "two marks: Esc still drops a label that has no bond yet",
                s.typed == nil && s.caret == gf,
                "\(String(describing: s.typed)) \(String(describing: s.caret)) \(String(describing: gf))"
            )
        }

        do {
            editor.clear()
            editor.move(300, 300)
            editor.keys(["6"])
            editor.click(300, 300)
            editor.keys(["1"])
            s = editor.snapshot
            let r0 = s.atoms.max { $0.point.x < $1.point.x }!
            let n0 = s.atoms.count
            editor.click(r0.point.x, r0.point.y)
            editor.keys([" "])
            editor.keys(["Escape"])
            s = editor.snapshot
            let back = s.grow == -1
            editor.keys([" ", "Enter"])
            s = editor.snapshot
            let added = s.atoms.filter {
                $0.id != r0.id
                    && hypot($0.point.x - r0.point.x, $0.point.y - r0.point.y) < 60 * scale
                    && $0.degree == 1
            }
            let gap = added.count == 2
                ? hypot(added[0].point.x - added[1].point.x, added[0].point.y - added[1].point.y)
                : -1
            report.verify(
                "grow ring: a second bond from a ring atom does not land on the first",
                back && s.atoms.count == n0 + 2 && gap > 20 * scale,
                "\(back) \(s.atoms.count) \(n0) \(gap) \(added.map(\.point))"
            )
        }

        do {
            let (_, _) = fresh()
            editor.keys([" ", "c"])
            s = editor.snapshot
            let c1 = s.previewLabels.first
            editor.keys(["l"])
            s = editor.snapshot
            let c2 = s.previewLabels.first
            editor.keys(["Backspace", " "])
            s = editor.snapshot
            let c3 = s.previewLabels.joined(separator: "|")
            editor.keys(["Enter"])
            s = editor.snapshot
            let shownAfter = s.atoms.map(\.shown)
            _ = fresh()
            editor.keys([" ", "c", "Enter"])
            let onRing = editor.snapshot.atoms.map(\.shown)
            report.verify(
                "a lone c shows as C only while the ring is on it, and commits as a plain carbon",
                c1 == "C" && c2 == "Cl" && c3 == "|" && s.atoms.count == 4
                    && shownAfter.allSatisfy { $0.isEmpty } && onRing == ["", "", ""],
                "\(String(describing: c1)) \(String(describing: c2)) \(c3) \(s.atoms.count) \(shownAfter) \(onRing)"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let a = s.atoms[0]
            let b = s.atoms[1]
            func same(_ u: AtomView, _ v: AtomView) -> Bool {
                hypot(u.point.x - v.point.x, u.point.y - v.point.y) < 0.5 * scale
            }
            editor.move(a.point.x, a.point.y)
            editor.keys([" ", "ArrowRight", "Enter"])
            s = editor.snapshot
            let plain2 = s.atoms[2]
            editor.undo()
            editor.move(a.point.x, a.point.y)
            editor.keys([" ", "Period", "Enter"])
            s = editor.snapshot
            let dot = s.atoms[2]
            editor.undo()
            editor.move(a.point.x, a.point.y)
            editor.keys([" ", "Period", "Comma", "Enter"])
            s = editor.snapshot
            let dotComma = s.atoms[2]
            editor.undo()
            editor.move(a.point.x, a.point.y)
            editor.keys([" ", "Enter"])
            s = editor.snapshot
            let dflt = s.atoms[2]
            editor.undo()
            report.verify(
                "keys comma: . turns the growing bond, , turns it back, and a bare arrow leaves it",
                !same(dflt, dot) && same(dflt, dotComma) && same(dflt, plain2),
                "\(dflt.point) \(dot.point) \(dotComma.point) \(plain2.point)"
            )
            _ = b
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let a = s.atoms[0]
            let b = s.atoms[1]
            func angOf(_ snapshot: Snapshot) -> Double {
                let u = snapshot.atoms[0].point
                let v = snapshot.atoms[1].point
                return atan2(v.y - u.y, v.x - u.x) * 180 / .pi
            }
            let mid = Point2D(x: (a.point.x + b.point.x) / 2, y: (a.point.y + b.point.y) / 2)
            let a3 = angOf(s)
            let l3 = s.bonds[0].length
            editor.move(mid.x, mid.y)
            editor.keys(["Period"])
            s = editor.snapshot
            let a4 = angOf(s)
            editor.keys(["Period"], modifiers: [.shift])
            s = editor.snapshot
            let l4 = s.bonds[0].length
            editor.keys(["ArrowRight"], modifiers: [.shift])
            s = editor.snapshot
            let a5 = angOf(s)
            report.verify(
                "keys comma: on a bond . turns 1 degree, Shift+. lengthens 1, Shift+arrow does nothing",
                abs(abs(a4 - a3) - 1) < 1e-3 && abs(l4 - l3 - 1) < 0.11 && abs(a5 - a4) < 1e-6,
                "\(a3) \(a4) \(a5) \(l3) \(l4)"
            )
        }

        do {
            _ = placeBond()
            s = editor.snapshot
            let a = s.atoms[0]
            let b = s.atoms[1]
            let mid = Point2D(x: (a.point.x + b.point.x) / 2, y: (a.point.y + b.point.y) / 2)
            let a0 = angle(a.point, b.point)
            editor.move(mid.x, mid.y)
            editor.keys(["ArrowRight"])
            s = editor.snapshot
            report.verify(
                "keys comma: a bare arrow on a bond turns or resizes nothing",
                angle(s.atoms[0].point, s.atoms[1].point) == a0 && s.caret == nil,
                "\(a0) \(angle(s.atoms[0].point, s.atoms[1].point)) \(String(describing: s.caret))"
            )
        }

        do {
            editor.clear()
            editor.move(200, 300)
            editor.down(200, 300)
            editor.move(200 + 36 * 4.4, 302)
            editor.up(200 + 36 * 4.4, 302)
            s = editor.snapshot
            let s0 = s
            let ids = s0.atoms.sorted { $0.point.x < $1.point.x }.map(\.id)
            func point(_ snapshot: Snapshot, _ index: Int) -> AtomView {
                snapshot.atoms.first { $0.id == ids[index] }!
            }
            func direction(_ snapshot: Snapshot, _ from: Int, _ to: Int) -> Double {
                let a = point(snapshot, from).point
                let b = point(snapshot, to).point
                return atan2(b.y - a.y, b.x - a.x) * 180 / .pi
            }
            func near(_ value: Double, _ target: Double, _ tolerance: Double) -> Bool {
                var delta = (value - target).truncatingRemainder(dividingBy: 360)
                if delta > 180 { delta -= 360 }
                if delta <= -180 { delta += 360 }
                return abs(delta) <= tolerance
            }
            let grab = Point2D(
                x: point(s0, 2).point.x + (point(s0, 3).point.x - point(s0, 2).point.x) * 0.62,
                y: point(s0, 2).point.y + (point(s0, 3).point.y - point(s0, 2).point.y) * 0.62
            )
            editor.move(grab.x, grab.y)
            editor.keys(["Period", "Period", "Period", "Period"], modifiers: [.option])
            s = editor.snapshot
            report.verify(
                "keys comma: Option+. turns a bond and keeps the direction beyond",
                near(direction(s, 2, 3), direction(s0, 2, 3) - 4, 0.01)
                    && near(direction(s, 3, 4), direction(s0, 3, 4), 0.01)
                    && point(s, 3).point.x > point(s0, 3).point.x,
                "\(direction(s, 2, 3) - direction(s0, 2, 3)) \(point(s, 3).point.x - point(s0, 3).point.x)"
            )
        }

        do {
            editor.clear()
            editor.move(200, 300)
            editor.down(200, 300)
            for step in 1...40 {
                let t = Double(step) / 40
                editor.move(200 + 30 * 5.2 * scale * t, 300 + 2 * scale * t)
            }
            editor.up(200 + 30 * 5.2 * scale, 300 + 2 * scale)
            editor.keys(["Escape"])
            s = editor.snapshot
            let byX = s.atoms.sorted { $0.point.x < $1.point.x }
            let a = byX[2]
            let b = byX[3]
            let nb0 = s.bonds.count
            editor.move(0.4 * a.point.x + 0.6 * b.point.x, 0.4 * a.point.y + 0.6 * b.point.y)
            for _ in 0..<20 { editor.keys(["Period"]) }
            let hoverAfterNudge = editor.snapshot.hover
            editor.keys(["Delete"])
            s = editor.snapshot
            report.verify(
                "keys comma: a nudged bond stays the hover target and Delete erases it",
                hoverAfterNudge == "bond" && s.bonds.count == nb0 - 1
                    && !s.bonds.contains { ($0.a == a.id && $0.b == b.id) || ($0.a == b.id && $0.b == a.id) },
                "\(hoverAfterNudge) \(s.bonds.count) \(nb0)"
            )
        }

        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "h", "Enter"])
            s = editor.snapshot
            report.verify(
                "ph tab: Space ph comes out as text first",
                s.labels == "Ph:1" && s.atoms.count == 3,
                "\(s.labels) \(s.atoms.count)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "h", "Tab", "Enter"])
            s = editor.snapshot
            report.verify(
                "ph tab: one Tab turns it into the ring",
                s.rings == [6] && s.atoms.count == 8 && s.labels == "",
                "\(s.rings) \(s.atoms.count) \(s.labels)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "h", "Tab", "Tab", "Enter"])
            s = editor.snapshot
            report.verify(
                "ph tab: a second Tab returns to text",
                s.labels == "Ph:1" && s.atoms.count == 3,
                "\(s.labels) \(s.atoms.count)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "y", "Enter"])
            s = editor.snapshot
            report.verify(
                "ph tab: Space py comes out as the ring first",
                s.rings == [6] && s.labels == "N:2",
                "\(s.rings) \(s.labels)"
            )
        }
        do {
            editor.clear()
            editor.keys(["1"])
            editor.move(220, 250)
            editor.keys(["p", "h", "Enter"])
            let afterReturn = editor.snapshot.atoms.count
            editor.clear()
            editor.move(220, 250)
            editor.keys(["p", "h"])
            editor.click(220, 250)
            s = editor.snapshot
            report.verify(
                "ph tab: ph on empty canvas is not a skeleton name",
                afterReturn == 0 && s.atoms.count == 2 && s.rings.isEmpty,
                "\(afterReturn) \(s.atoms.count) \(s.rings)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "y"])
            editor.keys(["Tab"], modifiers: [.shift])
            editor.keys(["Enter"])
            s = editor.snapshot
            report.verify(
                "ph tab: Shift+Tab on py gives the text Py",
                s.labels == "Py:1" && s.atoms.count == 3,
                "\(s.labels) \(s.atoms.count)"
            )
        }

        // Page only: DOM focus does not exist in the Swift editor, which asserts instead that Tab with nothing typed changes nothing.
        do {
            editor.clear()
            editor.click(353, 365)
            let before = editor.snapshot.shape
            editor.keys(["Tab"], modifiers: [.shift])
            editor.keys(["Enter"])
            let after1 = editor.snapshot.shape
            editor.keys(["Tab"], modifiers: [.shift])
            editor.keys(["Tab"], modifiers: [.shift])
            editor.keys(["Enter"])
            editor.keys(["Tab", "Enter"])
            s = editor.snapshot
            report.verify(
                "page only: Tab and Shift+Tab with nothing typed keep the canvas focus and change nothing",
                !before.isEmpty && after1 == before && s.shape == before && s.typed == nil,
                "\(before) | \(after1) | \(s.shape) | \(String(describing: s.typed))"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "i", "n", "d", "o", "l", "e", "Enter"])
            s = editor.snapshot
            report.verify(
                "ph tab: indole attaches at position 1 first",
                s.labels == "N:3" && s.atoms.count == 11,
                "\(s.labels) \(s.atoms.count)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "i", "n", "d", "o", "l", "e", "Tab", "Tab", "Enter"])
            s = editor.snapshot
            let n = s.atoms.first { $0.label == "N" }!
            let ringAtom = nbs(s, g0.id).first { $0 != s.atoms[1].id }!
            let viaC2 = nbs(s, ringAtom).contains { id in
                id != g0.id && nbs(s, id).contains(n.id)
                    && s.atoms.first { $0.id == id }?.degree == 2
            }
            report.verify(
                "ph tab: two Tabs reach position 3",
                n.degree == 2 && !nbs(s, ringAtom).contains(n.id) && viaC2
                    && s.atoms.first { $0.id == ringAtom }?.degree == 3,
                "\(n.degree) \(ringAtom) \(viaC2)"
            )
        }
        do {
            _ = placeBond()
            let g0 = editor.snapshot.atoms[0]
            editor.move(g0.point.x, g0.point.y)
            editor.keys([" ", "p", "y", "Enter"])
            s = editor.snapshot
            let n = s.atoms.first { $0.label == "N" }!
            let ringAtom = nbs(s, g0.id).first { $0 != s.atoms[1].id }!
            report.verify(
                "ph tab: py attaches at position 2 first",
                nbs(s, ringAtom).contains(n.id),
                "\(ringAtom) \(n.id)"
            )
        }
        // ---- A held gesture and typed input stay live together
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            s = editor.snapshot
            let moved = s.atoms.first { $0.id == g0.id }!
            editor.keys(["n"])
            s = editor.snapshot
            let typed = s.typed
            let atKey = s.atoms.first { $0.id == g0.id }!
            editor.move(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let followed = s.atoms.first { $0.id == g0.id }!
            editor.up(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let released = s.atoms.first { $0.id == g0.id }!
            editor.keys(["Enter"])
            s = editor.snapshot
            let named = s.atoms.first { $0.id == g0.id }!
            editor.undo()
            s = editor.snapshot
            let undo1 = s.atoms.first { $0.id == g0.id }!
            editor.undo()
            s = editor.snapshot
            let undo2 = s.atoms.first { $0.id == g0.id }
            report.verify(
                "a letter during a held move keeps the move and its undo step",
                typed == "n"
                    && tick(atKey.point.x) == tick(moved.point.x) && tick(atKey.point.y) == tick(moved.point.y)
                    && tick(followed.point.x) == tick(g0.point.x) - 24 && tick(followed.point.y) == tick(g0.point.y) + 30
                    && tick(released.point.x) == tick(followed.point.x) && tick(released.point.y) == tick(followed.point.y)
                    && named.label == "N" && undo1.label == "C"
                    && tick(undo1.point.x) == tick(followed.point.x) && tick(undo1.point.y) == tick(followed.point.y)
                    && undo2.map { tick($0.point.x) == tick(g0.point.x) && tick($0.point.y) == tick(g0.point.y) } == true,
                "\(String(describing: typed)) \(moved.point) \(atKey.point) \(followed.point) \(released.point) \(named.label) \(undo1.point) \(String(describing: undo2?.point))"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.option])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            s = editor.snapshot
            let copy = s.atoms.first {
                $0.id != g0.id && tick($0.point.x) == tick(g0.point.x) - 14 && tick($0.point.y) == tick(g0.point.y) + 22
            }!
            editor.keys([" "])
            s = editor.snapshot
            let typed = s.typed
            let atKey = s.atoms.count
            editor.move(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let copied = s.atoms.first { $0.id == copy.id }!
            editor.up(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let afterRelease = s.atoms.count
            editor.keys(["Enter"])
            s = editor.snapshot
            let afterReturn = s.atoms.count
            editor.undo()
            s = editor.snapshot
            let afterUndo1 = s.atoms.count
            editor.undo()
            s = editor.snapshot
            let afterUndo2 = s.atoms.count
            editor.undo()
            s = editor.snapshot
            let afterUndo3 = s.atoms.count
            report.verify(
                "a bond symbol during a held copy keeps the copy and grows a bond",
                typed == "␣" && atKey == 4
                    && tick(copied.point.x) == tick(g0.point.x) - 24 && tick(copied.point.y) == tick(g0.point.y) + 30
                    && afterRelease == 4 && afterReturn == 5
                    && afterUndo1 == 4 && afterUndo2 == 2 && afterUndo3 == 0,
                "\(String(describing: typed)) \(atKey) \(copied.point) \(afterRelease) \(afterReturn) \(afterUndo1) \(afterUndo2) \(afterUndo3)"
            )
        }
        do {
            _ = placeBond()
            s = editor.snapshot
            let bond = s.bonds[0]
            let a = s.atoms.first { $0.id == bond.a }!
            let b = s.atoms.first { $0.id == bond.b }!
            let mid = Point2D(x: (a.point.x + b.point.x) / 2, y: (a.point.y + b.point.y) / 2)
            editor.move(mid.x, mid.y)
            editor.down(mid.x, mid.y)
            editor.move(mid.x - 14, mid.y + 22)
            s = editor.snapshot
            let moved = s.atoms.first { $0.id == bond.a }!
            editor.keys(["n"])
            s = editor.snapshot
            let naming: String? = {
                if case .naming(let naming) = editor.state.mode { return naming.text }
                return nil
            }()
            let typed = s.typed
            let atKey = s.atoms.first { $0.id == bond.a }!
            editor.move(mid.x - 24, mid.y + 30)
            s = editor.snapshot
            let followed = s.atoms.first { $0.id == bond.a }!
            editor.up(mid.x - 24, mid.y + 30)
            editor.undo()
            s = editor.snapshot
            let u1 = s.atoms.first { $0.id == bond.a }
            let n1 = s.atoms.count
            editor.undo()
            s = editor.snapshot
            let n2 = s.atoms.count
            report.verify(
                "a letter during a held bond adjustment keeps the adjustment",
                naming == "n" && typed == nil
                    && tick(atKey.point.x) == tick(moved.point.x) && tick(atKey.point.y) == tick(moved.point.y)
                    && (tick(followed.point.x) != tick(moved.point.x) || tick(followed.point.y) != tick(moved.point.y))
                    && u1.map { tick($0.point.x) == tick(a.point.x) && tick($0.point.y) == tick(a.point.y) } == true
                    && n1 == 2 && n2 == 0,
                "\(String(describing: naming)) \(String(describing: typed)) \(moved.point) \(atKey.point) \(followed.point) \(String(describing: u1?.point)) \(n1) \(n2)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            editor.keys([" "])
            s = editor.snapshot
            let typed = s.typed
            let afterBond = s.atoms.count
            editor.keys(["Enter"])
            s = editor.snapshot
            let added = s.atoms.last!
            let afterReturn = s.atoms.count
            editor.move(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let followed = s.atoms.first { $0.id == g0.id }!
            let stayed = s.atoms.first { $0.id == added.id }!
            let n3 = s.atoms.count
            editor.up(g0.point.x - 24, g0.point.y + 30)
            editor.undo()
            s = editor.snapshot
            let n4 = s.atoms.count
            let at = s.atoms.first { $0.id == g0.id }!
            report.verify(
                "Return before release commits the run and the move carries on",
                typed == "␣" && afterBond == 2 && afterReturn == 3 && n3 == 3
                    && tick(followed.point.x) == tick(g0.point.x) - 24 && tick(followed.point.y) == tick(g0.point.y) + 30
                    && tick(stayed.point.x) == tick(added.point.x) && tick(stayed.point.y) == tick(added.point.y)
                    && n4 == 2 && tick(at.point.x) == tick(g0.point.x) && tick(at.point.y) == tick(g0.point.y),
                "\(String(describing: typed)) \(afterBond) \(afterReturn) \(followed.point) \(stayed.point) \(added.point) \(n3) \(n4) \(at.point)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            editor.keys(["Delete"])
            s = editor.snapshot
            let afterDelete = s.atoms.count
            editor.move(g0.point.x - 24, g0.point.y + 30)
            editor.up(g0.point.x - 24, g0.point.y + 30)
            editor.undo()
            s = editor.snapshot
            let u1 = s.atoms.count
            let p1 = s.atoms.first { $0.id == g0.id }!
            editor.undo()
            s = editor.snapshot
            let u2 = s.atoms.count
            let p2 = s.atoms.first { $0.id == g0.id }!
            report.verify(
                "Delete during a held move ends the move and erases in two undo steps",
                afterDelete == 0 && u1 == 2
                    && tick(p1.point.x) == tick(g0.point.x) - 14 && tick(p1.point.y) == tick(g0.point.y) + 22
                    && u2 == 2 && tick(p2.point.x) == tick(g0.point.x) && tick(p2.point.y) == tick(g0.point.y),
                "\(afterDelete) \(u1) \(p1.point) \(u2) \(p2.point)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            editor.keys(["n"])
            let typed = editor.snapshot.typed
            editor.keys(["Escape"])
            s = editor.snapshot
            let at = s.atoms.first { $0.id == g0.id }!
            let afterEscAtoms = s.atoms.count
            let afterEscTyped = s.typed
            let afterEscMode = editor.modeName
            editor.move(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let still = s.atoms.first { $0.id == g0.id }!
            editor.up(g0.point.x - 24, g0.point.y + 30)
            editor.undo()
            s = editor.snapshot
            report.verify(
                "Esc during a held move with a typed label drops the label and the move",
                typed == "n" && afterEscAtoms == 2
                    && tick(at.point.x) == tick(g0.point.x) && tick(at.point.y) == tick(g0.point.y)
                    && afterEscTyped == nil && afterEscMode == "idle"
                    && tick(still.point.x) == tick(g0.point.x) && tick(still.point.y) == tick(g0.point.y)
                    && s.atoms.count == 0,
                "\(String(describing: typed)) \(at.point) \(afterEscAtoms) \(String(describing: afterEscTyped)) \(afterEscMode) \(still.point) \(s.atoms.count)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            editor.keys([" "])
            s = editor.snapshot
            let spaceTyped = s.typed, spaceGrow = s.grow, spaceAtoms = s.atoms.count
            editor.keys(["Escape"])
            s = editor.snapshot
            let e1Typed = s.typed, e1Grow = s.grow
            let e1X = tick(s.atoms.first { $0.id == g0.id }!.point.x)
            editor.keys(["Escape"])
            s = editor.snapshot
            let e2Typed = s.typed, e2Grow = s.grow
            let e2X = tick(s.atoms.first { $0.id == g0.id }!.point.x)
            editor.move(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let followed = s.atoms.first { $0.id == g0.id }!
            editor.up(g0.point.x - 24, g0.point.y + 30)
            editor.keys(["Enter"])
            s = editor.snapshot
            let doneAtoms = s.atoms.count, doneBonds = s.bonds.count, doneTyped = s.typed
            editor.undo()
            s = editor.snapshot
            let u1Atoms = s.atoms.count
            let u1X = s.atoms.first { $0.id == g0.id }.map { tick($0.point.x) } ?? -999
            editor.undo()
            s = editor.snapshot
            let u2Atoms = s.atoms.count
            let u2X = s.atoms.first { $0.id == g0.id }.map { tick($0.point.x) } ?? -999
            report.verify(
                "Esc in a held move with a run and a bond moves the run caret and keeps the move",
                spaceTyped == "␣" && spaceGrow == 0 && spaceAtoms == 2
                    && e1Typed == "␣" && e1Grow == -1 && e1X == tick(g0.point.x) - 14
                    && e2Typed == "␣" && e2Grow == -1 && e2X == tick(g0.point.x) - 14
                    && tick(followed.point.x) == tick(g0.point.x) - 24 && tick(followed.point.y) == tick(g0.point.y) + 30
                    && doneAtoms == 3 && doneBonds == 2 && doneTyped == nil
                    && u1Atoms == 2 && u1X == tick(g0.point.x) - 24
                    && u2Atoms == 2 && u2X == tick(g0.point.x),
                "\(String(describing: spaceTyped)) \(String(describing: spaceGrow)) \(spaceAtoms) \(String(describing: e1Typed)) \(String(describing: e1Grow)) \(e1X) \(String(describing: e2Typed)) \(String(describing: e2Grow)) \(e2X) \(followed.point) \(doneAtoms) \(doneBonds) \(String(describing: doneTyped)) \(u1Atoms) \(u1X) \(u2Atoms) \(u2X)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.command])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            editor.keys(["n"])
            let typed = editor.snapshot.typed
            editor.undo()
            s = editor.snapshot
            let steppedTyped = s.typed
            let steppedX = tick(s.atoms.first { $0.id == g0.id }!.point.x)
            editor.move(g0.point.x - 24, g0.point.y + 30)
            s = editor.snapshot
            let followed = s.atoms.first { $0.id == g0.id }!
            editor.up(g0.point.x - 24, g0.point.y + 30)
            editor.undo()
            s = editor.snapshot
            let u1Atoms = s.atoms.count
            let u1X = tick(s.atoms.first { $0.id == g0.id }!.point.x)
            editor.undo()
            s = editor.snapshot
            report.verify(
                "undo during a held move with typed input steps back one key and keeps the move",
                typed == "n" && steppedTyped == nil && steppedX == tick(g0.point.x) - 14
                    && tick(followed.point.x) == tick(g0.point.x) - 24 && tick(followed.point.y) == tick(g0.point.y) + 30
                    && u1Atoms == 2 && u1X == tick(g0.point.x) && s.atoms.count == 0,
                "\(String(describing: typed)) \(String(describing: steppedTyped)) \(steppedX) \(followed.point) \(u1Atoms) \(u1X) \(s.atoms.count)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.option])
            editor.move(g0.point.x - 14, g0.point.y + 22)
            editor.send(.modifiers([]))
            editor.keys(["n"])
            let typed = editor.snapshot.typed
            editor.up(g0.point.x - 14, g0.point.y + 22)
            editor.keys(["Enter"])
            s = editor.snapshot
            let original = s.atoms.first { $0.id == g0.id }!
            let copy = s.atoms.first {
                $0.id != g0.id
                    && tick($0.point.x) == tick(g0.point.x) - 14 && tick($0.point.y) == tick(g0.point.y) + 22
            }!
            report.verify(
                "a letter after a held copy with the modifier released lands on the original",
                typed == "n" && original.label == "N"
                    && tick(original.point.x) == tick(g0.point.x) && tick(original.point.y) == tick(g0.point.y)
                    && copy.label == "C"
                    && tick(copy.point.x) == tick(g0.point.x) - 14 && tick(copy.point.y) == tick(g0.point.y) + 22,
                "\(String(describing: typed)) \(original.label) \(original.point) \(copy.label) \(copy.point)"
            )
        }
        do {
            let g0 = placeBond()
            editor.move(g0.point.x, g0.point.y)
            editor.down(g0.point.x, g0.point.y, modifiers: [.option])
            editor.send(.modifiers([]))
            editor.keys([" "])
            editor.keys(["Enter"])
            s = editor.snapshot
            let added = s.atoms.last!
            let returnedAtoms = s.atoms.count, returnedBonds = s.bonds.count
            editor.move(g0.point.x - 14, g0.point.y + 22)
            s = editor.snapshot
            let draggedAtoms = s.atoms.count, draggedBonds = s.bonds.count
            let rawBonds = editor.state.document.molecules.reduce(0) { $0 + $1.bonds.count }
            let atAdded = s.atoms.filter {
                tick($0.point.x) == tick(added.point.x) && tick($0.point.y) == tick(added.point.y)
            }.count
            editor.up(g0.point.x - 14, g0.point.y + 22)
            editor.undo()
            s = editor.snapshot
            report.verify(
                "a held copy copies only the grabbed atoms and the bonds among them",
                returnedAtoms == 3 && returnedBonds == 2
                    && draggedAtoms == 5 && draggedBonds == 3 && rawBonds == 3
                    && atAdded == 1 && s.atoms.count == 2,
                "\(returnedAtoms) \(returnedBonds) \(draggedAtoms) \(draggedBonds) raw bonds \(rawBonds) \(added.point) \(atAdded) \(s.atoms.count)"
            )
        }
    }

    // MARK: - Helpers

    private func placeBond(_ x: Double = 200, _ y: Double = 200) -> AtomView {
        editor.clear()
        editor.move(x, y)
        editor.keys(["1"])
        editor.click(x, y)
        return editor.snapshot.atoms[0]
    }

    private func fresh(_ x: Double = 200, _ y: Double = 200) -> (g0: AtomView, gf: AtomID?) {
        let g0 = placeBond(x, y)
        editor.click(g0.point.x, g0.point.y)
        return (g0, editor.snapshot.caret)
    }

    private func reachFrom(_ start: AtomID) -> Int {
        var seen: Set<AtomID> = [start]
        var queue = [start]
        while let id = queue.popLast() {
            guard let atom = editor.snapshot.atoms.first(where: { $0.id == id }) else { continue }
            for key in ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"] {
                editor.click(atom.point.x, atom.point.y)
                editor.keys([key])
                if let caret = editor.snapshot.caret, !seen.contains(caret) {
                    seen.insert(caret)
                    queue.append(caret)
                }
            }
        }
        return seen.count
    }

    private func nbs(_ snapshot: Snapshot, _ id: AtomID) -> [AtomID] {
        snapshot.bonds.compactMap { bond in
            if bond.a == id { return bond.b }
            if bond.b == id { return bond.a }
            return nil
        }
    }

    private func driverPosition(_ id: AtomID) -> Point2D? {
        editor.snapshot.atoms.first { $0.id == id }?.point
    }

    /// A coordinate in prototype pixels, rounded as the prototype's state does.
    private func px(_ value: Double) -> Int {
        Int((value / scale).rounded())
    }

    /// A world coordinate rounded as the prototype's state does.
    private func tick(_ value: Double) -> Int {
        Int(value.rounded())
    }

    /// A bond length that rounds to the prototype's 34 px at one decimal.
    private func standardLength(_ length: Double) -> Bool {
        (length / scale * 10).rounded() == 340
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
    /// The label drawn at the atom, read from the production preview.
    var shown: String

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

private struct OverlayMark {
    var x: Double
    var y: Double
}

private struct Snapshot {
    var atoms: [AtomView]
    var bonds: [BondView]
    /// Ring sizes in the prototype's discovery order.
    var rings: [Int]
    /// The caret id as stored, even when its atom is gone.
    var caret: AtomID?
    var typing: String?
    var typed: String?
    var grow: Int?
    var startDot: StartDot?
    var overlay: EditorOverlay
    var previewMode: String?
    var previewLabels: [String]
    /// The label the canvas draws at each preview point.
    var previewShown: [String]
    var room: RoomPreview?
    var pen: Bool
    var rail: (candidates: Int, created: Int)?
    var tune: TunePreview?
    var hover: String

    var ringSizes: [Int] { rings.sorted() }

    var labels: String {
        atoms
            .filter { $0.label != "C" }
            .map { "\($0.label):\($0.degree)" }
            .sorted()
            .joined(separator: " ")
    }

    /// Labels and positions rounded in prototype pixels.
    var shape: String {
        let scale = DocumentEngine.structuralScale
        return atoms.map { "\($0.label)\(Int(($0.point.x / scale).rounded())),\(Int(($0.point.y / scale).rounded()))" }
            .sorted()
            .joined(separator: " ")
    }

    /// The single ring mark, wherever it came from: the document caret or a run.
    var ringMarks: [OverlayMark] {
        var marks: [OverlayMark] = []
        if let runCaret = overlay.runCaret {
            marks.append(OverlayMark(x: runCaret.point.x, y: runCaret.point.y))
        }
        if let caret = overlay.caret, let atom = atoms.first(where: { $0.id == caret }) {
            marks.append(OverlayMark(x: atom.point.x, y: atom.point.y))
        }
        return marks
    }
}

private final class EditorDriver {
    var state = EditorState()
    var zoom = 1.0

    var snapshot: Snapshot {
        let drawn = Editor.preview(state, zoom: zoom)
        let atoms = state.document.molecules.flatMap { molecule in
            molecule.atoms.map { atom in
                AtomView(
                    id: atom.id,
                    tokens: atom.tokens,
                    point: molecule.worldPosition(of: atom),
                    degree: molecule.degree(of: atom.id),
                    shown: drawn.label(of: atom.id, in: state.document)?.groups.map { $0.text + $0.sub }.joined() ?? ""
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
        let preview = Editor.preview(state, zoom: zoom)
        var previewMode: String?
        var previewLabels: [String] = []
        var previewShown: [String] = []
        switch preview.typed {
        case .replace:
            previewMode = "replace"
        case .sprout(_, let points, _, _, _, _, _):
            previewMode = "sprout"
            previewLabels = points.map { ($0.tokens ?? $0.echo ?? []).joined() }
            previewShown = points.map { $0.layout?.groups.map { $0.text + $0.sub }.joined() ?? "" }
        case .skeleton(_, _, _, _, let points, _, _, _, _, _):
            previewMode = "skeleton"
            previewLabels = points.map { ($0.tokens ?? $0.echo ?? []).joined() }
        default:
            break
        }
        let marks = Editor.overlayMarks(state, zoom: zoom)
        return Snapshot(
            atoms: atoms,
            bonds: bonds,
            rings: rings,
            caret: state.caret,
            typing: typingText,
            typed: typedText,
            grow: grow,
            startDot: marks.startDot,
            overlay: marks,
            previewMode: previewMode,
            previewLabels: previewLabels,
            previewShown: previewShown,
            room: preview.room,
            pen: isPenActive,
            rail: preview.pen.map { (candidates: $0.candidates.count, created: $0.createdCount) },
            tune: preview.tune,
            hover: state.hover.kindName
        )
    }


    var typingText: String? {
        guard case .typing(let typing) = state.mode else { return nil }
        let index = typing.caretIndex
        return index >= 0 ? typing.segments[index].text : typing.text
    }

    var typedText: String? {
        guard case .typing(let typing) = state.mode else { return nil }
        var result = typing.text
        for segment in typing.segments {
            let symbol: String
            switch segment.order {
            case .single: symbol = "␣"
            case .double: symbol = "="
            case .triple: symbol = "#"
            }
            result += symbol + segment.text
        }
        return result
    }

    var grow: Int? {
        guard case .typing(let typing) = state.mode, !typing.segments.isEmpty else { return nil }
        return typing.caretIndex
    }

    var hoverRing: [AtomID]? {
        if case .ring(let ids) = state.hover { return ids }
        return nil
    }

    var isPenActive: Bool {
        if case .pen = state.mode { return true }
        return false
    }

    var isTyping: Bool {
        if case .typing = state.mode { return true }
        return false
    }

    var modeName: String {
        switch state.gesture {
        case .grabbing: return "grabbing"
        case .tuning: return "tuning"
        case nil: break
        }
        switch state.mode {
        case .idle: return "idle"
        case .pressing: return "pressing"
        case .pen: return "pen"
        case .typing: return "typing"
        case .naming: return "naming"
        }
    }

    var tunePreview: TunePreview? { Editor.preview(state, zoom: zoom).tune }
    var roomPreview: RoomPreview? { Editor.preview(state, zoom: zoom).room }
    var hoverName: String { state.hover.kindName }

    /// The label drawn at an atom, read from the production preview.
    func shown(_ atomID: AtomID) -> String {
        snapshot.atoms.first { $0.id == atomID }?.shown ?? ""
    }

    /// Lets the run loop turn for a while, as the prototype case waits for a
    /// commit that must never come.
    func wait(_ seconds: Double) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    func send(_ event: EditorEvent) {
        Editor.handle(event, state: &state, zoom: zoom)
    }

    /// Moves in `steps` even moves from the last pointer position, as
    /// Puppeteer's `mouse.move(x, y, {steps})` does.
    func move(_ x: Double, _ y: Double, steps: Int = 1, modifiers: EditorModifiers = []) {
        let from = state.pointer.x > -900 ? state.pointer : Point2D(x: x, y: y)
        for step in 1...max(steps, 1) {
            let t = Double(step) / Double(max(steps, 1))
            let point = Point2D(x: from.x + (x - from.x) * t, y: from.y + (y - from.y) * t)
            send(.pointerMove(point: point, modifiers: modifiers))
        }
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
            if let event = keyEvent(key, modifiers: modifiers) {
                send(.key(event, modifiers: modifiers))
            }
        }
    }

    func undo() {
        send(.undo)
    }

    func clear() {
        send(.clear)
    }

    private func keyEvent(_ key: String, modifiers: EditorModifiers) -> EditorKey? {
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
        case "Tab": return .tab(shift: modifiers.contains(.shift))
        case "Comma": return .comma
        case "Period": return .period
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
