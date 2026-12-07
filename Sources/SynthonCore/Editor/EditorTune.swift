import Foundation

extension Editor {
    /// The prototype works at `L` = 34 px; the app works at 36 pt.
    static let tuneScale = EditorGeometry.structuralScale
    static let minimumTuneLength = 8.0 * tuneScale
    static let tuneLengthTolerance = 4.5 * tuneScale
    static let tuneAngleTolerance = 4.0 * .pi / 180
    static let nudgeReach = 3.0

    // MARK: - Start

    /// Grabs the end nearer `point` and collects everything reachable from it
    /// without crossing the bond. A ring bond has a second path to the pivot, so
    /// it cannot be adjusted.
    static func tuneStart(
        _ bondID: BondID,
        at point: Point2D,
        grabbed: AtomID?,
        _ state: EditorState
    ) -> TuneState? {
        guard let bond = EditorDocument.bond(state.document, bondID),
              let a = EditorDocument.worldPosition(state.document, bond.a),
              let b = EditorDocument.worldPosition(state.document, bond.b) else { return nil }
        let grabbed = grabbed ?? (point.distance(to: b) < point.distance(to: a) ? bond.b : bond.a)
        let pivot = grabbed == bond.a ? bond.b : bond.a

        var atoms: Set<AtomID> = [grabbed]
        var queue: [AtomID] = [grabbed]
        while let current = queue.popLast() {
            for incident in EditorDocument.bonds(of: state.document, current) where incident.id != bondID {
                let next = incident.a == current ? incident.b : incident.a
                if atoms.insert(next).inserted { queue.append(next) }
            }
        }
        if atoms.contains(pivot) { return nil }

        var base: [AtomID: Point2D] = [:]
        for atom in atoms {
            base[atom] = EditorDocument.worldPosition(state.document, atom)
        }
        return TuneState(
            bond: bondID,
            pivot: pivot,
            grabbed: grabbed,
            atoms: atoms,
            base: base,
            start: point,
            snapshot: state.document
        )
    }

    // MARK: - Move

    static func tuneDrag(
        _ tune: inout TuneState,
        to point: Point2D,
        keep: Bool,
        _ state: inout EditorState
    ) {
        guard let pivotPoint = EditorDocument.worldPosition(state.document, tune.pivot),
              let baseGrabbed = tune.base[tune.grabbed] else { return }
        let grabbed = baseGrabbed + (point - tune.start)
        var angle = EditorGeometry.angle(pivotPoint, grabbed)
        var length = max(minimumTuneLength, grabbed.distance(to: pivotPoint))

        if let near = snapAngles(pivot: tune.pivot, grabbed: tune.grabbed, state)
            .min(by: { EditorGeometry.angleDifference($0, angle) < EditorGeometry.angleDifference($1, angle) }),
           EditorGeometry.angleDifference(near, angle) < tuneAngleTolerance {
            angle = near
        }
        if abs(length - EditorDocument.bondLength) < tuneLengthTolerance {
            length = EditorDocument.bondLength
        }
        tuneTo(&tune, angle: angle, length: length, keep: keep, &state)
    }

    /// Places the grabbed end at `angle` and `length` from the pivot and moves
    /// the collected atoms with it: rotated rigidly, or translated when `keep`.
    static func tuneTo(
        _ tune: inout TuneState,
        angle: Double,
        length: Double,
        keep: Bool,
        _ state: inout EditorState
    ) {
        guard let pivotPoint = EditorDocument.worldPosition(state.document, tune.pivot),
              let baseGrabbed = tune.base[tune.grabbed] else { return }
        let startAngle = EditorGeometry.angle(pivotPoint, baseGrabbed)
        let grabbed = EditorGeometry.point(pivotPoint, angle: angle, length: length)
        let c = cos(angle - startAngle)
        let s = sin(angle - startAngle)

        var positions: [AtomID: Point2D] = [:]
        for atom in tune.atoms {
            guard let base = tune.base[atom] else { continue }
            let dx = base.x - baseGrabbed.x
            let dy = base.y - baseGrabbed.y
            positions[atom] = keep
                ? Point2D(x: grabbed.x + dx, y: grabbed.y + dy)
                : Point2D(x: grabbed.x + dx * c - dy * s, y: grabbed.y + dx * s + dy * c)
        }
        apply(positions, &state.document)
        tune.moved = true
    }

    static func apply(_ positions: [AtomID: Point2D], _ document: inout Document) {
        for moleculeIndex in document.molecules.indices {
            let origin = document.molecules[moleculeIndex].origin
            for atomIndex in document.molecules[moleculeIndex].atoms.indices {
                let id = document.molecules[moleculeIndex].atoms[atomIndex].id
                if let world = positions[id] {
                    document.molecules[moleculeIndex].atoms[atomIndex].localPosition = world - origin
                }
            }
        }
    }

    /// Every multiple of 15°, plus 120° and 180° from each other bond at the pivot.
    static func snapAngles(pivot: AtomID, grabbed: AtomID, _ state: EditorState) -> [Double] {
        var angles = (0..<24).map { EditorGeometry.radians(15 * Double($0)) }
        guard let pivotPoint = EditorDocument.worldPosition(state.document, pivot) else { return angles }
        for neighbor in EditorDocument.neighbors(state.document, pivot) where neighbor != grabbed {
            guard let neighborPoint = EditorDocument.worldPosition(state.document, neighbor) else { continue }
            let angle = EditorGeometry.angle(pivotPoint, neighborPoint)
            angles.append(angle + EditorGeometry.radians(120))
            angles.append(angle - EditorGeometry.radians(120))
            angles.append(angle + .pi)
        }
        return angles
    }

    // MARK: - Keys

    /// One degree or one point per press. A run of presses on the same bond is a
    /// single undo step and keeps its target while the pointer stays within
    /// three screen points of where the run started.
    @discardableResult
    static func tuneKey(
        angleDelta: Double,
        lengthDelta: Double,
        keep: Bool,
        _ state: inout EditorState,
        _ zoom: Double
    ) -> Bool {
        let live = state.nudge.flatMap {
            state.pointer.distance(to: $0.at) < nudgeReach / zoom ? $0 : nil
        }
        let bondID: BondID?
        if let live {
            bondID = live.bond
        } else if case .bond(let hovered) = state.hover {
            bondID = hovered
        } else {
            bondID = nil
        }
        guard let bondID else { return false }
        guard var tune = tuneStart(bondID, at: state.pointer, grabbed: live?.grabbed, state) else {
            state.note = "A ring bond cannot be adjusted"
            return true
        }
        guard let pivotPoint = EditorDocument.worldPosition(state.document, tune.pivot),
              let grabbedPoint = EditorDocument.worldPosition(state.document, tune.grabbed) else {
            return true
        }
        if live == nil {
            pushUndo(&state)
        }
        let direction = live?.direction
            ?? ((grabbedPoint.y - pivotPoint.y) > 1e-6 ? -1.0 : 1.0)
        if live == nil {
            state.nudge = NudgeState(
                bond: bondID,
                grabbed: tune.grabbed,
                pivot: tune.pivot,
                at: state.pointer,
                direction: direction
            )
        }
        tuneTo(
            &tune,
            angle: EditorGeometry.angle(pivotPoint, grabbedPoint) + angleDelta * direction,
            length: max(minimumTuneLength, grabbedPoint.distance(to: pivotPoint) + lengthDelta),
            keep: keep,
            &state
        )
        return true
    }

    // MARK: - Readout

    static func tuneInfo(_ state: EditorState, _ zoom: Double) -> TunePreview? {
        let target: (pivot: AtomID, grabbed: AtomID)?
        switch state.gesture {
        case .tuning(let tune):
            target = (tune.pivot, tune.grabbed)
        default:
            if let nudge = state.nudge, state.pointer.distance(to: nudge.at) < nudgeReach / zoom {
                target = (nudge.pivot, nudge.grabbed)
            } else {
                target = nil
            }
        }
        guard let target,
              let pivotPoint = EditorDocument.worldPosition(state.document, target.pivot),
              let grabbedPoint = EditorDocument.worldPosition(state.document, target.grabbed) else {
            return nil
        }
        let angle = EditorGeometry.angle(pivotPoint, grabbedPoint)
        let length = pivotPoint.distance(to: grabbedPoint)
        let others = EditorDocument.neighbors(state.document, target.pivot)
            .filter { $0 != target.grabbed }
            .compactMap { EditorDocument.worldPosition(state.document, $0) }
            .map { EditorGeometry.angleDifference(EditorGeometry.angle(pivotPoint, $0), angle) }
        return TunePreview(
            pivot: pivotPoint,
            grabbed: grabbedPoint,
            length: length,
            onAngle: snapAngles(pivot: target.pivot, grabbed: target.grabbed, state)
                .contains { EditorGeometry.angleDifference($0, angle) < 1e-6 },
            onLength: abs(length - EditorDocument.bondLength) < 1e-6,
            bondAngle: others.min().map { $0 * 180 / .pi }
        )
    }
}
