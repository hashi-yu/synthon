import Foundation
import SynthonCore

/// Editor behavior the prototype does not decide: redo, which exists only in
/// the app, and what the undo history and the release do after a cancel.
/// Coordinates are in points at zoom 1.
final class SwiftOnlyEditorChecks {
    let report = TestReporter()

    func runAll() -> Int32 {
        print("RUN  Swift-only editor behavior")
        report.run("redo with nothing to redo keeps the typing") {
            var run = Drive()
            run.click(200, 200)
            run.click(200, 200)
            run.keys([.letter("o"), .letter("m"), .letter("e")])
            let undoDepth = run.state.undoStack.count
            run.send(.redo)
            try self.report.equal(run.typed, "ome", "typing after redo")
            try self.report.equal(run.state.undoStack.count, undoDepth, "undo history")
            run.keys([.returnKey])
            try self.report.equal(run.labels, ["OMe"], "Return commits the typing")
        }
        report.run("redo with nothing to redo leaves a held pen and move alone") {
            var run = Drive()
            run.click(200, 200)
            run.press(200, 200)
            run.move(240, 220)
            let atoms = run.atomCount
            run.send(.redo)
            try self.report.equal(run.modeName, "pen", "pen after redo")
            try self.report.equal(run.atomCount, atoms, "atoms after redo")
            run.release(240, 220)
            run.press(200, 200, modifiers: [.command])
            run.move(230, 230)
            run.send(.redo)
            try self.report.equal(run.modeName, "grabbing", "move after redo")
        }
        report.run("redo during a pen cancels the pen first and keeps the redo") {
            var run = Drive()
            run.click(200, 200)
            run.click(400, 300)
            run.send(.undo)
            try self.report.equal(run.atomCount, 2, "atoms after undo")
            run.press(200, 200)
            run.move(240, 220)
            try self.report.equal(run.modeName, "pen", "pen")
            run.send(.redo)
            try self.report.equal(run.atomCount, 2, "the pen is taken back")
            try self.report.equal(run.state.redoStack.count, 1, "the redo is kept")
            run.release(240, 220)
            run.send(.redo)
            try self.report.equal(run.atomCount, 4, "the next redo brings the second bond back")
        }
        report.run("redo during a held molecule move ends it as a release would") {
            var run = Drive()
            run.click(200, 200)
            run.click(400, 300)
            run.send(.undo)
            let before = run.point(0)
            run.press(200, 200, modifiers: [.command])
            run.move(230, 240)
            let moved = run.point(0)
            run.send(.redo)
            try self.report.equal(run.modeName, "idle", "mode after redo")
            try self.report.equal(run.atomCount, 2, "the move commits and nothing is redone")
            try self.near(run.point(0), moved, "the moved atom stays")
            run.release(230, 240)
            run.send(.undo)
            try self.near(run.point(0), before, "undo takes back the move")
        }
        report.run("redo during a bond adjustment ends it as a release would") {
            var run = Drive()
            run.click(200, 200)
            run.click(400, 300)
            run.send(.undo)
            let mid = run.bondMidpoint
            let before = run.point(0)
            run.press(mid.x, mid.y)
            run.move(mid.x + 12, mid.y + 20)
            try self.report.equal(run.modeName, "tuning", "adjusting")
            let adjusted = run.point(0)
            run.send(.redo)
            try self.report.equal(run.modeName, "idle", "mode after redo")
            try self.report.equal(run.atomCount, 2, "the adjustment commits and nothing is redone")
            try self.near(run.point(0), adjusted, "the adjusted atom stays")
            run.send(.undo)
            try self.near(run.point(0), before, "undo takes back the adjustment")
        }
        report.run("a release after Esc on a bond adjustment changes nothing more") {
            var run = Drive()
            run.click(200, 200)
            let mid = run.bondMidpoint
            run.press(mid.x, mid.y)
            run.move(mid.x + 12, mid.y + 20)
            run.keys([.escape])
            let undoDepth = run.state.undoStack.count
            run.release(mid.x + 12, mid.y + 20)
            try self.report.equal(run.bondOrders, [.single], "bond order")
            try self.report.equal(run.state.undoStack.count, undoDepth, "undo history")
        }
        report.run("a release after Esc on a ring-tool drag places nothing") {
            var run = Drive()
            run.keys([.digit(6)])
            run.press(300, 300)
            run.move(340, 310)
            try self.report.equal(run.modeName, "pen", "drag")
            run.keys([.escape])
            run.release(340, 310)
            try self.report.equal(run.atomCount, 0, "atoms")
            try self.report.equal(run.state.undoStack.count, 0, "undo history")
        }
        report.run("Delete during a press on a bond adds one undo step and the release none") {
            var run = Drive()
            run.click(200, 200)
            let mid = run.bondMidpoint
            let undoDepth = run.state.undoStack.count
            run.press(mid.x, mid.y)
            run.keys([.forwardDelete])
            run.release(mid.x, mid.y)
            try self.report.equal(run.atomCount, 0, "atoms")
            try self.report.equal(run.state.undoStack.count, undoDepth + 1, "undo history")
            run.send(.undo)
            try self.report.equal(run.atomCount, 2, "one undo brings the bond back")
        }
        report.run("clear forgets a nudge, so a nudge key after it does not reach the old bond") {
            var run = Drive()
            run.click(200, 200)
            let mid = run.bondMidpoint
            run.move(mid.x, mid.y)
            run.keys([.period])
            run.send(.clear)
            run.keys("benzene".map { .letter($0) } + [.returnKey, .period])
            try self.report.equal(run.state.note, "", "note after the nudge key")
            try self.report.equal(run.atomCount, 6, "atoms")
        }
        report.run("undo during a held pen re-hits the hover target, so Delete reaches it") {
            var run = Drive()
            run.click(200, 200)
            let mid = run.bondMidpoint
            run.press(200, 200)
            run.move(mid.x, mid.y)
            run.send(.undo)
            try self.report.equal(run.state.hover.kindName, "bond", "hover after undo")
            run.keys([.forwardDelete])
            run.release(mid.x, mid.y)
            try self.report.equal(run.atomCount, 0, "Delete erases the hovered bond")
        }
        report.run("redo with nothing to redo during a held bond adjustment keeps the adjustment") {
            var run = Drive()
            run.click(200, 200)
            let mid = run.bondMidpoint
            let before = run.point(0)
            run.press(mid.x, mid.y)
            run.move(mid.x + 12, mid.y + 20)
            let undoDepth = run.state.undoStack.count
            let adjusted = run.point(0)
            try self.report.equal(run.state.redoStack.count, 0, "nothing to redo")
            run.send(.redo)
            try self.report.equal(run.modeName, "tuning", "adjustment after redo")
            try self.report.equal(run.atomCount, 2, "atoms after redo")
            try self.near(run.point(0), adjusted, "the adjusted atom stays")
            try self.report.equal(run.state.undoStack.count, undoDepth, "undo history")
            run.release(mid.x + 12, mid.y + 20)
            run.send(.undo)
            try self.near(run.point(0), before, "undo takes back the adjustment")
        }
        report.run("a typed run hides the reaction handle while Shift is down") {
            var run = Drive()
            run.click(200, 200)
            run.click(200, 200)
            run.move(run.handleCenter.x, run.handleCenter.y)
            run.send(.modifiers([.shift]))
            try self.report.equal(run.hitAtHandle, "reactionHandle", "nothing in progress shows the handle")
            run.send(.key(.letter("n"), modifiers: [.shift]))
            try self.report.equal(run.modeName, "typing", "mode")
            try self.report.check(run.state.hover.kindName != "reactionHandle", "stale handle hover \(run.state.hover.kindName)")
            try self.report.check(run.hitAtHandle != "reactionHandle", "hit \(run.hitAtHandle)")
        }
        report.run("a skeleton name hides the reaction handle while Shift is down") {
            var run = Drive()
            run.click(200, 200)
            run.move(run.handleCenter.x, run.handleCenter.y)
            run.send(.modifiers([.shift]))
            run.send(.key(.letter("p"), modifiers: [.shift]))
            try self.report.equal(run.modeName, "naming", "mode")
            try self.report.check(run.state.hover.kindName != "reactionHandle", "stale handle hover \(run.state.hover.kindName)")
            try self.report.check(run.hitAtHandle != "reactionHandle", "hit \(run.hitAtHandle)")
        }
        report.run("a held pen hides the reaction handle while Shift is down") {
            var run = Drive()
            run.click(200, 200)
            run.press(200, 200)
            run.move(260, 170)
            try self.report.equal(run.modeName, "pen", "mode")
            run.send(.modifiers([.shift]))
            try self.report.check(run.hitAtHandle != "reactionHandle", "hit \(run.hitAtHandle)")
        }
        report.run("a held molecule move or copy hides the reaction handle while Shift is down") {
            var run = Drive()
            run.click(200, 200)
            run.press(200, 200, modifiers: [.command])
            run.move(240, 230)
            try self.report.equal(run.modeName, "grabbing", "move mode")
            run.send(.modifiers([.shift]))
            try self.report.check(run.hitAtHandle != "reactionHandle", "move hit \(run.hitAtHandle)")
            run.release(240, 230)
            guard let moved = run.point(0) else { throw CheckFailure("no atom after the move") }
            run.press(moved.x, moved.y, modifiers: [.option])
            run.move(moved.x + 30, moved.y + 30)
            try self.report.equal(run.modeName, "grabbing", "copy mode")
            run.send(.modifiers([.shift]))
            try self.report.check(run.hitAtHandle != "reactionHandle", "copy hit \(run.hitAtHandle)")
        }
        report.run("a held bond adjustment hides the reaction handle while Shift is down") {
            var run = Drive()
            run.click(200, 200)
            let mid = run.bondMidpoint
            run.press(mid.x, mid.y)
            run.move(mid.x + 12, mid.y + 20)
            try self.report.equal(run.modeName, "tuning", "mode")
            run.send(.modifiers([.shift]))
            try self.report.check(run.hitAtHandle != "reactionHandle", "hit \(run.hitAtHandle)")
        }
        report.run("Shift shows and hits the handle during a plain press") {
            var run = Drive()
            run.click(200, 200)
            let handle = run.handleCenter
            run.press(handle.x, handle.y)
            run.send(.modifiers([.shift]))
            try self.report.equal(run.modeName, "pressing", "plain press")
            try self.report.check(run.state.reactionHandleVisible, "visible during press")
            try self.report.equal(run.hitAtHandle, "reactionHandle", "click target")
        }
        for input in ["typing", "naming"] {
            for key in [EditorKey.escape, .backspace, .forwardDelete] {
                for placement in [1, 6] {
                    report.run("\(key) restores the handle after \(input) with placement \(placement)") {
                        var run = Drive()
                        run.click(200, 200)
                        if input == "typing" { run.click(200, 200) }
                        run.keys([.digit(placement)])
                        let handle = run.handleCenter
                        run.move(handle.x, handle.y)
                        run.send(.modifiers([.shift]))
                        run.send(.key(.letter("p"), modifiers: [.shift]))
                        try self.report.equal(run.modeName, input, "input mode")
                        run.send(.key(key, modifiers: [.shift]))
                        try self.report.equal(run.modeName, "idle", "input ended")
                        let hit = Editor.hit(run.state, at: handle, zoom: 1)
                        try self.report.equal(hit.kindName, "reactionHandle", "click target")
                        try self.report.equal(run.state.hover, hit, "hover after input")
                        let preview = Editor.preview(run.state, zoom: 1)
                        try self.report.check(preview.ringPlan == nil, "ring ghost over handle")
                        try self.report.check(!preview.hint.contains("Click to place"), "hint: \(preview.hint)")
                    }
                }
            }
        }
        // A press 4 pt off the first bond of a chain, inside the molecule's box.
        // A 4.5 pt step keeps it a press but leaves the bond's 6 pt zone, so with
        // Shift the handle shows and hits there. A further drag adjusts the bond.
        // Keys during the press or the adjustment still act on the pressed bond.
        for shiftAtPress in [true, false] {
            let when = shiftAtPress ? "Shift held from the press" : "Shift pressed after the press began"
            report.run("Delete during a press on a bond erases that bond with \(when)") {
                var run = Drive()
                let before = try run.shiftPress(shiftAtPress: shiftAtPress)
                run.send(.key(.forwardDelete, modifiers: [.shift]))
                try run.expectPressedBondErased(self.report, undoBefore: before, steps: 1)
            }
            report.run("Delete during a bond adjustment erases the adjusted bond with \(when)") {
                var run = Drive()
                let before = try run.shiftAdjust(shiftAtPress: shiftAtPress, self.report)
                try self.report.check(run.state.caret != nil, "the chain leaves a caret on its tip")
                run.send(.key(.forwardDelete, modifiers: [.shift]))
                try run.expectPressedBondErased(self.report, undoBefore: before, steps: 2)
            }
        }
        report.run("Delete during a Shift bond adjustment with no caret erases the adjusted bond") {
            var run = Drive()
            run.drawChain()
            run.keys([.escape])
            try self.report.check(run.state.caret == nil, "Esc drops the caret")
            let before = try run.shiftAdjust(shiftAtPress: true, self.report, drawn: true)
            run.send(.key(.forwardDelete, modifiers: [.shift]))
            try run.expectPressedBondErased(self.report, undoBefore: before, steps: 2)
        }
        for (key, sign) in [(EditorKey.period, -1.0), (.comma, 1.0)] {
            report.run("\(key) turns the bond adjusted after Shift showed the handle") {
                var run = Drive()
                _ = try run.shiftAdjust(shiftAtPress: true, self.report)
                let start = try run.adjustedBond()
                run.send(.modifiers([]))
                run.keys([key, key])
                let end = try run.adjustedBond()
                try self.report.close(end.length, start.length, accuracy: 0.05, "length")
                try self.report.close((end.angle - start.angle) * sign, 2, accuracy: 0.2, "turn in degrees")
            }
        }
        report.run("Shift+. lengthens the bond adjusted after Shift showed the handle") {
            var run = Drive()
            _ = try run.shiftAdjust(shiftAtPress: true, self.report)
            let start = try run.adjustedBond()
            run.send(.key(.period, modifiers: [.shift]))
            run.send(.key(.period, modifiers: [.shift]))
            let end = try run.adjustedBond()
            try self.report.close(end.length - start.length, 2, accuracy: 0.2, "length change")
            try self.report.close(end.angle, start.angle, accuracy: 0.05, "angle")
        }
        // The canvas sees no pointer moves while its window is not key, so a
        // Command press can land away from the last hover. Shift showed the
        // handle there; the press starts a move on the atom under the pointer.
        report.run("Delete during a move pressed away from a handle hover keeps the move") {
            var run = Drive()
            run.click(200, 200)
            run.keys([.escape])
            let frame = DocumentEngine.reactionHandleFrame(for: run.state.document.molecules[0])
            run.send(.pointerMove(point: Point2D(x: frame.midX, y: frame.midY), modifiers: [.shift]))
            guard let atom = run.point(0) else { throw CheckFailure("no atom") }
            run.send(.pointerDown(point: atom, button: .left, modifiers: [.command]))
            try self.report.equal(run.modeName, "grabbing", "the press starts a move")
            let undoBefore = run.state.undoStack.count
            run.send(.key(.forwardDelete, modifiers: []))
            try self.report.equal(run.modeName, "grabbing", "the move goes on")
            try self.report.equal(run.atomCount, 2, "atoms")
            try self.report.equal(run.state.undoStack.count, undoBefore, "undo depth")
        }
        return report.finish()
    }

    private func near(_ point: Point2D?, _ expected: Point2D?, _ what: String) throws {
        guard let point, let expected else { throw CheckFailure("\(what) missing") }
        try report.check(point.distance(to: expected) < 1e-6, "\(what) at \(point), expected \(expected)")
    }
}

private struct Drive {
    var state = EditorState()

    mutating func send(_ event: EditorEvent) {
        Editor.handle(event, state: &state, zoom: 1)
    }

    mutating func move(_ x: Double, _ y: Double) {
        send(.pointerMove(point: Point2D(x: x, y: y), modifiers: []))
    }

    mutating func press(_ x: Double, _ y: Double, modifiers: EditorModifiers = []) {
        move(x, y)
        send(.pointerDown(point: Point2D(x: x, y: y), button: .left, modifiers: modifiers))
    }

    mutating func release(_ x: Double, _ y: Double) {
        send(.pointerUp(point: Point2D(x: x, y: y), button: .left, modifiers: []))
    }

    mutating func click(_ x: Double, _ y: Double) {
        press(x, y)
        release(x, y)
    }

    mutating func keys(_ list: [EditorKey]) {
        for key in list { send(.key(key, modifiers: [])) }
    }

    var atomCount: Int { state.document.molecules.flatMap(\.atoms).count }

    var bondOrders: [BondOrder] { state.document.molecules.flatMap(\.bonds).map(\.order) }

    var labels: [String] { state.document.molecules.flatMap(\.atoms).compactMap { $0.tokens?.joined() } }

    /// An atom's position in document order.
    func point(_ index: Int) -> Point2D? {
        let points = state.document.molecules.flatMap { molecule in molecule.atoms.map { molecule.worldPosition(of: $0) } }
        return points.indices.contains(index) ? points[index] : nil
    }

    /// The midpoint of the first bond of the first molecule.
    var bondMidpoint: Point2D {
        guard let molecule = state.document.molecules.first, let bond = molecule.bonds.first,
              let a = molecule.worldPosition(of: bond.a), let b = molecule.worldPosition(of: bond.b) else {
            return Point2D(x: -999, y: -999)
        }
        return Point2D(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    static let pressPoint = Point2D(x: 209.35307436087194, y: 207.9)
    static let stepPoint = Point2D(x: pressPoint.x, y: pressPoint.y + 4.5)
    static let dragPoint = Point2D(x: pressPoint.x, y: pressPoint.y + 31.5)

    /// A zigzag chain dragged from 200,200 to 320,200 in 4 pt steps.
    mutating func drawChain() {
        press(200, 200)
        for step in 1...30 { move(200 + Double(step) * 4, 200) }
        release(320, 200)
    }

    func pointerMove(_ point: Point2D, shift: Bool) -> EditorEvent {
        .pointerMove(point: point, modifiers: shift ? [.shift] : [])
    }

    /// Draws the chain, presses its first bond and steps 4.5 pt, with Shift
    /// either held from the press or pressed after the step. Returns the
    /// undo depth before the press.
    mutating func shiftPress(shiftAtPress: Bool, drawn: Bool = false) throws -> Int {
        if !drawn { drawChain() }
        let undoBefore = state.undoStack.count
        let modifiers: EditorModifiers = shiftAtPress ? [.shift] : []
        send(.pointerMove(point: Self.pressPoint, modifiers: modifiers))
        send(.pointerDown(point: Self.pressPoint, button: .left, modifiers: modifiers))
        send(pointerMove(Self.stepPoint, shift: shiftAtPress))
        if !shiftAtPress { send(.modifiers([.shift])) }
        guard modeName == "pressing" else { throw CheckFailure("the step ended the press: \(modeName)") }
        guard case .reactionHandle = Editor.hit(state, at: Self.stepPoint, zoom: 1) else {
            throw CheckFailure("the step is not over the handle")
        }
        return undoBefore
    }

    /// The same press, then a drag that turns it into a bond adjustment.
    mutating func shiftAdjust(shiftAtPress: Bool, _ report: TestReporter, drawn: Bool = false) throws -> Int {
        let undoBefore = try shiftPress(shiftAtPress: shiftAtPress, drawn: drawn)
        send(pointerMove(Self.dragPoint, shift: true))
        try report.equal(modeName, "tuning", "the drag adjusts the bond")
        return undoBefore
    }

    func atom(near x: Double, _ y: Double) -> Bool {
        state.document.molecules.contains { molecule in
            molecule.atoms.contains { molecule.worldPosition(of: $0).distance(to: Point2D(x: x, y: y)) < 4 }
        }
    }

    /// The pressed bond runs from the chain's start atom to the atom near
    /// 231,218. Erasing it prunes the start atom and keeps the tip.
    func expectPressedBondErased(_ report: TestReporter, undoBefore: Int, steps: Int) throws {
        try report.equal(modeName, "idle", "Delete ends the press or adjustment")
        try report.equal(atomCount, 4, "atoms")
        try report.equal(state.document.molecules.flatMap(\.bonds).count, 3, "bonds")
        try report.check(atom(near: 325, 200), "the caret tip at 325,200 stays")
        try report.check(atom(near: 231, 218), "the far end of the pressed bond stays")
        try report.check(!atom(near: 200, 200) && !atom(near: 198, 232), "the pressed bond's start atom is gone")
        try report.equal(state.undoStack.count, undoBefore + steps, "undo depth")
    }

    /// The length and angle in degrees of the bond from the atom near
    /// 231,218 to the start atom the adjustment moves.
    func adjustedBond() throws -> (length: Double, angle: Double) {
        let points = state.document.molecules.flatMap { molecule in molecule.atoms.map { molecule.worldPosition(of: $0) } }
        guard let pivot = points.first(where: { $0.distance(to: Point2D(x: 231, y: 218)) < 4 }),
              let moved = points.first(where: { $0.x < 215 }) else {
            throw CheckFailure("no adjusted bond")
        }
        let length = moved.distance(to: pivot)
        return (length, atan2(moved.y - pivot.y, moved.x - pivot.x) * 180 / .pi)
    }

    /// The centre of the first molecule's reaction handle.
    var handleCenter: Point2D {
        guard let molecule = state.document.molecules.first else {
            return Point2D(x: -999, y: -999)
        }
        let frame = DocumentEngine.reactionHandleFrame(for: molecule)
        return Point2D(x: frame.midX, y: frame.midY)
    }

    /// What the editor's hit test says at the handle's centre.
    var hitAtHandle: String {
        Editor.hit(state, at: handleCenter, zoom: 1).kindName
    }

    var typed: String? {
        guard case .typing(let typing) = state.mode else { return nil }
        return typing.text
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
}
