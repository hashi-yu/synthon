import Foundation

extension Editor {
    struct ChainResult {
        var points: [PreviewPoint]
        var alternatives: [Point2D]
    }

    public static func preview(_ state: EditorState, zoom: Double) -> EditorPreview {
        let scale = max(zoom, 0.01)
        var result = EditorPreview()

        switch state.hover {
        case .atom(let atom):
            result.hover.atom = atom
        case .bond(let bond):
            result.hover.bond = bond
        case .ring(let ring):
            result.hover.ring = ring
        case .stamp(let plan, let how):
            result.hover.plan = plan
            result.hover.stamp = how
        default:
            break
        }

        if case .idle = state.mode, case .stamp(let plan, _) = state.hover {
            result.ringPlan = plan
        }

        if case .pen(let pen) = state.mode,
           let tip = pen.nodes.last,
           let tipPoint = EditorDocument.worldPosition(state.document, tip) {
            let previous = pen.nodes.count > 1 ? pen.nodes[pen.nodes.count - 2] : nil
            let previousPoint = previous.flatMap { EditorDocument.worldPosition(state.document, $0) }
            result.pen = PenPreview(
                tip: tipPoint,
                previous: previousPoint,
                candidates: candidates(tip: tip, previous: previous, state, scale).map(\.point),
                createdCount: pen.created.count
            )
        }

        if case .typing = state.mode {
            result.typed = typedPreview(state, scale)
            if case .sprout(_, _, _, _, _, let room) = result.typed {
                result.room = room
            }
        }

        if case .naming(let naming) = state.mode {
            let core = EditorSkeletons.core(for: naming.text)
            result.naming = NamingPreview(
                text: naming.text,
                core: core,
                knownPrefix: EditorSkeletons.knownPrefix(naming.text)
            )
        }

        result.tune = tuneInfo(state, scale)
        result.hint = hint(state, typed: result.typed)
        return result
    }

    // MARK: - Typed labels

    static func typedPreview(_ state: EditorState, _ zoom: Double) -> TypedPreview? {
        guard case .typing(let typing) = state.mode,
              let atom = EditorDocument.atom(state.document, typing.atom),
              let atomPoint = EditorDocument.worldPosition(state.document, typing.atom) else {
            return nil
        }
        let parsed = Chemistry.parseTyped(typing.text)
            ?? (typing.segments.isEmpty ? nil : ParsedLabel(label: nil, freeValence: 4))
        guard let parsed else { return nil }

        if let core = EditorSkeletons.core(for: typing.text) {
            return skeletonPreview(
                atom: typing.atom,
                atomPoint: atomPoint,
                core: core,
                typing: typing,
                state,
                zoom
            )
        }

        let sum = EditorDocument.orderSum(state.document, typing.atom)
        let fits = parsed.freeValence >= sum

        if typing.segments.isEmpty {
            let neighborAtoms = EditorDocument.neighbors(state.document, typing.atom)
                .compactMap { EditorDocument.atom(state.document, $0) }
            let dx = neighborAtoms.reduce(0.0) { $0 + ($1.localPosition.x - atom.localPosition.x) }
            let layout = Chemistry.groups(
                tokens: parsed.label ?? ["C"],
                orderSum: sum,
                neighborDX: dx,
                hasNeighbor: !neighborAtoms.isEmpty
            )
            return .replace(atom: typing.atom, label: parsed.label, layout: layout, bad: !fits)
        }

        let room = roomPreview(atom: typing.atom, atomPoint: atomPoint, first: typing.segments.first, state: state)
        let chain = chainFrom(atom: typing.atom, segments: typing.segments, room: room, state, zoom)
        guard let tip = chain.points.last else { return nil }
        let previous = chain.points.count > 1 ? chain.points[chain.points.count - 2].point : atomPoint
        let layout = Chemistry.groups(
            tokens: parsed.label,
            orderSum: tip.order.rawValue,
            neighborDX: previous.x - tip.point.x,
            hasNeighbor: true
        )
        return .sprout(
            atom: typing.atom,
            points: chain.points,
            alternatives: chain.alternatives,
            label: parsed.label,
            labelLayout: layout,
            room: room
        )
    }

    /// Each typed bond symbol is one segment. The first segment uses the open
    /// sprout directions; later segments turn 60° left, straight, or right.
    static func chainFrom(
        atom: AtomID,
        segments: [TypingSegment],
        room: RoomPreview? = nil,
        _ state: EditorState,
        _ zoom: Double
    ) -> ChainResult {
        guard let atomPoint = EditorDocument.worldPosition(state.document, atom) else {
            return ChainResult(points: [], alternatives: [])
        }
        let length = EditorDocument.bondLength
        var points: [PreviewPoint] = []
        var current = atomPoint
        var previousAngle: Double?
        var alternatives: [Point2D] = []

        for (index, segment) in segments.enumerated() {
            let options: [Double]
            let defaultValue: Int
            if index == 0 {
                var candidates = EditorGeometry.sproutCandidates(state.document, atom, zoom: zoom)
                if candidates.isEmpty {
                    candidates = [EditorGeometry.SproutCandidate(
                        point: EditorGeometry.point(atomPoint, angle: 0, length: length),
                        angle: 0
                    )]
                }
                var sortedOptions = candidates.map { EditorGeometry.normalizedAngle($0.angle) }
                if let room {
                    let target = EditorGeometry.normalizedAngle(room.newAngle)
                    if !sortedOptions.contains(where: { abs($0 - target) < 1e-9 }) {
                        sortedOptions.append(target)
                    }
                    sortedOptions.sort()
                    defaultValue = sortedOptions.firstIndex(where: { abs($0 - target) < 1e-9 }) ?? 0
                } else {
                    sortedOptions.sort()
                    let firstAngle = EditorGeometry.normalizedAngle(candidates[0].angle)
                    defaultValue = sortedOptions.firstIndex(where: { abs($0 - firstAngle) < 1e-9 }) ?? 0
                }
                options = sortedOptions
            } else {
                let base = previousAngle ?? 0
                options = [
                    base - EditorGeometry.radians(60),
                    base,
                    base + EditorGeometry.radians(60)
                ]
                func room(_ angle: Double) -> Double {
                    let candidate = EditorGeometry.point(current, angle: angle, length: length)
                    let existing = EditorDocument.allAtoms(state.document).map { $0.point }
                    let earlier = points.dropLast().map(\.point)
                    return (existing + earlier).map { $0.distance(to: candidate) }.min() ?? 999
                }
                if segment.order == .triple || segments[index - 1].order == .triple {
                    defaultValue = 1
                } else {
                    defaultValue = room(options[0]) >= room(options[2]) ? 0 : 2
                }
            }

            let count = options.count
            let selected = ((defaultValue + segment.turn) % count + count) % count
            let angle = options[selected]
            alternatives = options.enumerated()
                .filter { $0.offset != selected }
                .map { EditorGeometry.point(current, angle: $0.element, length: length) }
            current = EditorGeometry.point(current, angle: angle, length: length)
            points.append(PreviewPoint(point: current, order: segment.order, stereo: segment.stereo))
            previousAngle = angle
        }
        return ChainResult(points: points, alternatives: alternatives)
    }

    /// When the atom has two skeleton bonds and one substituent on the outward
    /// axis, growing a bond makes room: the substituent turns aside and the new
    /// bond takes the other slot. Returns the rigid move, or nil.
    static func roomPreview(
        atom: AtomID,
        atomPoint: Point2D,
        first: TypingSegment?,
        state: EditorState
    ) -> RoomPreview? {
        guard let first, first.order == .single, first.turn == 0 else { return nil }
        let bonds = EditorDocument.bonds(of: state.document, atom)
        guard bonds.count == 3 else { return nil }

        struct Entry {
            var bond: Bond
            var neighbor: AtomID
            var angle: Double
        }
        var entries: [Entry] = []
        for bond in bonds {
            let neighbor = bond.a == atom ? bond.b : bond.a
            guard let point = EditorDocument.worldPosition(state.document, neighbor) else { return nil }
            entries.append(Entry(bond: bond, neighbor: neighbor, angle: EditorGeometry.angle(atomPoint, point)))
        }

        struct Candidate {
            var index: Int
            var outward: Double
            var inRing: Bool
            var score: Double
        }
        var best: Candidate?
        for (index, entry) in entries.enumerated() {
            let j = (index + 1) % 3
            let k = (index + 2) % 3
            let d = EditorGeometry.normalizedAngle(entries[k].angle - entries[j].angle)
            let gap = d > .pi ? d : EditorGeometry.twoPi - d
            let start = d > .pi ? entries[j].angle : entries[k].angle
            let outward = EditorGeometry.normalizedAngle(start + gap / 2)
            guard EditorGeometry.angleDifference(entry.angle, outward) <= EditorGeometry.radians(1) else { continue }
            let inner = EditorGeometry.angleDifference(entries[j].angle, entries[k].angle)
            let tune = tuneStart(entry.bond.id, at: atomPoint, grabbed: entry.neighbor, state)
            let candidate = Candidate(
                index: index,
                outward: outward,
                inRing: tune == nil,
                score: abs(inner - EditorGeometry.radians(120))
            )
            if best == nil
                || (best!.inRing && !candidate.inRing)
                || (best!.inRing == candidate.inRing && candidate.score < best!.score) {
                best = candidate
            }
        }
        guard let best, !best.inRing else { return nil }
        let entry = entries[best.index]
        guard let tune = tuneStart(entry.bond.id, at: atomPoint, grabbed: entry.neighbor, state) else {
            return nil
        }

        let minus = (sub: best.outward - EditorGeometry.radians(30), fresh: best.outward + EditorGeometry.radians(30))
        let plus = (sub: best.outward + EditorGeometry.radians(30), fresh: best.outward - EditorGeometry.radians(30))
        let turnMinus = EditorGeometry.angleDifference(entry.angle, minus.sub)
        let turnPlus = EditorGeometry.angleDifference(entry.angle, plus.sub)
        let slot = turnPlus + 1e-9 < turnMinus ? plus : minus
        let delta = slot.sub - entry.angle
        let c = cos(delta)
        let s = sin(delta)

        var positions: [AtomID: Point2D] = [:]
        for id in tune.atoms {
            guard let base = tune.base[id] else { continue }
            let dx = base.x - atomPoint.x
            let dy = base.y - atomPoint.y
            positions[id] = Point2D(
                x: atomPoint.x + dx * c - dy * s,
                y: atomPoint.y + dx * s + dy * c
            )
        }
        guard let substituentPoint = positions[entry.neighbor] else { return nil }
        var moved = state.document
        apply(positions, &moved)
        return RoomPreview(
            pivot: atom,
            substituent: entry.neighbor,
            pivotPoint: atomPoint,
            substituentPoint: substituentPoint,
            newPoint: EditorGeometry.point(atomPoint, angle: slot.fresh, length: EditorDocument.bondLength),
            angle: slot.sub,
            newAngle: slot.fresh,
            document: moved
        )
    }

    static func skeletonPreview(
        atom: AtomID,
        atomPoint: Point2D,
        core: CoreSkeleton,
        typing: TypingState,
        _ state: EditorState,
        _ zoom: Double
    ) -> TypedPreview? {
        guard !core.attachments.isEmpty else { return nil }
        let count = core.attachments.count
        let index = ((typing.attachment % count) + count) % count
        let pick = core.attachments[index]

        var points: [PreviewPoint] = []
        var alternatives: [Point2D] = []
        var at = atomPoint
        var back: Double?

        if !typing.segments.isEmpty {
            let chain = chainFrom(atom: atom, segments: typing.segments, state, zoom)
            points = chain.points
            alternatives = chain.alternatives
            guard let last = points.last else { return nil }
            at = last.point
            let previous = points.count > 1 ? points[points.count - 2].point : atomPoint
            back = EditorGeometry.angle(at, previous)
        } else {
            let neighbors = EditorDocument.neighbors(state.document, atom)
            if neighbors.count == 1,
               let neighbor = EditorDocument.worldPosition(state.document, neighbors[0]) {
                back = EditorGeometry.angle(atomPoint, neighbor)
            } else if neighbors.count > 1 {
                back = EditorGeometry.idealDirections(state.document, atom).ideal.first.map { $0 + .pi }
            }
        }

        guard let origin = core.atom(pick.atom) else { return nil }
        let theta = back.map { $0 - pick.outward } ?? 0
        let c = cos(theta)
        let s = sin(theta)
        var wherePoints: [Int: Point2D] = [:]
        for coreAtom in core.atoms {
            let dx = coreAtom.point.x - origin.point.x
            let dy = coreAtom.point.y - origin.point.y
            wherePoints[coreAtom.id] = Point2D(
                x: at.x + dx * c - dy * s,
                y: at.y + dx * s + dy * c
            )
        }
        return .skeleton(
            atom: atom,
            core: core,
            pick: pick.atom,
            wherePoints: wherePoints,
            points: points,
            alternatives: alternatives,
            attachmentCount: count
        )
    }

    static func commitTyping(_ state: inout EditorState, _ zoom: Double) {
        guard case .typing = state.mode, let preview = typedPreview(state, zoom) else {
            state.mode = .idle
            return
        }
        state.mode = .idle

        switch preview {
        case .sprout(let atom, let points, _, let label, _, let room):
            pushUndo(&state)
            if let room { state.document = room.document }
            var from = atom
            for (index, point) in points.enumerated() {
                let moleculeID = EditorDocument.moleculeID(state.document, containing: from)
                let next = EditorDocument.addAtom(&state.document, at: point.point, into: moleculeID)
                EditorDocument.addBond(
                    &state.document,
                    from: from,
                    to: next,
                    order: point.order,
                    stereo: point.stereo
                )
                from = next
                if index == points.count - 1 {
                    setTokens(next, label, &state)
                }
            }
            state.hotAtom = nil

        case .skeleton(let atom, let core, let pick, let wherePoints, let points, _, _):
            pushUndo(&state)
            var from = atom
            for point in points {
                let moleculeID = EditorDocument.moleculeID(state.document, containing: from)
                let next = EditorDocument.addAtom(&state.document, at: point.point, into: moleculeID)
                EditorDocument.addBond(
                    &state.document,
                    from: from,
                    to: next,
                    order: point.order,
                    stereo: point.stereo
                )
                from = next
            }
            var idMap: [Int: AtomID] = [pick: from]
            for coreAtom in core.atoms {
                if coreAtom.id == pick {
                    setTokens(from, coreAtom.tokens, &state)
                    continue
                }
                guard let point = wherePoints[coreAtom.id] else { continue }
                let moleculeID = EditorDocument.moleculeID(state.document, containing: from)
                let id = EditorDocument.addAtom(&state.document, at: point, into: moleculeID)
                setTokens(id, coreAtom.tokens, &state)
                idMap[coreAtom.id] = id
            }
            for bond in core.bonds {
                guard let first = idMap[bond.a], let second = idMap[bond.b] else { continue }
                if let existing = EditorDocument.bondBetween(state.document, first, second) {
                    setBondOrder(existing.id, order: bond.order, &state)
                } else {
                    EditorDocument.addBond(&state.document, from: first, to: second, order: bond.order)
                }
            }
            state.hotAtom = nil

        case .replace(let atom, let label, _, _):
            guard EditorDocument.atom(state.document, atom)?.tokens != label else { return }
            pushUndo(&state)
            setTokens(atom, label, &state)
            state.hotAtom = nil
        }
    }

    // MARK: - Hints

    static func hint(_ state: EditorState, typed: TypedPreview?) -> String {
        if !state.note.isEmpty { return state.note }
        if case .tuning = state.mode {
            return "Release to commit. Blue when it locks to a standard. Hold Shift to keep the far side's direction"
        }
        if case .grabbing(let grab) = state.mode {
            return grab.copy ? "Release to duplicate. Esc cancels" : "Release to move. Esc cancels"
        }
        if case .naming(let naming) = state.mode {
            return EditorSkeletons.core(for: naming.text) != nil
                ? "Click or press Return to place"
                : "Type a skeleton name (indole, py, naph, quinoline, furan …)"
        }
        if case .typing = state.mode {
            switch typed {
            case .skeleton(_, _, _, _, _, _, let count):
                return "Attach the skeleton. Tab changes the attachment atom (\(count) sites). Return commits"
            case .sprout:
                return "Space grows. ← → turns, ↑ ↓ wedge and hash. Return commits, Esc cancels"
            default:
                return "Type replaces the atom. Return commits, Esc cancels"
            }
        }
        if case .pen(let pen) = state.mode {
            return pen.phase == .latch
                ? "Move and click to commit a bond, then keep going. Click the same place again or Esc stops"
                : "Release to commit. Drag back to remove"
        }

        let placementName = state.placement.name
        switch state.hover {
        case .atom:
            return "Type to replace. Space grows a bond (n, ␣ome, ␣␣oh, =o, ␣#n). Delete removes"
        case .bond:
            return "Click cycles single, double, triple. Drag or ← → adjusts the angle, Shift+← → the length (⌥ keeps the far side's direction). ↑ wedge, ↓ hash"
        case .ring:
            return "Click to add or remove alternating double bonds"
        case .stamp(_, let how):
            return "Click to place a \(placementName). Number keys 1–8 choose a bond or ring"
                + (how == .free ? ". Drag for a chain" : "")
        case .reactionHandle:
            return "Drag the arrow handle to create a reaction step"
        case .reactionArrow:
            return "Click to edit the reagents"
        case .none:
            return state.document.molecules.isEmpty
                ? "Click to place a \(placementName). Drag for a chain, type a name for a skeleton"
                : "Now placing a \(placementName). Drag from an atom / click beside a bond / ⌥drag duplicate, ⌘drag move"
        }
    }
}
