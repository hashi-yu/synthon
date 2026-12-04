import Foundation

/// The single pure entry point for point-and-type drawing. No AppKit types.
public enum Editor {
    public static func hit(_ state: EditorState, at point: Point2D, zoom: Double) -> EditorHit {
        EditorGeometry.hit(
            state.document,
            at: point,
            zoom: max(zoom, 0.01),
            placement: state.placement
        )
    }

    public static func handle(_ event: EditorEvent, state: inout EditorState, zoom: Double) {
        let scale = max(zoom, 0.01)
        switch event {
        case .pointerDown(let point, let button, let modifiers):
            pointerDown(point, button, modifiers, &state, scale)
        case .pointerMove(let point, let modifiers):
            pointerMove(point, modifiers, &state, scale)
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

    /// Replaces the document from outside the editor (demo load, reaction step,
    /// reagent edit) and records one undo step.
    public static func replaceDocument(_ document: Document, state: inout EditorState, zoom: Double) {
        pushUndo(&state)
        state.document = document
        state.mode = .idle
        state.hotAtom = nil
        state.hover = hit(state, at: state.pointer, zoom: max(zoom, 0.01))
    }

    static func undo(_ state: inout EditorState, _ zoom: Double) {
        state.nudge = nil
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
        state.nudge = nil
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
        state.nudge = nil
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
            if case .pen = state.mode {
                state.hover = .none
            } else {
                state.hover = hit(state, at: point, zoom: zoom)
            }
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

    static func pointerMove(
        _ point: Point2D,
        _ modifiers: EditorModifiers,
        _ state: inout EditorState,
        _ zoom: Double
    ) {
        state.pointer = point
        switch state.mode {
        case .grabbing:
            grabMove(point, &state, zoom)
        case .tuning(var tune):
            tuneDrag(&tune, to: point, keep: modifiers.contains(.shift), &state)
            state.mode = .tuning(tune)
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
                        state.mode = .tuning(tune)
                    } else {
                        state.note = "A ring bond cannot be adjusted"
                    }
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
            state.note = ""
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
        if case .tuning(let tune) = state.mode {
            if tune.moved { pushSnapshot(&state, tune.snapshot) }
            state.mode = .idle
            state.hover = hit(state, at: point, zoom: zoom)
            return
        }
        guard button == .left else { return }

        switch state.mode {
        case .pen(let pen):
            guard pen.phase == .drag else { return }
            if pen.moved < 4 / zoom && pen.steps.isEmpty && pen.created.isEmpty {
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
        if key == .arrowLeft || key == .arrowRight,
           !modifiers.contains(.command), !modifiers.contains(.control) {
            let typingActive: Bool
            if case .typing = state.mode { typingActive = true } else { typingActive = false }
            let penActive: Bool
            if case .pen = state.mode { penActive = true } else { penActive = false }
            let namingActive: Bool
            if case .naming = state.mode { namingActive = true } else { namingActive = false }
            if !typingActive, !penActive, !namingActive {
                let sign = key == .arrowRight ? 1.0 : -1.0
                let shifted = modifiers.contains(.shift)
                if tuneKey(
                    angleDelta: shifted ? 0 : sign * EditorGeometry.radians(1),
                    lengthDelta: shifted ? sign * tuneScale : 0,
                    keep: modifiers.contains(.option),
                    &state,
                    zoom
                ) {
                    return
                }
            }
        }

        // Every other combination does nothing, as in the prototype.
        if modifiers.contains(.option) || modifiers.contains(.command) || modifiers.contains(.control) {
            return
        }

        if key == .escape {
            if case .pen = state.mode { cancelPen(&state) }
            if case .grabbing(let grab) = state.mode {
                state.document = grab.snapshot
            }
            if case .tuning(let tune) = state.mode {
                state.document = tune.snapshot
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

        guard let target, EditorDocument.atom(state.document, target) != nil else { return false }
        state.mode = .typing(TypingState(
            atom: target,
            segments: order.map { [TypingSegment(order: $0)] } ?? []
        ))
        return true
    }
}
