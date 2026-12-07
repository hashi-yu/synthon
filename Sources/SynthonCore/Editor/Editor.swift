import Foundation

/// The single pure entry point for point-and-type drawing. No AppKit types.
public enum Editor {
    public static func hit(_ state: EditorState, at point: Point2D, zoom: Double) -> EditorHit {
        EditorGeometry.hit(
            state.document,
            at: point,
            zoom: max(zoom, 0.01),
            placement: state.placement,
            shiftHeld: state.reactionHandleVisible
        )
    }

    public static func handle(_ event: EditorEvent, state: inout EditorState, zoom: Double) {
        let scale = max(zoom, 0.01)
        let handleWasVisible = state.reactionHandleVisible
        switch event {
        case .pointerDown(let point, let button, let modifiers):
            pointerDown(point, button, modifiers, &state, scale)
        case .pointerMove(let point, let modifiers):
            pointerMove(point, modifiers, &state, scale)
        case .pointerUp(let point, let button, let modifiers):
            pointerUp(point, button, modifiers, &state, scale)
        case .key(let key, let modifiers):
            // Whatever a key changes in the document, the hover target follows
            // it, as a pointer move would. A , or . nudge keeps the nudged bond.
            let before = state.document
            keyDown(key, modifiers, &state, scale)
            if state.document != before, key != .comma, key != .period,
               state.pointer.x > -900, followsPointer(state) {
                state.hover = hit(state, at: state.pointer, zoom: scale)
            }
        case .modifiers(let modifiers):
            state.shiftHeld = modifiers.contains(.shift)
            if state.gesture == nil {
                switch state.mode {
                case .idle, .typing, .naming:
                    if state.pointer.x > -900 { state.hover = hit(state, at: state.pointer, zoom: scale) }
                default:
                    break
                }
            }
        case .undo:
            undo(&state, scale)
        case .redo:
            redo(&state, scale)
        case .clear:
            clear(&state, scale)
        }

        // A press or a held gesture keeps hover on its target. Otherwise hover
        // follows the handle when it shows or hides.
        let handleVisible = state.reactionHandleVisible
        if handleVisible != handleWasVisible, state.gesture == nil, state.pointer.x > -900 {
            switch state.mode {
            case .pressing:
                break
            default:
                if handleVisible {
                    state.hover = hit(state, at: state.pointer, zoom: scale)
                } else if case .reactionHandle = state.hover {
                    state.hover = hit(state, at: state.pointer, zoom: scale)
                }
            }
        }
    }

    static func followsPointer(_ state: EditorState) -> Bool {
        if state.gesture != nil { return false }
        switch state.mode {
        case .pen: return false
        default: return true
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

    // MARK: - Edits that take atoms away

    /// Every erase goes through here. A press or drag in progress ends first,
    /// as on release. When the erase takes the caret atom, including an atom
    /// pruned with its last bond, the caret moves to a former neighbor.
    static func erase(_ state: inout EditorState, _ zoom: Double, _ remove: (Document) -> Document) {
        let heirs = state.caret.map { EditorDocument.neighbors(state.document, $0) } ?? []
        endGesture(&state)
        pushUndo(&state)
        state.document = EditorDocument.prune(remove(state.document))
        settle(&state, heirs: heirs, zoom)
    }

    /// Puts back a stored document. Undo, redo and every cancel go through here.
    static func restore(_ document: Document, _ state: inout EditorState, _ zoom: Double) {
        state.document = document
        settle(&state, zoom)
    }

    /// Every edit that takes atoms or bonds away ends here, so nothing still
    /// points at them. The caret moves to the first of `heirs` that survives,
    /// or else goes away.
    static func settle(_ state: inout EditorState, heirs: [AtomID] = [], _ zoom: Double) {
        if let caret = state.caret, EditorDocument.atom(state.document, caret) == nil {
            state.caret = heirs.first { EditorDocument.atom(state.document, $0) != nil }
        }
        state.hover = state.pointer.x > -900 ? hit(state, at: state.pointer, zoom: zoom) : .none
        state.nudge = nil
    }

    /// Ends a held move, copy or bond adjustment as a release does. Typed input
    /// keeps running; only the transient press is dropped.
    static func endGesture(_ state: inout EditorState) {
        guard let gesture = state.gesture else {
            if case .pressing = state.mode { state.mode = .idle }
            return
        }
        switch gesture {
        case .grabbing(let grab):
            if grab.moved { pushSnapshot(&state, grab.snapshot) }
        case .tuning(let tune):
            if tune.moved { pushSnapshot(&state, tune.snapshot) }
        }
        state.gesture = nil
        if case .pressing = state.mode { state.mode = .idle }
    }

    /// Replaces the document from outside the editor (demo load, reaction step,
    /// reagent edit) and records one undo step.
    public static func replaceDocument(_ document: Document, state: inout EditorState, zoom: Double) {
        pushUndo(&state)
        state.mode = .idle
        state.gesture = nil
        restore(document, &state, max(zoom, 0.01))
    }

    static func undo(_ state: inout EditorState, _ zoom: Double) {
        if case .pen = state.mode {
            cancelPen(&state, zoom)
            return
        }
        if case .typing = state.mode {
            stepBack(&state)
            state.hover = hit(state, at: state.pointer, zoom: zoom)
            return
        }
        endGesture(&state)
        state.mode = .idle
        guard let previous = state.undoStack.popLast() else { return }
        state.redoStack.append(state.document)
        restore(previous, &state, zoom)
    }

    /// Redo exists only in the app. With nothing to redo it changes nothing;
    /// otherwise it ends a drag the way undo does.
    static func redo(_ state: inout EditorState, _ zoom: Double) {
        if state.redoStack.isEmpty { return }
        if case .pen = state.mode {
            cancelPen(&state, zoom)
            return
        }
        endGesture(&state)
        state.mode = .idle
        guard let next = state.redoStack.popLast() else { return }
        state.undoStack.append(state.document)
        restore(next, &state, zoom)
    }

    static func clear(_ state: inout EditorState, _ zoom: Double) {
        if case .pen = state.mode { cancelPen(&state, zoom) }
        if !state.document.molecules.isEmpty {
            erase(&state, zoom) { _ in Document() }
        }
        state.mode = .idle
        state.gesture = nil
        state.hover = .none
        state.note = ""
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
        state.shiftHeld = modifiers.contains(.shift)
        state.nudge = nil
        state.note = ""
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
            if case .pen = state.mode { cancelPen(&state, zoom) }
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
                state.gesture = .grabbing(GrabState(
                    atoms: atoms,
                    copy: modifiers.contains(.option),
                    start: point,
                    last: point,
                    snapshot: state.document
                ))
                return
            }
        }

        let candidate = hit(state, at: point, zoom: zoom)
        if case .atom(let atom) = candidate {
            startPen(atom, startCreated: nil, from: PressState(start: point, hit: candidate), &state)
            state.hover = .none
            return
        }
        state.mode = .pressing(PressState(start: point, hit: candidate))
        state.hover = candidate
    }

    static func pointerMove(
        _ point: Point2D,
        _ modifiers: EditorModifiers,
        _ state: inout EditorState,
        _ zoom: Double
    ) {
        state.pointer = point
        state.shiftHeld = modifiers.contains(.shift)
        switch state.gesture {
        case .grabbing:
            grabMove(point, &state, zoom)
            return
        case .tuning(var tune):
            tuneDrag(&tune, to: point, keep: modifiers.contains(.shift), &state)
            state.gesture = .tuning(tune)
            return
        case nil:
            break
        }
        switch state.mode {
        case .pen(var pen):
            pen.moved = max(pen.moved, point.distance(to: pen.down))
            state.mode = .pen(pen)
            penUpdate(point, &state, zoom)
        case .pressing(var press):
            if point.distance(to: press.start) > 5 / zoom {
                press.moved = true
                state.mode = .pressing(press)
                switch press.hit {
                case .bond(let bond):
                    if var tune = tuneStart(bond, at: press.start, grabbed: nil, state) {
                        tuneDrag(&tune, to: point, keep: modifiers.contains(.shift), &state)
                        state.gesture = .tuning(tune)
                    } else {
                        state.note = "A ring bond cannot be adjusted"
                    }
                case .stamp, .none:
                    let snapshot = state.document
                    let atom = EditorDocument.addAtom(&state.document, at: press.start)
                    startPen(atom, startCreated: snapshot, from: press, &state)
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
            state.note = ""
            state.hover = hit(state, at: point, zoom: zoom)
        }
    }

    static func pointerUp(
        _ point: Point2D,
        _ button: EditorButton,
        _ modifiers: EditorModifiers,
        _ state: inout EditorState,
        _ zoom: Double
    ) {
        state.pointer = point
        state.shiftHeld = modifiers.contains(.shift)
        if state.gesture != nil {
            endGesture(&state)
            state.hover = hit(state, at: point, zoom: zoom)
            return
        }
        guard button == .left else { return }

        switch state.mode {
        case .pen(let pen):
            if pen.moved < 4 / zoom && pen.steps.isEmpty && pen.created.isEmpty {
                let start = pen.nodes.first
                cancelPen(&state, zoom)
                if let start { state.caret = start }
            } else {
                if let tip = pen.nodes.last,
                   pen.steps.isEmpty,
                   let tipPoint = EditorDocument.worldPosition(state.document, tip),
                   point.distance(to: tipPoint) >= 8 / zoom,
                   let best = penBest(point, tip: tip, previous: nil, &state, zoom).candidate {
                    penStep(best, &state, zoom)
                }
                commitPen(&state, zoom)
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
        state.shiftHeld = modifiers.contains(.shift)

        // , and . turn the growing bond or the bond under the pointer.
        if (key == .comma || key == .period),
           !modifiers.contains(.command), !modifiers.contains(.control) {
            let sign = key == .period ? 1.0 : -1.0
            let typingActive: Bool
            if case .typing = state.mode { typingActive = true } else { typingActive = false }
            let penActive: Bool
            if case .pen = state.mode { penActive = true } else { penActive = false }
            let namingActive: Bool
            if case .naming = state.mode { namingActive = true } else { namingActive = false }
            if penActive || namingActive { return }
            if typingActive, case .typing(var typing) = state.mode {
                let index = typing.caretIndex
                guard index >= 0 else { return }
                snap(&typing)
                typing.segments[index].turn += key == .period ? 1 : -1
                state.mode = .typing(typing)
                return
            }
            if tuneKey(
                angleDelta: modifiers.contains(.shift) ? 0 : sign * EditorGeometry.radians(1),
                lengthDelta: modifiers.contains(.shift) ? sign * tuneScale : 0,
                keep: modifiers.contains(.option),
                &state,
                zoom
            ) {
                return
            }
            return
        }

        // A bare arrow moves the caret. Inside a run it moves the run's caret.
        if key == .arrowLeft || key == .arrowRight || key == .arrowUp || key == .arrowDown,
           !modifiers.contains(.command), !modifiers.contains(.control) {
            let typingActive: Bool
            if case .typing = state.mode { typingActive = true } else { typingActive = false }
            let penActive: Bool
            if case .pen = state.mode { penActive = true } else { penActive = false }
            let namingActive: Bool
            if case .naming = state.mode { namingActive = true } else { namingActive = false }
            if penActive || namingActive { return }
            if typingActive, case .typing(var typing) = state.mode {
                if !modifiers.contains(.shift),
                   EditorSkeletons.runCore(for: tipText(typing)) == nil,
                   let target = growTargets(typing, state, zoom)[navDirection(for: key) ?? .right] {
                    typing.cur = target
                    state.mode = .typing(typing)
                }
                return
            }
            if modifiers.contains(.shift) { return }
            if let caret = state.caret, EditorDocument.atom(state.document, caret) != nil {
                moveCaret(caret, key, &state)
            }
            return
        }

        // Every other combination does nothing, as in the prototype.
        if modifiers.contains(.option) || modifiers.contains(.command) || modifiers.contains(.control) {
            return
        }

        if key == .escape {
            if case .typing(var typing) = state.mode, !typing.segments.isEmpty {
                if EditorSkeletons.runCore(for: tipText(typing)) == nil { typing.cur = -1 }
                state.mode = .typing(typing)
                return
            }
            let typingActive: Bool
            if case .typing = state.mode { typingActive = true } else { typingActive = false }
            let namingActive: Bool
            if case .naming = state.mode { namingActive = true } else { namingActive = false }
            let penActive: Bool
            if case .pen = state.mode { penActive = true } else { penActive = false }
            if !typingActive, !namingActive, !penActive { state.caret = nil }
            switch state.mode {
            case .pen:
                cancelPen(&state, zoom)
            case .typing, .naming:
                state.mode = .idle
            case .idle, .pressing:
                break
            }
            switch state.gesture {
            case .grabbing(let grab):
                state.gesture = nil
                restore(grab.snapshot, &state, zoom)
            case .tuning(let tune):
                state.gesture = nil
                state.mode = .pressing(PressState(start: tune.start, hit: .bond(tune.bond), moved: true))
                restore(tune.snapshot, &state, zoom)
            case nil:
                break
            }
            return
        }

        if key == .returnKey {
            if case .naming(let naming) = state.mode {
                state.mode = .idle
                if let core = EditorSkeletons.core(for: naming.text) {
                    let map = placeCore(core, at: state.pointer, &state)
                    if let first = core.atoms.first {
                        state.caret = map[first.id]
                    }
                }
                state.hover = hit(state, at: state.pointer, zoom: zoom)
                return
            }
            if case .typing(let typing) = state.mode {
                let start = typing.atom
                let index = typing.segments.isEmpty ? -1 : growFrom(typing)
                let map = commitTyping(&state, zoom)
                if let mapped = map[index], EditorDocument.atom(state.document, mapped) != nil {
                    state.caret = mapped
                } else if EditorDocument.atom(state.document, start) != nil {
                    state.caret = start
                } else {
                    state.caret = nil
                }
                return
            }
            return
        }

        if case .tab(let shift) = key, case .typing(var typing) = state.mode,
           currentCore(typing) != nil {
            snap(&typing)
            cycleForm(&typing, direction: shift ? -1 : 1, state, zoom)
            state.mode = .typing(typing)
            return
        }

        if let order = bondSymbol(key) {
            if case .naming = state.mode { return }
            if case .typing(var typing) = state.mode {
                if !currentText(typing).isEmpty, currentCore(typing) != nil { return }
                snap(&typing)
                typing.segments.append(TypingSegment(order: order, from: growFrom(typing)))
                typing.cur = nil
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

    static func navDirection(for key: EditorKey) -> EditorGeometry.NavDirection? {
        switch key {
        case .arrowRight: return .right
        case .arrowDown: return .down
        case .arrowLeft: return .left
        case .arrowUp: return .up
        default: return nil
        }
    }

    /// A bare arrow from the document caret. Every bonded neighbor gets an
    /// arrow; a leftover arrow may reach an unbonded atom in its cone.
    static func moveCaret(_ caret: AtomID, _ key: EditorKey, _ state: inout EditorState) {
        guard let origin = EditorDocument.worldPosition(state.document, caret),
              let direction = navDirection(for: key) else { return }
        let linked = EditorDocument.neighbors(state.document, caret).compactMap { id -> (id: AtomID, point: Point2D)? in
            EditorDocument.worldPosition(state.document, id).map { (id, $0) }
        }
        let bonded = Set(linked.map(\.id))
        let others = EditorDocument.allAtoms(state.document)
            .filter { $0.atom.id != caret && !bonded.contains($0.atom.id) }
            .map { (id: $0.atom.id, point: $0.point) }
        let targets = EditorGeometry.navAssign(origin: origin, linked: linked, others: others)
        if let target = targets[direction] {
            state.caret = target
        }
    }

    // MARK: - Typed-run helpers

    static func parent(of index: Int, in typing: TypingState) -> Int {
        typing.segments[index].from
    }

    static func currentText(_ typing: TypingState) -> String {
        let index = typing.caretIndex
        return index >= 0 ? typing.segments[index].text : typing.text
    }

    /// The skeleton named at the run caret, only while the caret is on the
    /// newest atom of the run. Elsewhere a skeleton name is plain text.
    static func currentCore(_ typing: TypingState) -> CoreSkeleton? {
        typing.caretIndex == typing.segments.count - 1 ? EditorSkeletons.runCore(for: currentText(typing)) : nil
    }

    static func tipText(_ typing: TypingState) -> String {
        typing.segments.last?.text ?? typing.text
    }

    static func setCurrentText(_ text: String, _ typing: inout TypingState) {
        let index = typing.caretIndex
        if index >= 0 {
            typing.segments[index].text = text
        } else {
            typing.text = text
        }
        typing.form = nil
        typing.attachment = 0
    }

    static func freeValence(_ index: Int, in typing: TypingState) -> Int {
        let parsed = Chemistry.parseTyped(typing.segments[index].text)
        let free = parsed?.freeValence ?? 4
        let children = typing.segments.indices.reduce(0) { total, child in
            parent(of: child, in: typing) == index ? total + typing.segments[child].order.rawValue : total
        }
        return free - typing.segments[index].order.rawValue - children
    }

    /// The next bond grows from the run's caret, or the nearest atom before it
    /// that still has a free valence. -1 means the start atom.
    static func growFrom(_ typing: TypingState) -> Int {
        var index = typing.caretIndex
        while index >= 0, freeValence(index, in: typing) <= 0 {
            index = parent(of: index, in: typing)
        }
        return index
    }

    static func snap(_ typing: inout TypingState) {
        typing.history.append(TypingSnapshot(
            text: typing.text,
            segments: typing.segments,
            cur: typing.cur,
            form: typing.form,
            attachment: typing.attachment
        ))
    }

    static func stepBack(_ state: inout EditorState) {
        guard case .typing(var typing) = state.mode else { return }
        if let snapshot = typing.history.popLast() {
            typing.text = snapshot.text
            typing.segments = snapshot.segments
            typing.cur = snapshot.cur
            typing.form = snapshot.form
            typing.attachment = snapshot.attachment
            state.mode = typing.text.isEmpty && typing.segments.isEmpty ? .idle : .typing(typing)
        } else {
            state.mode = .idle
        }
    }

    /// The run caret's targets: its parent and children, with the other run
    /// atoms reachable when no bonded one lies on an arrow's side.
    static func growTargets(
        _ typing: TypingState,
        _ state: EditorState,
        _ zoom: Double
    ) -> [EditorGeometry.NavDirection: Int] {
        guard !typing.segments.isEmpty,
              let preview = typedPreview(state, zoom),
              case .sprout(let atom, let points, _, _, _, _, _) = preview else {
            return [:]
        }
        let current = typing.caretIndex
        guard let originPoint = current < 0
            ? EditorDocument.worldPosition(state.document, atom)
            : points.indices.contains(current) ? points[current].point : nil else {
            return [:]
        }
        func node(_ index: Int) -> Point2D? {
            index < 0 ? EditorDocument.worldPosition(state.document, atom) : points.indices.contains(index) ? points[index].point : nil
        }
        let ids = [-1] + Array(points.indices)
        var linked: [(id: Int, point: Point2D)] = []
        var others: [(id: Int, point: Point2D)] = []
        for index in ids where index != current {
            guard let point = node(index) else { continue }
            let isLinked = (index >= 0 && points[index].parent == current)
                || (current >= 0 && points.indices.contains(current) && points[current].parent == index)
            if isLinked {
                linked.append((index, point))
            } else {
                others.append((index, point))
            }
        }
        return EditorGeometry.navAssign(origin: originPoint, linked: linked, others: others)
    }

    static func eraseKey(_ state: inout EditorState, _ zoom: Double) {
        if case .typing(var typing) = state.mode {
            let index = typing.caretIndex
            let text = currentText(typing)
            let leaf = index >= 0 && !typing.segments.indices.contains { parent(of: $0, in: typing) == index }
            if !text.isEmpty {
                snap(&typing)
                setCurrentText(String(text.dropLast()), &typing)
            } else if leaf {
                snap(&typing)
                let parentIndex = parent(of: index, in: typing)
                for segmentIndex in typing.segments.indices {
                    typing.segments[segmentIndex].from = parent(of: segmentIndex, in: typing)
                }
                typing.segments.remove(at: index)
                for segmentIndex in typing.segments.indices where typing.segments[segmentIndex].from > index {
                    typing.segments[segmentIndex].from -= 1
                }
                typing.cur = parentIndex
            }
            state.mode = typing.text.isEmpty && typing.segments.isEmpty ? .idle : .typing(typing)
            return
        }
        if case .naming(var naming) = state.mode {
            if !naming.text.isEmpty { naming.text.removeLast() }
            state.mode = naming.text.isEmpty ? .idle : .naming(naming)
            return
        }
        // A drag shows a preview. Delete cancels it and never erases its start.
        if case .pen = state.mode {
            cancelPen(&state, zoom)
            return
        }

        if case .bond(let bond) = state.hover {
            erase(&state, zoom) { EditorDocument.deleteBond($0, bond) }
        } else if let caret = state.caret, EditorDocument.atom(state.document, caret) != nil {
            erase(&state, zoom) { EditorDocument.deleteAtom($0, caret) }
        } else if case .atom(let atom) = state.hover {
            erase(&state, zoom) { EditorDocument.deleteAtom($0, atom) }
        }
    }

    static func digitKey(_ digit: Int, _ state: inout EditorState, _ zoom: Double) {
        if case .naming = state.mode { state.mode = .idle }
        if case .typing(var typing) = state.mode {
            let text = currentText(typing)
            guard !text.isEmpty else { return }
            snap(&typing)
            setCurrentText(text + String(digit), &typing)
            state.mode = .typing(typing)
            return
        }
        switch digit {
        case 1:
            state.placement = .bond(.single)
        case 2:
            state.placement = .bond(.double)
        case 3...8:
            if digit == 6 {
                if case .ring(size: 6, aromatic: false) = state.placement {
                    state.placement = .ring(size: 6, aromatic: true)
                } else {
                    state.placement = .ring(size: 6, aromatic: false)
                }
            } else {
                state.placement = .ring(size: digit, aromatic: false)
            }
        default:
            return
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
            snap(&typing)
            setCurrentText(currentText(typing) + String(character), &typing)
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
            snap(&typing)
            setCurrentText(currentText(typing) + String(character), &typing)
            state.mode = .typing(typing)
        }
    }

    /// Typed input goes to the document caret first, then the hovered atom.
    static func startTyping(_ order: BondOrder?, _ state: inout EditorState, _ zoom: Double) -> Bool {
        var target: AtomID?
        if let caret = state.caret, EditorDocument.atom(state.document, caret) != nil {
            target = caret
        } else if case .atom(let atom) = state.hover {
            target = atom
        }

        if case .pen(let pen) = state.mode {
            let made = pen.newBondCount > 0
            if made {
                target = pen.nodes.last
                commitPen(&state, zoom)
            } else {
                target = pen.created.isEmpty ? pen.nodes.first : nil
                cancelPen(&state, zoom)
            }
        }

        guard let target, EditorDocument.atom(state.document, target) != nil else { return false }
        state.mode = .typing(TypingState(
            atom: target,
            segments: order.map { [TypingSegment(order: $0, from: -1)] } ?? []
        ))
        return true
    }
}
