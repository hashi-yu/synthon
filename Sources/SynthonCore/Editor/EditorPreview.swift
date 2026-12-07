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
            if case .sprout(_, _, _, _, let room, _, _) = result.typed {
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

        let liveCaret = state.caret.flatMap { EditorDocument.atom(state.document, $0) == nil ? nil : $0 }
        if case .typing(let typing) = state.mode, !typing.segments.isEmpty,
           let atom = EditorDocument.atom(state.document, typing.atom) {
            let labeled = atom.tokens != nil || !typing.text.isEmpty
            let center = EditorDocument.worldPosition(state.document, typing.atom) ?? .zero
            result.startDot = StartDot(
                atom: typing.atom,
                point: Point2D(x: center.x, y: center.y + (labeled ? 13 : 0))
            )
            result.documentCaret = nil
        } else {
            result.documentCaret = liveCaret
        }

        result.tune = tuneInfo(state, scale)
        result.hint = hint(state, typed: result.typed)
        return result
    }

    // MARK: - Overlay marks

    /// Every mark drawn over the document comes from here, so drawing and the
    /// tests read the same value. A missing or doubled mark is observable.
    public static func overlayMarks(_ state: EditorState, zoom: Double) -> EditorOverlay {
        let preview = preview(state, zoom: zoom)
        var marks = EditorOverlay()
        if let pen = preview.pen {
            marks.railCandidates = pen.candidates
            marks.railGuide = pen.tip
            marks.railTip = pen.tip
            if pen.createdCount >= 3 {
                marks.railCarbonText = "C\(pen.createdCount)"
            }
            return marks
        }
        marks.caret = preview.documentCaret
        marks.startDot = preview.startDot
        switch preview.typed {
        case .sprout(_, _, _, _, _, _, let caret):
            marks.runCaret = caret
        case .skeleton(_, _, _, _, _, _, _, _, let caret, _):
            marks.runCaret = caret
        default:
            break
        }
        return marks
    }

    // MARK: - Typed labels

    static func typedPreview(_ state: EditorState, _ zoom: Double) -> TypedPreview? {
        guard case .typing(let typing) = state.mode,
              let atom = EditorDocument.atom(state.document, typing.atom),
              let atomPoint = EditorDocument.worldPosition(state.document, typing.atom) else {
            return nil
        }
        let tip = tipText(typing)
        var parsed = Chemistry.parseTyped(tip)
            ?? (typing.segments.isEmpty ? nil : ParsedLabel(label: nil, freeValence: 4))
        guard var parsedValue = parsed else { return nil }

        let head = headOf(typing)

        if let core = EditorSkeletons.runCore(for: tip) {
            let form = typing.form ?? EditorSkeletons.defaultForm(for: tip)
            if form == .text, let label = EditorSkeletons.textForm(for: tip) {
                parsedValue = ParsedLabel(label: label, freeValence: 1)
                parsed = parsedValue
            } else {
                return skeletonPreview(
                    atom: typing.atom,
                    atomPoint: atomPoint,
                    core: core,
                    typedText: tip,
                    typing: typing,
                    head: head,
                    state,
                    zoom
                )
            }
        }

        let sum = EditorDocument.orderSum(state.document, typing.atom)
        let fits = parsedValue.freeValence >= sum

        if typing.segments.isEmpty {
            let neighborAtoms = EditorDocument.neighbors(state.document, typing.atom)
                .compactMap { EditorDocument.atom(state.document, $0) }
            let dx = neighborAtoms.reduce(0.0) { $0 + ($1.localPosition.x - atom.localPosition.x) }
            let layout = Chemistry.groups(
                tokens: parsedValue.label ?? ["C"],
                orderSum: sum,
                neighborDX: dx,
                hasNeighbor: !neighborAtoms.isEmpty
            )
            return .replace(atom: typing.atom, label: parsedValue.label, layout: layout, bad: !fits)
        }

        let room = roomPreview(atom: typing.atom, atomPoint: atomPoint, first: typing.segments.first, state: state)
        var chain = chainFrom(atom: typing.atom, segments: typing.segments, room: room, state)
        labelChain(&chain.points, typing: typing, tip: parsedValue.label, start: atomPoint)
        let rootPoints = chain.points.filter { $0.parent == -1 }
        let headLayout = startHead(
            head: head,
            atomTokens: atom.tokens,
            rootPoints: rootPoints,
            typing: typing,
            state: state
        )
        let caret = runCaret(
            typing: typing,
            points: chain.points,
            atomPoint: atomPoint,
            startLabeled: atom.tokens != nil || head != nil
        )
        return .sprout(
            atom: typing.atom,
            points: chain.points,
            alternatives: chain.alternatives,
            label: parsedValue.label,
            room: room,
            head: headLayout,
            caret: caret
        )
    }

    static func headOf(_ typing: TypingState) -> TypingHead? {
        guard !typing.segments.isEmpty, !typing.text.isEmpty,
              let parsed = Chemistry.parseTyped(typing.text) else { return nil }
        return TypingHead(tokens: parsed.label, layout: nil)
    }

    /// The start atom's label while a run has bonds: the typed text if there is
    /// one, otherwise the atom's existing label, with pending root bonds counted
    /// so an over-full start atom turns red as it does in the prototype.
    static func startHead(
        head: TypingHead?,
        atomTokens: [String]?,
        rootPoints: [PreviewPoint],
        typing: TypingState,
        state: EditorState
    ) -> TypingHead? {
        guard head != nil || (atomTokens != nil && !rootPoints.isEmpty) else { return nil }
        let startingAtom = typing.atom
        // A typed head replaces the label, even with plain carbon (nil tokens).
        let tokens = head.map(\.tokens) ?? atomTokens
        let orderSum = EditorDocument.orderSum(state.document, startingAtom)
            + rootPoints.reduce(0) { $0 + $1.order.rawValue }
        guard let atom = EditorDocument.atom(state.document, startingAtom) else { return nil }
        let neighbors = EditorDocument.neighbors(state.document, startingAtom)
            .compactMap { EditorDocument.atom(state.document, $0) }
        let dx = neighbors.reduce(0.0) { $0 + ($1.localPosition.x - atom.localPosition.x) }
            + rootPoints.reduce(0.0) { $0 + ($1.point.x - (atom.localPosition.x + (state.document.molecule(containing: startingAtom)?.origin.x ?? 0))) }
        let layout = Chemistry.groups(
            tokens: tokens ?? ["C"],
            orderSum: orderSum,
            neighborDX: dx,
            hasNeighbor: !neighbors.isEmpty || !rootPoints.isEmpty
        )
        return TypingHead(tokens: tokens, layout: layout)
    }

    /// Labels every preview atom from its segment text. The tip label is
    /// replaced by `tip`; an intermediate atom whose text has no parsed label
    /// echoes its tokens so a lone "c" still shows as C.
    static func labelChain(_ points: inout [PreviewPoint], typing: TypingState, tip: [String]?, start: Point2D) {
        let current = typing.caretIndex
        for index in points.indices {
            let text = typing.segments[index].text
            points[index].tokens = Chemistry.parseTyped(text)?.label
            if index == points.count - 1 {
                points[index].tokens = tip
            }
            if index == current,
               points[index].tokens == nil,
               !currentText(typing).isEmpty {
                points[index].echo = Chemistry.tokenize(currentText(typing))
            }
        }
        for index in points.indices {
            let shown = points[index].tokens ?? points[index].echo
            guard let shown else { continue }
            let children = points.indices.filter { points[$0].parent == index }
            let orderSum = points[index].order.rawValue
                + children.reduce(0) { $0 + points[$1].order.rawValue }
            // The start atom is the parent of a root point.
            let parentPoint = points[index].parent >= 0
                ? points[points[index].parent].point
                : start
            let dx = parentPoint.x - points[index].point.x
                + children.reduce(0.0) { $0 + points[$1].point.x - points[index].point.x }
            points[index].layout = Chemistry.groups(
                tokens: shown,
                orderSum: orderSum,
                neighborDX: dx,
                hasNeighbor: true
            )
        }
    }

    static func runCaret(
        typing: TypingState,
        points: [PreviewPoint],
        atomPoint: Point2D,
        startLabeled: Bool
    ) -> RunCaret? {
        guard !points.isEmpty else { return nil }
        let index = typing.caretIndex
        let point = index < 0
            ? atomPoint
            : (points.indices.contains(index) ? points[index].point : nil)
        guard let point else { return nil }
        let labeled = index < 0
            ? startLabeled
            : points.indices.contains(index) && points[index].layout != nil
        let radius = labeled ? 9.0 : (index < 0 ? 7.0 : 5.0)
        return RunCaret(point: point, radius: radius)
    }

    /// Each typed bond symbol is one segment. The first segment uses the open
    /// sprout directions; later segments turn 60° left, straight, or right.
    static func chainFrom(
        atom: AtomID,
        segments: [TypingSegment],
        room: RoomPreview? = nil,
        _ state: EditorState
    ) -> ChainResult {
        guard let atomPoint = EditorDocument.worldPosition(state.document, atom) else {
            return ChainResult(points: [], alternatives: [])
        }
        let length = EditorDocument.bondLength
        var points: [PreviewPoint] = []
        var alternatives: [Point2D] = []

        for (index, segment) in segments.enumerated() {
            let parent = segment.from
            let parentPoint = parent < 0 ? atomPoint : points[parent].point
            let parentAngle = parent < 0 ? 0 : points[parent].angle
            let siblings = points.indices
                .filter { points[$0].parent == parent }
                .map { points[$0].angle }

            let options: [Double]
            let defaultValue: Int
            if parent < 0 {
                var candidates = EditorGeometry.sproutCandidates(state.document, atom)
                if candidates.isEmpty {
                    candidates = [EditorGeometry.SproutCandidate(
                        point: EditorGeometry.point(atomPoint, angle: 0, length: length),
                        angle: 0
                    )]
                }
                var open = candidates.filter { candidate in
                    siblings.allSatisfy { EditorGeometry.angleDifference($0, candidate.angle) >= EditorGeometry.radians(50) }
                }
                if open.isEmpty { open = candidates }
                var sortedOptions = open.map { EditorGeometry.normalizedAngle($0.angle) }
                let target = index == 0 ? room.map { EditorGeometry.normalizedAngle($0.newAngle) } : nil
                if let target, !sortedOptions.contains(where: { abs($0 - target) < 1e-9 }) {
                    sortedOptions.append(target)
                }
                sortedOptions.sort()
                options = sortedOptions
                if let target {
                    defaultValue = sortedOptions.firstIndex(where: { abs($0 - target) < 1e-9 }) ?? 0
                } else {
                    let firstAngle = EditorGeometry.normalizedAngle(open[0].angle)
                    defaultValue = sortedOptions.firstIndex(where: { abs($0 - firstAngle) < 1e-9 }) ?? 0
                }
            } else {
                var turnOptions = [
                    parentAngle - EditorGeometry.radians(60),
                    parentAngle,
                    parentAngle + EditorGeometry.radians(60)
                ]
                func roomAt(_ angle: Double) -> Double {
                    let candidate = EditorGeometry.point(parentPoint, angle: angle, length: length)
                    let existing = EditorDocument.allAtoms(state.document).map { $0.point }
                    let earlier = points.indices
                        .filter { $0 != parent }
                        .map { points[$0].point }
                    return (existing + earlier).map { $0.distance(to: candidate) }.min() ?? 999
                }
                if !siblings.isEmpty {
                    let open = turnOptions.filter { option in
                        siblings.allSatisfy { EditorGeometry.angleDifference($0, option) >= EditorGeometry.radians(50) }
                    }
                    if !open.isEmpty { turnOptions = open }
                    var best = 0
                    for (optionIndex, option) in turnOptions.enumerated()
                    where roomAt(option) > roomAt(turnOptions[best]) + 1e-6 {
                        best = optionIndex
                    }
                    defaultValue = best
                } else if segment.order == .triple || segments[parent].order == .triple {
                    defaultValue = 1
                } else {
                    // Equal room picks the first option, as the prototype's >= does
                    // on its exact ties; the tolerance absorbs rounding at 36 pt.
                    defaultValue = roomAt(turnOptions[0]) >= roomAt(turnOptions[2]) - 1e-6 ? 0 : 2
                }
                options = turnOptions
            }

            let count = options.count
            let flip = sin(options[defaultValue]) > 1e-6 ? -1.0 : 1.0
            let selected = ((defaultValue + segment.turn * Int(flip)) % count + count) % count
            let angle = options[selected]
            alternatives = options.enumerated()
                .filter { $0.offset != selected }
                .map { EditorGeometry.point(parentPoint, angle: $0.element, length: length) }
            let point = EditorGeometry.point(parentPoint, angle: angle, length: length)
            points.append(PreviewPoint(
                point: point,
                order: segment.order,
                parent: parent,
                angle: angle
            ))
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
        typedText: String,
        typing: TypingState,
        head: TypingHead?,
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
            let chain = chainFrom(atom: atom, segments: typing.segments, state)
            points = chain.points
            alternatives = chain.alternatives
            guard let last = points.last else { return nil }
            at = last.point
            let previous = last.parent >= 0 ? points[last.parent].point : atomPoint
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
        // The chain before the last atom keeps its labels; the last atom becomes
        // the skeleton's attachment atom.
        for pointIndex in points.indices {
            let text = typing.segments[pointIndex].text
            points[pointIndex].tokens = Chemistry.parseTyped(text)?.label
            if pointIndex == points.count - 1 { points[pointIndex].tokens = nil }
        }
        labelChain(&points, typing: typing, tip: nil, start: atomPoint)
        if points.indices.contains(points.count - 1) {
            points[points.count - 1].tokens = nil
            points[points.count - 1].layout = nil
        }
        let rootPoints = points.filter { $0.parent == -1 }
        let headLayout = startHead(
            head: head,
            atomTokens: EditorDocument.atom(state.document, atom)?.tokens,
            rootPoints: rootPoints,
            typing: typing,
            state: state
        )
        let caret = runCaret(
            typing: typing,
            points: points,
            atomPoint: atomPoint,
            startLabeled: EditorDocument.atom(state.document, atom)?.tokens != nil || head != nil
        )
        return .skeleton(
            atom: atom,
            core: core,
            pick: pick.atom,
            wherePoints: wherePoints,
            points: points,
            alternatives: alternatives,
            attachmentCount: count,
            head: headLayout,
            caret: caret,
            position: core.locant(for: pick.atom)
        )
    }

    /// Tab steps to the next way the word can come out, skipping forms that
    /// look the same.
    static func cycleForm(
        _ typing: inout TypingState,
        direction: Int,
        _ state: EditorState,
        _ zoom: Double
    ) {
        let word = currentText(typing)
        guard let core = EditorSkeletons.runCore(for: word) else { return }
        let attachmentCount = core.attachments.count
        let textForm = EditorSkeletons.textForm(for: word)
        let structs = (0..<attachmentCount).map { (form: SkeletonForm.structure, attachment: $0) }
        let list: [(form: SkeletonForm, attachment: Int)]
        if textForm == nil {
            list = structs
        } else if word == "ph" {
            list = [(.text, 0)] + structs
        } else {
            list = structs + [(.text, 0)]
        }
        guard !list.isEmpty else { return }
        let currentForm = typing.form ?? EditorSkeletons.defaultForm(for: word)
        let currentAttachment = attachmentCount == 0 ? 0 : ((typing.attachment % attachmentCount) + attachmentCount) % attachmentCount
        let initial = max(0, list.firstIndex {
            $0.form == currentForm && (currentForm == .text || $0.attachment == currentAttachment)
        } ?? 0)

        func signature(_ form: SkeletonForm, _ attachment: Int) -> String {
            var copy = typing
            copy.form = form
            copy.attachment = attachment
            var temp = state
            temp.mode = .typing(copy)
            guard let preview = typedPreview(temp, zoom),
                  case .skeleton(_, let core, _, let wherePoints, _, _, _, _, _, _) = preview else {
                return "text"
            }
            return core.atoms.map { coreAtom -> String in
                let point = wherePoints[coreAtom.id] ?? .zero
                let tokens = coreAtom.tokens?.joined() ?? ""
                return "\(Int(point.x.rounded())),\(Int(point.y.rounded()))\(tokens)"
            }.sorted().joined(separator: ";")
        }

        let startSignature = signature(list[initial].form, list[initial].attachment)
        for step in 1..<list.count {
            let candidate = list[(((initial + direction * step) % list.count) + list.count) % list.count]
            if signature(candidate.form, candidate.attachment) != startSignature {
                typing.form = candidate.form
                typing.attachment = candidate.attachment
                return
            }
        }
        typing.form = list[initial].form
        typing.attachment = list[initial].attachment
    }

    /// Commits the whole run as one undo step and returns each made atom by its
    /// segment index, plus -1 for the start atom.
    @discardableResult
    static func commitTyping(_ state: inout EditorState, _ zoom: Double) -> [Int: AtomID] {
        guard case .typing(let typing) = state.mode else { return [:] }
        let preview = typedPreview(state, zoom)
        state.mode = .idle
        guard let preview else { return [:] }
        var made: [Int: AtomID] = [-1: typing.atom]

        switch preview {
        case .sprout(let atom, let points, _, _, let room, let head, _):
            pushUndo(&state)
            if let room { state.document = room.document }
            if let head { setTokens(atom, head.tokens, &state) }
            var from = atom
            for (index, point) in points.enumerated() {
                let source = point.parent < 0 ? atom : (made[point.parent] ?? from)
                let moleculeID = EditorDocument.moleculeID(state.document, containing: source)
                let next = EditorDocument.addAtom(&state.document, at: point.point, into: moleculeID)
                EditorDocument.addBond(
                    &state.document,
                    from: source,
                    to: next,
                    order: point.order,
                    stereo: point.stereo
                )
                from = next
                made[index] = next
                if let tokens = point.tokens { setTokens(next, tokens, &state) }
            }

        case .skeleton(let atom, let core, let pick, let wherePoints, let points, _, _, let head, _, _):
            pushUndo(&state)
            if let head { setTokens(atom, head.tokens, &state) }
            var from = atom
            for (index, point) in points.enumerated() {
                let source = point.parent < 0 ? atom : (made[point.parent] ?? from)
                let moleculeID = EditorDocument.moleculeID(state.document, containing: source)
                let next = EditorDocument.addAtom(&state.document, at: point.point, into: moleculeID)
                EditorDocument.addBond(
                    &state.document,
                    from: source,
                    to: next,
                    order: point.order,
                    stereo: point.stereo
                )
                from = next
                made[index] = next
                if let tokens = point.tokens { setTokens(next, tokens, &state) }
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

        case .replace(let atom, let label, _, _):
            guard EditorDocument.atom(state.document, atom)?.tokens != label else { return made }
            pushUndo(&state)
            setTokens(atom, label, &state)
        }
        return made
    }

    // MARK: - Hints

    static func hint(_ state: EditorState, typed: TypedPreview?) -> String {
        if !state.note.isEmpty { return state.note }
        if case .tuning = state.gesture {
            return "Release to commit. Blue when it locks to a standard. Hold Shift to keep the far side's direction"
        }
        if case .grabbing(let grab) = state.gesture {
            return grab.copy ? "Release to duplicate. Esc cancels" : "Release to move. Esc cancels"
        }
        if case .naming(let naming) = state.mode {
            return EditorSkeletons.core(for: naming.text) != nil
                ? "Click or press Return to place"
                : "Type a skeleton name (indole, py, naph, quinoline, furan …)"
        }
        let liveCaret = state.caret.map { EditorDocument.atom(state.document, $0) != nil } ?? false
        if case .typing(let typing) = state.mode {
            let core = currentCore(typing)
            if !typing.segments.isEmpty, core == nil {
                return "Letters and bonds go to the ringed atom. Arrows move the ring, Esc sends it to the dot, , . turn it. Return commits, ⌘Z steps back one key"
            }
            if core != nil, EditorSkeletons.textForm(for: currentText(typing)) != nil {
                let form = typing.form ?? EditorSkeletons.defaultForm(for: currentText(typing))
                return "Tab switches between text and structure (now \(form == .text ? "text" : "structure")). Return commits"
            }
            switch typed {
            case .skeleton(_, _, _, _, _, _, let count, _, _, _):
                return "Attach the skeleton. Tab changes the attachment atom (\(count) sites). Return commits"
            case .sprout:
                return "Space grows. , . turn it. Return commits, Esc cancels"
            default:
                return "Type replaces the atom. Return commits, Esc cancels"
            }
        }
        if case .pen = state.mode {
            return "Release to commit. Drag back to remove"
        }

        let placementName = state.placement.name
        if liveCaret {
            return "Type at the caret (␣cooh, n␣, ␣=o␣ome). Arrows move it, click an atom to move it, Esc removes it"
        }
        switch state.hover {
        case .atom:
            return "Click to place the caret. Drag to pull a chain"
        case .bond:
            return "Click cycles single, double, triple. Drag or , . adjusts the angle, Shift+, . the length (⌥ keeps the far side's direction)"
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
