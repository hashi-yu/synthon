import Foundation

/// The single pure entry point for point-and-type drawing. No AppKit types.
public enum Editor {
    public static func hit(_ state: EditorState, at point: Point2D, zoom: Double) -> EditorHit {
        EditorGeometry.hit(
            state.document,
            at: point,
            zoom: max(zoom, 0.01),
            ringSize: state.ringSize,
            ringAromatic: state.ringAromatic
        )
    }

    public static func handle(_ event: EditorEvent, state: inout EditorState, zoom: Double) {
        let scale = max(zoom, 0.01)
        switch event {
        case .pointerDown(let point, let button, let modifiers):
            pointerDown(point, button, modifiers, &state, scale)
        case .pointerMove(let point, _):
            pointerMove(point, &state, scale)
        case .pointerUp(let point, let button, _):
            pointerUp(point, button, &state, scale)
        case .key(let key, let modifiers):
            keyDown(key, modifiers, &state, scale)
        case .undo:
            undo(&state, scale)
        case .redo:
            redo(&state, scale)
        case .clear:
            clear(&state)
        }
    }

    // MARK: - Undo

    static func pushUndo(_ state: inout EditorState) {
        state.undoStack.append(state.document)
        state.redoStack.removeAll()
    }

    static func pushSnapshot(_ state: inout EditorState, _ snapshot: Document) {
        state.undoStack.append(snapshot)
        state.redoStack.removeAll()
    }

    static func undo(_ state: inout EditorState, _ zoom: Double) {
        if case .pen = state.mode {
            cancelPen(&state)
            state.hover = hit(state, at: state.pointer, zoom: zoom)
            return
        }
        guard let previous = state.undoStack.popLast() else { return }
        state.redoStack.append(state.document)
        state.document = previous
        state.mode = .idle
        state.hotAtom = nil
        state.hover = hit(state, at: state.pointer, zoom: zoom)
    }

    static func redo(_ state: inout EditorState, _ zoom: Double) {
        guard let next = state.redoStack.popLast() else { return }
        state.undoStack.append(state.document)
        state.document = next
        state.mode = .idle
        state.hotAtom = nil
        state.hover = hit(state, at: state.pointer, zoom: zoom)
    }

    static func clear(_ state: inout EditorState) {
        if case .pen = state.mode { cancelPen(&state) }
        if !state.document.molecules.isEmpty {
            pushUndo(&state)
            state.document = Document()
        }
        state.mode = .idle
        state.hotAtom = nil
        state.hover = .none
    }

    // MARK: - Pointer

    static func pointerDown(
        _ point: Point2D,
        _ button: EditorButton,
        _ modifiers: EditorModifiers,
        _ state: inout EditorState,
        _ zoom: Double
    ) {
        state.pointer = point
        if case .typing = state.mode { state.mode = .idle }

        if case .naming(let naming) = state.mode {
            let core = EditorSkeletons.core(for: naming.text)
            state.mode = .idle
            if let core, button == .left {
                placeCore(core, at: point, &state)
                state.hover = hit(state, at: point, zoom: zoom)
                return
            }
        }

        if button == .right || (button == .left && modifiers.contains(.control)) {
            if case .pen = state.mode { cancelPen(&state) }
            state.hover = hit(state, at: point, zoom: zoom)
            return
        }
        if button != .left { return }

        let penActive: Bool
        if case .pen = state.mode { penActive = true } else { penActive = false }

        if (modifiers.contains(.option) || modifiers.contains(.command)) && !penActive {
            let candidate = hit(state, at: point, zoom: zoom)
            let seed: AtomID?
            switch candidate {
            case .atom(let atom): seed = atom
            case .bond(let bond): seed = EditorDocument.bond(state.document, bond)?.a
            case .ring(let ring): seed = ring.first
            default: seed = nil
            }
            if let seed, let moleculeID = EditorDocument.moleculeID(state.document, containing: seed) {
                let atoms = Set(state.document.molecule(moleculeID)?.atoms.map(\.id) ?? [])
                state.mode = .grabbing(GrabState(
                    atoms: atoms,
                    copy: modifiers.contains(.option),
                    start: point,
                    last: point,
                    snapshot: state.document
                ))
                state.hotAtom = nil
                return
            }
        }

        if case .pen(let pen) = state.mode, pen.phase == .latch {
            penUpdate(point, &state, zoom)
            guard case .pen(let updated) = state.mode, let tip = updated.nodes.last else { return }
            let made = updated.newBondCount > 0
            commitPen(&state)
            if made {
                startPen(tip, startCreated: nil, at: point, phase: .latch, &state)
            }
            state.hover = hit(state, at: point, zoom: zoom)
            return
        }

        state.hotAtom = nil
        let candidate = hit(state, at: point, zoom: zoom)
        if case .atom(let atom) = candidate {
            startPen(atom, startCreated: nil, at: point, phase: .drag, &state)
            state.hover = .none
            return
        }
        state.mode = .pressing(PressState(start: point, hit: candidate))
        state.hover = candidate
    }

    static func pointerMove(_ point: Point2D, _ state: inout EditorState, _ zoom: Double) {
        state.pointer = point
        switch state.mode {
        case .grabbing:
            grabMove(point, &state, zoom)
        case .pen(var pen):
            pen.moved = max(pen.moved, point.distance(to: pen.down))
            state.mode = .pen(pen)
            penUpdate(point, &state, zoom)
        case .pressing(var press):
            if point.distance(to: press.start) > 5 / zoom {
                press.moved = true
                state.mode = .pressing(press)
                switch press.hit {
                case .stamp, .none:
                    let snapshot = state.document
                    let atom = EditorDocument.addAtom(&state.document, at: press.start)
                    startPen(atom, startCreated: snapshot, at: press.start, phase: .drag, &state)
                    if case .pen(var created) = state.mode {
                        created.moved = point.distance(to: press.start)
                        state.mode = .pen(created)
                    }
                    penUpdate(point, &state, zoom)
                default:
                    break
                }
            }
        case .idle, .typing, .naming:
            state.hover = hit(state, at: point, zoom: zoom)
        }
    }

    static func pointerUp(
        _ point: Point2D,
        _ button: EditorButton,
        _ state: inout EditorState,
        _ zoom: Double
    ) {
        state.pointer = point
        if case .grabbing(let grab) = state.mode {
            if grab.moved { pushSnapshot(&state, grab.snapshot) }
            state.mode = .idle
            state.hover = hit(state, at: point, zoom: zoom)
            return
        }
        guard button == .left else { return }

        switch state.mode {
        case .pen(let pen):
            guard pen.phase == .drag else { return }
            if pen.moved < 4 && pen.steps.isEmpty && pen.created.isEmpty {
                var latched = pen
                latched.phase = .latch
                state.mode = .pen(latched)
            } else {
                if let tip = pen.nodes.last,
                   pen.steps.isEmpty,
                   let tipPoint = EditorDocument.worldPosition(state.document, tip),
                   point.distance(to: tipPoint) >= 8 / zoom,
                   let best = penBest(point, tip: tip, previous: nil, &state, zoom).candidate {
                    penStep(best, &state, zoom)
                }
                commitPen(&state)
            }
        case .pressing(let press):
            if !press.moved {
                switch press.hit {
                case .bond(let bond):
                    pushUndo(&state)
                    state.document = EditorDocument.cycleBondOrder(state.document, bond)
                case .ring(let ring):
                    pushUndo(&state)
                    aromatize(ring, toggle: true, &state)
                case .stamp(let plan, _):
                    applyPlan(plan, &state, zoom)
                default:
                    break
                }
            }
        default:
            break
        }

        if case .pressing = state.mode { state.mode = .idle }

        if case .pen = state.mode {
            state.hover = .none
        } else {
            state.hover = hit(state, at: point, zoom: zoom)
        }
    }

    // MARK: - Keyboard

    static func keyDown(_ key: EditorKey, _ modifiers: EditorModifiers, _ state: inout EditorState, _ zoom: Double) {
        if key == .escape {
            if case .pen = state.mode { cancelPen(&state) }
            if case .grabbing(let grab) = state.mode {
                state.document = grab.snapshot
            }
            state.mode = .idle
            state.hover = hit(state, at: state.pointer, zoom: zoom)
            return
        }

        if key == .returnKey {
            if case .naming(let naming) = state.mode {
                state.mode = .idle
                if let core = EditorSkeletons.core(for: naming.text) {
                    placeCore(core, at: state.pointer, &state)
                }
                state.hover = hit(state, at: state.pointer, zoom: zoom)
                return
            }
            commitTyping(&state, zoom)
            return
        }

        if case .tab(let shift) = key, case .typing(var typing) = state.mode,
           EditorSkeletons.core(for: typing.text) != nil {
            typing.attachment += shift ? -1 : 1
            state.mode = .typing(typing)
            return
        }

        if key == .arrowUp || key == .arrowDown {
            let stereo: BondStereo = key == .arrowUp ? .wedge : .dash
            if case .typing(var typing) = state.mode, !typing.segments.isEmpty {
                let index = typing.segments.count - 1
                if typing.segments[index].order == .single {
                    typing.segments[index].stereo =
                        typing.segments[index].stereo == stereo ? .none : stereo
                }
                state.mode = .typing(typing)
                return
            }
            let penActive: Bool
            if case .pen = state.mode { penActive = true } else { penActive = false }
            let namingActive: Bool
            if case .naming = state.mode { namingActive = true } else { namingActive = false }
            if !penActive, !namingActive, case .bond(let bond) = state.hover {
                setStereo(bond, stereo, pointer: state.pointer, &state)
                state.hover = hit(state, at: state.pointer, zoom: zoom)
                return
            }
        }

        if (key == .arrowLeft || key == .arrowRight), case .typing(var typing) = state.mode, !typing.segments.isEmpty {
            let index = typing.segments.count - 1
            typing.segments[index].turn += key == .arrowRight ? 1 : -1
            state.mode = .typing(typing)
            return
        }

        if let order = bondSymbol(key) {
            if case .naming = state.mode { return }
            if case .typing(var typing) = state.mode {
                if !typing.text.isEmpty { return }
                typing.segments.append(TypingSegment(order: order))
                state.mode = .typing(typing)
                return
            }
            if !startTyping(order, &state, zoom) {
                state.hover = hit(state, at: state.pointer, zoom: zoom)
            }
            return
        }

        switch key {
        case .backspace, .forwardDelete:
            eraseKey(&state, zoom)
        case .digit(let digit):
            digitKey(digit, &state, zoom)
        case .letter(let character):
            letterKey(character, &state, zoom)
        default:
            break
        }
    }

    static func bondSymbol(_ key: EditorKey) -> BondOrder? {
        switch key {
        case .space: return .single
        case .equals: return .double
        case .hash: return .triple
        default: return nil
        }
    }

    static func eraseKey(_ state: inout EditorState, _ zoom: Double) {
        if case .typing(var typing) = state.mode {
            if !typing.text.isEmpty {
                typing.text.removeLast()
            } else if !typing.segments.isEmpty {
                typing.segments.removeLast()
            }
            state.mode = typing.text.isEmpty && typing.segments.isEmpty ? .idle : .typing(typing)
            return
        }
        if case .naming(var naming) = state.mode {
            if !naming.text.isEmpty { naming.text.removeLast() }
            state.mode = naming.text.isEmpty ? .idle : .naming(naming)
            return
        }

        if case .pen(let pen) = state.mode {
            let start = pen.created.isEmpty ? pen.nodes.first : nil
            let armed = pen.phase == .latch && pen.steps.isEmpty
            cancelPen(&state)
            if armed, let start {
                pushUndo(&state)
                state.document = EditorDocument.prune(EditorDocument.deleteAtom(state.document, start))
                state.hotAtom = nil
            }
            state.hover = hit(state, at: state.pointer, zoom: zoom)
            return
        }

        switch state.hover {
        case .atom(let atom):
            pushUndo(&state)
            state.document = EditorDocument.prune(EditorDocument.deleteAtom(state.document, atom))
            state.hotAtom = nil
            state.hover = hit(state, at: state.pointer, zoom: zoom)
        case .bond(let bond):
            pushUndo(&state)
            state.document = EditorDocument.prune(EditorDocument.deleteBond(state.document, bond))
            state.hover = hit(state, at: state.pointer, zoom: zoom)
        default:
            break
        }
    }

    static func digitKey(_ digit: Int, _ state: inout EditorState, _ zoom: Double) {
        if case .naming = state.mode { state.mode = .idle }
        if case .typing(var typing) = state.mode {
            if typing.text.isEmpty { return }
            typing.text.append(String(digit))
            state.mode = .typing(typing)
            return
        }
        guard (3...8).contains(digit) else { return }
        if digit == 6 {
            state.ringAromatic = state.ringSize == 6 ? !state.ringAromatic : true
            state.ringSize = 6
        } else {
            state.ringSize = digit
            state.ringAromatic = false
        }
        if case .pen = state.mode { return }
        state.hover = hit(state, at: state.pointer, zoom: zoom)
    }

    static func letterKey(_ character: Character, _ state: inout EditorState, _ zoom: Double) {
        if case .naming(var naming) = state.mode {
            if case .atom = state.hover {
                state.mode = .idle
            } else {
                naming.text.append(character)
                state.mode = .naming(naming)
                return
            }
        }

        if case .typing(var typing) = state.mode {
            typing.text.append(character)
            state.mode = .typing(typing)
            return
        }

        if !startTyping(nil, &state, zoom) {
            guard state.pointer.x > -900 else {
                state.hover = hit(state, at: state.pointer, zoom: zoom)
                return
            }
            state.mode = .naming(NamingState(text: String(character)))
            return
        }
        if case .typing(var typing) = state.mode {
            typing.text.append(character)
            state.mode = .typing(typing)
        }
    }

    /// A typed word lands on the hovered atom, or on the last pen tip if the
    /// pointer is still near it.
    static func startTyping(_ order: BondOrder?, _ state: inout EditorState, _ zoom: Double) -> Bool {
        var target: AtomID?
        if case .atom(let atom) = state.hover {
            target = atom
        } else if let hot = state.hotAtom,
                  let hotPoint = EditorDocument.worldPosition(state.document, hot),
                  state.pointer.distance(to: hotPoint) <= 40 / zoom {
            target = hot
        }

        if case .pen(let pen) = state.mode {
            let made = pen.newBondCount > 0
            if made {
                target = pen.nodes.last
                commitPen(&state)
            } else {
                target = pen.created.isEmpty ? pen.nodes.first : nil
                cancelPen(&state)
            }
        }

        guard let target, !state.document.molecules.isEmpty else { return false }
        state.mode = .typing(TypingState(
            atom: target,
            segments: order.map { [TypingSegment(order: $0)] } ?? []
        ))
        return true
    }

    // MARK: - Pen

    static func startPen(
        _ atomID: AtomID,
        startCreated: Document?,
        at point: Point2D,
        phase: PenPhase,
        _ state: inout EditorState
    ) {
        state.mode = .pen(PenState(
            phase: phase,
            nodes: [atomID],
            created: startCreated == nil ? [] : [atomID],
            down: point,
            snapshot: startCreated ?? state.document
        ))
    }

    struct Candidate {
        var point: Point2D
        var atom: AtomID?
        var bonus: Double
    }

    static func candidates(
        tip: AtomID,
        previous: AtomID?,
        _ state: EditorState,
        _ zoom: Double
    ) -> [Candidate] {
        guard let tipPoint = EditorDocument.worldPosition(state.document, tip) else { return [] }
        let neighbors = EditorDocument.neighbors(state.document, tip)
        var directions: [(angle: Double, bonus: Double)] = []

        if case .pen(let pen) = state.mode,
           pen.created.contains(tip),
           neighbors.count == 1,
           let previous,
           let previousPoint = EditorDocument.worldPosition(state.document, previous) {
            let direction = EditorGeometry.angle(previousPoint, tipPoint)
            directions = [
                (direction + EditorGeometry.radians(60), 0),
                (direction - EditorGeometry.radians(60), 0)
            ]
        } else if neighbors.isEmpty {
            for index in 0..<6 {
                directions.append((EditorGeometry.radians(30 + 60 * Double(index)), 0))
            }
        } else {
            let ideal = EditorGeometry.idealDirections(state.document, tip)
            ideal.ideal.forEach { directions.append(($0, 6)) }
            for index in 0..<12 {
                let angle = EditorGeometry.radians(30 * Double(index))
                if ideal.angles.allSatisfy({ EditorGeometry.angleDifference($0, angle) >= EditorGeometry.radians(50) }),
                   ideal.ideal.allSatisfy({ EditorGeometry.angleDifference($0, angle) >= EditorGeometry.radians(16) }) {
                    directions.append((angle, 0))
                }
            }
        }

        var result: [Candidate] = []
        for direction in directions {
            let point = EditorGeometry.point(tipPoint, angle: direction.angle, length: EditorDocument.bondLength)
            let hit = EditorGeometry.nearestAtom(
                state.document,
                to: point,
                within: 7 / zoom,
                filter: { $0 != tip }
            )
            if let hit, let previous, hit.id == previous { continue }
            if let hit, let hitPoint = EditorDocument.worldPosition(state.document, hit.id) {
                result.append(Candidate(point: hitPoint, atom: hit.id, bonus: direction.bonus))
            } else {
                result.append(Candidate(point: point, atom: nil, bonus: direction.bonus))
            }
        }
        return result
    }

    static func penStep(_ candidate: Candidate, _ state: inout EditorState, _ zoom: Double) {
        guard case .pen(var pen) = state.mode, let tip = pen.nodes.last,
              let tipPoint = EditorDocument.worldPosition(state.document, tip) else { return }
        var record = PenStep()
        let target: AtomID
        if let atom = candidate.atom {
            target = atom
        } else {
            let moleculeID = EditorDocument.moleculeID(state.document, containing: tip)
            target = EditorDocument.addAtom(&state.document, at: candidate.point, into: moleculeID)
            record.atom = target
            pen.created.insert(target)
        }
        if EditorDocument.bondBetween(state.document, tip, target) == nil {
            record.bond = EditorDocument.addBond(&state.document, from: tip, to: target)
            _ = tipPoint
        }
        pen.steps.append(record)
        pen.nodes.append(target)
        state.mode = .pen(pen)
    }

    static func penPop(_ state: inout EditorState) {
        guard case .pen(var pen) = state.mode, let record = pen.steps.popLast() else { return }
        if let bond = record.bond {
            state.document = EditorDocument.deleteBond(state.document, bond)
        }
        if let atom = record.atom {
            state.document = EditorDocument.deleteAtom(state.document, atom)
            pen.created.remove(atom)
        }
        pen.nodes.removeLast()
        state.mode = .pen(pen)
    }

    static func penBest(
        _ point: Point2D,
        tip: AtomID,
        previous: AtomID?,
        _ state: inout EditorState,
        _ zoom: Double
    ) -> (candidate: Candidate?, score: Double) {
        var best: Candidate?
        var score = Double.infinity
        for candidate in candidates(tip: tip, previous: previous, state, zoom) {
            let value = point.distance(to: candidate.point) - candidate.bonus
            if value < score {
                score = value
                best = candidate
            }
        }
        return (best, score)
    }

    static func penUpdate(_ point: Point2D, _ state: inout EditorState, _ zoom: Double) {
        for _ in 0..<80 {
            guard case .pen(let pen) = state.mode,
                  let tip = pen.nodes.last,
                  let tipPoint = EditorDocument.worldPosition(state.document, tip) else { return }
            let previous = pen.nodes.count > 1 ? pen.nodes[pen.nodes.count - 2] : nil
            if let previous,
               let previousPoint = EditorDocument.worldPosition(state.document, previous),
               point.distance(to: previousPoint) + 6 / zoom < point.distance(to: tipPoint) {
                penPop(&state)
                continue
            }

            let near = EditorGeometry.nearestAtom(
                state.document,
                to: point,
                within: 10 / zoom,
                filter: { $0 != tip && $0 != previous }
            )
            if let near,
               let nearPoint = EditorDocument.worldPosition(state.document, near.id),
               EditorDocument.bondBetween(state.document, tip, near.id) != nil
                || tipPoint.distance(to: nearPoint) <= 1.75 * EditorDocument.bondLength {
                penStep(Candidate(point: nearPoint, atom: near.id, bonus: 0), &state, zoom)
                continue
            }

            let best = penBest(point, tip: tip, previous: previous, &state, zoom)
            if let candidate = best.candidate,
               best.score + 4 / zoom < point.distance(to: tipPoint) {
                penStep(candidate, &state, zoom)
                continue
            }
            break
        }
    }

    static func commitPen(_ state: inout EditorState) {
        guard case .pen(let pen) = state.mode else { return }
        guard pen.newBondCount > 0 else {
            state.document = pen.snapshot
            state.mode = .idle
            return
        }
        pushSnapshot(&state, pen.snapshot)
        state.hotAtom = pen.nodes.last
        state.mode = .idle
    }

    static func cancelPen(_ state: inout EditorState) {
        guard case .pen(let pen) = state.mode else { return }
        state.document = pen.snapshot
        state.mode = .idle
    }

    // MARK: - Grab

    static func grabMove(_ point: Point2D, _ state: inout EditorState, _ zoom: Double) {
        guard case .grabbing(var grab) = state.mode else { return }
        if !grab.moved && point.distance(to: grab.start) <= 3 / zoom { return }

        if !grab.moved && grab.copy {
            var idMap: [AtomID: AtomID] = [:]
            for molecule in state.document.molecules {
                let selected = molecule.atoms.filter { grab.atoms.contains($0.id) }
                guard !selected.isEmpty else { continue }
                let copied = DocumentEngine.clone(molecule)
                let copiedIDs = Set(copied.atoms.map(\.id))
                state.document.molecules.append(copied)
                for (index, atom) in molecule.atoms.enumerated() where grab.atoms.contains(atom.id) {
                    idMap[atom.id] = copied.atoms[index].id
                }
                grab.atoms.formUnion(copiedIDs)
            }
            grab.atoms = Set(idMap.values)
        }

        grab.moved = true
        let delta = point - grab.last
        var movedMolecules = Set<MoleculeID>()
        for moleculeIndex in state.document.molecules.indices {
            let molecule = state.document.molecules[moleculeIndex]
            if molecule.atoms.contains(where: { grab.atoms.contains($0.id) }),
               movedMolecules.insert(molecule.id).inserted {
                state.document.molecules[moleculeIndex].origin += delta
            }
        }
        grab.last = point
        state.mode = .grabbing(grab)
    }

    // MARK: - Plans and edits

    static func applyPlan(_ plan: RingPlan, _ state: inout EditorState, _ zoom: Double) {
        pushUndo(&state)
        realizePlan(plan, &state, zoom)
    }

    @discardableResult
    static func realizePlan(_ plan: RingPlan, _ state: inout EditorState, _ zoom: Double) -> [AtomID] {
        var base: MoleculeID?
        for vertex in plan.vertices {
            if let atom = vertex.atom, let moleculeID = EditorDocument.moleculeID(state.document, containing: atom) {
                base = moleculeID
                break
            }
        }

        var ids: [AtomID] = []
        for vertex in plan.vertices {
            if let atom = vertex.atom {
                ids.append(atom)
            } else {
                let atom = EditorDocument.addAtom(&state.document, at: vertex.point, into: base)
                if base == nil { base = EditorDocument.moleculeID(state.document, containing: atom) }
                ids.append(atom)
            }
        }
        for index in ids.indices {
            let next = ids[(index + 1) % ids.count]
            if EditorDocument.bondBetween(state.document, ids[index], next) == nil {
                EditorDocument.addBond(&state.document, from: ids[index], to: next)
            }
        }
        if plan.aromatic {
            aromatize(ids, toggle: false, &state)
        }
        state.hover = hit(state, at: state.pointer, zoom: zoom)
        return ids
    }

    /// Ported from the prototype: pick the longest alternating set of single
    /// bonds that the atom labels can carry, and toggle them off when asked.
    static func aromatize(_ ids: [AtomID], toggle: Bool, _ state: inout EditorState) {
        guard ids.count >= 3 else { return }
        let ringBonds: [Bond] = ids.indices.compactMap { index in
            EditorDocument.bondBetween(state.document, ids[index], ids[(index + 1) % ids.count])
        }
        guard ringBonds.count == ids.count else { return }

        func canDouble(_ atomID: AtomID) -> Bool {
            let incident = EditorDocument.bonds(of: state.document, atomID)
            if incident.contains(where: { $0.order != .single }) { return false }
            let tokens = EditorDocument.atom(state.document, atomID)?.tokens
            let sum = incident.reduce(0) { $0 + $1.order.rawValue }
            if tokens == nil || tokens == ["C"] { return sum <= 3 }
            if tokens == ["N"] { return sum <= 2 }
            return false
        }

        var best: [BondID] = []
        for offset in ids.indices {
            var busy = Set<AtomID>()
            var picked: [BondID] = []
            for step in ids.indices {
                let bond = ringBonds[(offset + step) % ids.count]
                if bond.order != .single || busy.contains(bond.a) || busy.contains(bond.b) { continue }
                if !canDouble(bond.a) || !canDouble(bond.b) { continue }
                picked.append(bond.id)
                busy.insert(bond.a)
                busy.insert(bond.b)
            }
            if picked.count > best.count { best = picked }
        }

        if !best.isEmpty {
            for bondID in best {
                setBondOrder(bondID, order: .double, &state)
            }
        } else if toggle {
            for bond in ringBonds where bond.order == .double {
                setBondOrder(bond.id, order: .single, &state)
            }
        }
    }

    static func setBondOrder(_ bondID: BondID, order: BondOrder, _ state: inout EditorState) {
        guard let molecule = state.document.molecule(containing: bondID),
              let moleculeIndex = state.document.moleculeIndex(molecule.id),
              let position = state.document.molecules[moleculeIndex].bonds.firstIndex(where: { $0.id == bondID }) else {
            return
        }
        state.document.molecules[moleculeIndex].bonds[position].order = order
    }

    static func setStereo(
        _ bondID: BondID,
        _ stereo: BondStereo,
        pointer: Point2D,
        _ state: inout EditorState
    ) {
        guard let molecule = state.document.molecule(containing: bondID),
              let moleculeIndex = state.document.moleculeIndex(molecule.id),
              let position = state.document.molecules[moleculeIndex].bonds.firstIndex(where: { $0.id == bondID }),
              let a = state.document.molecules[moleculeIndex].worldPosition(of: state.document.molecules[moleculeIndex].bonds[position].a),
              let b = state.document.molecules[moleculeIndex].worldPosition(of: state.document.molecules[moleculeIndex].bonds[position].b) else {
            return
        }
        pushUndo(&state)
        var bond = state.document.molecules[moleculeIndex].bonds[position]
        let flip = pointer.distance(to: b) < pointer.distance(to: a)
        if !flip && bond.stereo == stereo {
            bond.stereo = .none
        } else {
            if flip {
                let swapped = bond.a
                bond.a = bond.b
                bond.b = swapped
            }
            bond.order = .single
            bond.stereo = stereo
        }
        state.document.molecules[moleculeIndex].bonds[position] = bond
    }

    static func placeCore(_ core: CoreSkeleton, at point: Point2D, _ state: inout EditorState) {
        pushUndo(&state)
        var idMap: [Int: AtomID] = [:]
        var base: MoleculeID?
        for atom in core.atoms {
            let id = EditorDocument.addAtom(&state.document, at: atom.point + point, into: base)
            if base == nil { base = EditorDocument.moleculeID(state.document, containing: id) }
            idMap[atom.id] = id
            setTokens(id, atom.tokens, &state)
        }
        for bond in core.bonds {
            guard let first = idMap[bond.a], let second = idMap[bond.b] else { continue }
            if let existingID = EditorDocument.bondBetween(state.document, first, second)?.id {
                setBondOrder(existingID, order: bond.order, &state)
            } else {
                EditorDocument.addBond(&state.document, from: first, to: second, order: bond.order)
            }
        }
    }

    static func setTokens(_ atom: AtomID, _ tokens: [String]?, _ state: inout EditorState) {
        guard let molecule = state.document.molecule(containing: atom),
              let moleculeIndex = state.document.moleculeIndex(molecule.id),
              let index = state.document.molecules[moleculeIndex].atomIndex(atom) else { return }
        state.document.molecules[moleculeIndex].atoms[index].tokens = tokens
    }
}
