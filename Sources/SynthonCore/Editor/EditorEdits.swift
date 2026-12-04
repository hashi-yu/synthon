import Foundation

extension Editor {
    // MARK: - Pen

    static func startPen(
        _ atomID: AtomID,
        startCreated: Document?,
        at point: Point2D,
        phase: PenPhase,
        _ state: inout EditorState
    ) {
        state.hotAtom = nil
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
            ideal.ideal.forEach { directions.append(($0, 6 * EditorGeometry.structuralScale)) }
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
                EditorDocument.addBond(&state.document, from: ids[index], to: next, order: plan.order ?? .single)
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
