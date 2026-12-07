import Foundation
import SynthonCore

/// Behaviors the differential against `prototype/draw.html` found, with the
/// prototype's observed values as the expectation. Inputs and expectations
/// are in prototype pixels; the editor runs at 36/34 pt per pixel with the
/// zoom that gives both the same screen size.
final class PrototypeParityChecks {
    let report = TestReporter()

    func runAll() -> Int32 {
        print("RUN  prototype parity")
        report.run("B Space Space bends the second bond as the prototype does") {
            var run = Replay()
            run.click(200, 200)
            run.keys([.space, .space])
            try self.near(run.part(1), (229.445, 251), "second new atom")
            run.keys([.arrowLeft])
            try self.report.equal(run.runIndex, 0, "Left moves the run caret to the internal atom")
        }
        report.run("a skeleton grows from the parent of its own segment") {
            var run = Replay()
            run.click(200, 200)
            run.click(200, 200)
            run.keys([.space, .escape, .space, .letter("p"), .letter("y"), .returnKey])
            let nitrogen = try run.atom(labeled: "N")
            try self.near(nitrogen, (141.110, 200), "pyridine nitrogen")
        }
        report.run("a root preview label faces away from the start atom") {
            var run = Replay()
            run.click(200, 200)
            run.keys([.space, .comma, .letter("o")])
            try self.report.equal(run.partLabel(0), "HO", "the oxygen on the left of its start atom")
        }
        report.run("a lone c typed at the start atom relabels it to carbon") {
            var run = Replay()
            run.click(200, 200)
            run.click(200, 200)
            run.keys([.letter("y"), .returnKey, .letter("c"), .space])
            try self.report.equal(run.startLabel, "C", "preview at the start")
            run.keys([.returnKey])
            try self.report.equal(run.labels, [String](), "committed labels")
        }
        report.run("Esc while the newest atom is a skeleton name keeps the run caret") {
            var run = Replay()
            run.click(200, 200)
            run.keys([.space, .letter("p"), .letter("y"), .escape])
            try self.report.equal(run.runIndex, 0, "run caret")
        }
        report.run("a skeleton name off the newest atom is text and does not block a bond") {
            var run = Replay()
            run.click(200, 200)
            run.keys([.space, .escape, .letter("p"), .letter("y"), .space])
            try self.report.equal(run.runIndex, 1, "run caret on the new branch")
            run.keys([.returnKey])
            try self.report.equal(run.labels, ["PY"], "committed labels")
        }
        report.run("the alternative dot sits where the prototype draws it") {
            var run = Replay()
            run.keys([.digit(6), .digit(6)])
            run.click(300, 240)
            run.click(300, 206)
            run.keys([.space, .returnKey])
            run.click(300, 206)
            run.keys([.space])
            let dots = run.alternatives
            try self.report.equal(dots.count, 1, "alternative dots")
            try self.near(dots.first, (329.445, 189), "alternative dot")
        }
        report.run("Shift with a still pointer shows and hides the reaction handle") {
            var run = Replay()
            run.click(200, 200)
            guard let molecule = run.state.document.molecules.first else { throw CheckFailure("no molecule") }
            let frame = DocumentEngine.reactionHandleFrame(for: molecule)
            run.send(.pointerMove(point: frame.center, modifiers: []))
            try self.report.equal(run.state.hover.kindName, "none", "before Shift")
            run.send(.modifiers([.shift]))
            try self.report.equal(run.state.hover.kindName, "reactionHandle", "Shift down")
            run.send(.modifiers([]))
            try self.report.equal(run.state.hover.kindName, "none", "Shift up")
        }
        report.run("a nudge, Delete, undo, then a nudge starts afresh on the bond under the pointer") {
            var run = Replay()
            run.click(200, 200)
            run.move(214.72, 191.5)
            run.keys([.period, .forwardDelete])
            try self.report.equal(run.state.hover.kindName, "stamp:free", "hover after Delete")
            run.send(.undo)
            try self.report.equal(run.state.hover.kindName, "bond", "hover after undo")
            run.keys([.period])
            try self.near(run.atomPoint(0), (200.30, 200.51), "atom the first nudge moved")
            try self.near(run.atomPoint(1), (229.75, 183.51), "atom the second nudge moves")
            run.send(.undo)
            try self.near(run.atomPoint(1), (229.445, 183), "undo takes back the second nudge only")
        }
        report.run("Esc on an empty-canvas drag keeps the press, so the held drag goes on") {
            var run = Replay()
            run.press(300, 300)
            run.held(330, 310)
            run.held(360, 320)
            run.keys([.escape])
            try self.report.equal(run.state.document.molecules.flatMap(\.atoms).count, 0, "atoms after Esc")
            run.held(380, 330)
            run.held(400, 340)
            run.release(400, 340)
            let molecules = run.state.document.molecules
            try self.report.equal(molecules.flatMap(\.atoms).count, 5, "atoms after the drag goes on")
            try self.report.equal(molecules.flatMap(\.bonds).count, 4, "bonds after the drag goes on")
        }
        report.run("Esc on a bond adjustment keeps the press, so the held drag adjusts again") {
            var run = Replay()
            run.click(200, 200)
            run.press(214.72, 191.5)
            run.held(226.72, 211.5)
            run.keys([.escape])
            try self.near(run.atomPoint(0), (200, 200), "Esc puts the bond back")
            run.held(240, 220)
            run.held(250, 230)
            run.release(250, 230)
            try self.near(run.atomPoint(0), (235.28, 238.5), "the held drag adjusts again")
        }
        report.run("Esc on a press on a bond leaves the click to the release") {
            var run = Replay()
            run.click(200, 200)
            run.press(214.72, 191.5)
            run.keys([.escape])
            run.release(214.72, 191.5)
            try self.report.equal(run.state.document.molecules.flatMap(\.bonds).map(\.order), [.double], "bond order")
        }
        report.run("Esc on a molecule move that never started re-hits the hover target") {
            var run = Replay()
            run.click(200, 200)
            run.press(200, 210.5, modifiers: [.command])
            run.held(200, 213.4)
            try self.report.equal(run.state.hover.kindName, "atom", "hover while held")
            run.keys([.escape])
            try self.report.equal(run.state.hover.kindName, "none", "hover after Esc")
            run.keys([.forwardDelete])
            run.release(200, 213.4)
            try self.report.equal(run.state.document.molecules.flatMap(\.atoms).count, 2, "Delete erases nothing")
        }
        report.run("Shift while typing does not show the reaction handle") {
            var run = Replay()
            run.click(200, 200)
            run.click(200, 200)
            run.keys([.letter("o")])
            guard let molecule = run.state.document.molecules.first else { throw CheckFailure("no molecule") }
            let frame = DocumentEngine.reactionHandleFrame(for: molecule)
            run.send(.pointerMove(point: frame.center, modifiers: []))
            try self.report.equal(run.state.hover.kindName, "none", "before Shift")
            run.send(.modifiers([.shift]))
            try self.report.equal(run.state.hover.kindName, "none", "Shift down while typing")
            try self.report.check(
                Editor.hit(run.state, at: frame.center, zoom: 1).kindName != "reactionHandle",
                "hit while typing"
            )
            run.send(.modifiers([]))
            try self.report.equal(run.state.hover.kindName, "none", "Shift up while typing")
            guard case .typing = run.state.mode else { throw CheckFailure("typing ended") }
            run.keys([.returnKey])
            run.send(.modifiers([.shift]))
            try self.report.equal(run.state.hover.kindName, "reactionHandle", "Shift down with nothing in progress")
        }
        return report.finish()
    }

    private func near(_ point: Point2D?, _ expected: (Double, Double), _ what: String) throws {
        guard let point else { throw CheckFailure("\(what) missing") }
        let x = point.x / Replay.scale
        let y = point.y / Replay.scale
        try report.check(
            abs(x - expected.0) < 0.01 && abs(y - expected.1) < 0.01,
            "\(what) at (\(x), \(y)) px, prototype (\(expected.0), \(expected.1))"
        )
    }
}

private struct Replay {
    static let scale = 36.0 / 34
    var state = EditorState()
    let zoom = 34.0 / 36

    mutating func send(_ event: EditorEvent) {
        Editor.handle(event, state: &state, zoom: zoom)
    }

    mutating func click(_ x: Double, _ y: Double) {
        let point = Point2D(x: x * Self.scale, y: y * Self.scale)
        send(.pointerMove(point: point, modifiers: []))
        send(.pointerDown(point: point, button: .left, modifiers: []))
        send(.pointerUp(point: point, button: .left, modifiers: []))
    }

    private func at(_ x: Double, _ y: Double) -> Point2D { Point2D(x: x * Self.scale, y: y * Self.scale) }

    mutating func move(_ x: Double, _ y: Double) { send(.pointerMove(point: at(x, y), modifiers: [])) }

    mutating func press(_ x: Double, _ y: Double, modifiers: EditorModifiers = []) {
        move(x, y)
        send(.pointerDown(point: at(x, y), button: .left, modifiers: modifiers))
    }

    mutating func held(_ x: Double, _ y: Double) { move(x, y) }

    mutating func release(_ x: Double, _ y: Double) {
        send(.pointerUp(point: at(x, y), button: .left, modifiers: []))
    }

    /// An atom's position, in document order.
    func atomPoint(_ index: Int) -> Point2D? {
        let points = state.document.molecules.flatMap { molecule in molecule.atoms.map { molecule.worldPosition(of: $0) } }
        return points.indices.contains(index) ? points[index] : nil
    }

    mutating func keys(_ list: [EditorKey]) {
        for key in list { send(.key(key, modifiers: [])) }
    }

    var preview: EditorPreview { Editor.preview(state, zoom: zoom) }

    private var points: [PreviewPoint] {
        switch preview.typed {
        case .sprout(_, let points, _, _, _, _, _): return points
        case .skeleton(_, _, _, _, let points, _, _, _, _, _): return points
        default: return []
        }
    }

    var alternatives: [Point2D] {
        switch preview.typed {
        case .sprout(_, _, let alternatives, _, _, _, _): return alternatives
        case .skeleton(_, _, _, _, _, let alternatives, _, _, _, _): return alternatives
        default: return []
        }
    }

    func part(_ index: Int) -> Point2D? {
        points.indices.contains(index) ? points[index].point : nil
    }

    func partLabel(_ index: Int) -> String {
        guard points.indices.contains(index), let layout = points[index].layout else { return "" }
        return layout.groups.map { $0.text + $0.sub }.joined()
    }

    var runIndex: Int? {
        guard case .typing(let typing) = state.mode, !typing.segments.isEmpty else { return nil }
        return typing.caretIndex
    }

    var startLabel: String {
        guard case .typing(let typing) = state.mode,
              let layout = preview.label(of: typing.atom, in: state.document) else { return "" }
        return layout.groups.map { $0.text + $0.sub }.joined()
    }

    var labels: [String] {
        state.document.molecules.flatMap(\.atoms).compactMap { $0.tokens?.joined() }
    }

    func atom(labeled label: String) throws -> Point2D {
        for molecule in state.document.molecules {
            if let atom = molecule.atoms.first(where: { $0.tokens?.joined() == label }) {
                return molecule.worldPosition(of: atom)
            }
        }
        throw CheckFailure("no atom labeled \(label)")
    }
}
