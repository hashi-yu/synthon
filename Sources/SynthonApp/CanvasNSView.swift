import AppKit
import SynthonCore
import UniformTypeIdentifiers

final class CanvasNSView: NSView {
    var editor = EditorState()
    private(set) var schemeLayout = SchemeLayout()
    private(set) var preview = EditorPreview()
    var zoom: CGFloat = 1
    var pan = CGPoint.zero

    private var spaceHeld = false
    private var spaceDown = false
    private var spacePanned = false
    var showDiff = false
    private var panning = false
    private var lastPanPoint = CGPoint.zero
    var reactionDrag: ReactionDrag?
    private var reagentPopover: NSPopover?
    private var reagentEditBase: Document?

    private let hud = NSVisualEffectView()
    private let hudStack = NSStackView()
    private let feedbackLabel = NSTextField(labelWithString: "")
    private let cheatView = NSVisualEffectView()
    private let cheatLabel = NSTextField(wrappingLabelWithString: "")
    private var diffButton: NSButton!

    struct ReactionDrag {
        var molecule: MoleculeID
        var start: Point2D
        var current: Point2D
    }

    var currentDocument: Document { editor.document }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        setupHUD()
        refresh()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        super.updateTrackingAreas()
    }

    override func layout() {
        super.layout()
        hudStack.layoutSubtreeIfNeeded()
        let fitting = hudStack.fittingSize
        let width = min(bounds.width - 32, max(600, fitting.width + 8))
        hud.frame = NSRect(x: (bounds.width - width) / 2, y: 14, width: width, height: 42)
        hudStack.frame = NSRect(x: 4, y: 4, width: width - 8, height: 34)
        let cheatWidth = min(820, bounds.width - 32)
        cheatView.frame = NSRect(
            x: (bounds.width - cheatWidth) / 2,
            y: bounds.height - 122,
            width: cheatWidth,
            height: 98
        )
        cheatLabel.frame = cheatView.bounds.insetBy(dx: 14, dy: 12)
    }

    // MARK: - HUD

    private func setupHUD() {
        hud.material = .hudWindow
        hud.blendingMode = .withinWindow
        hud.state = .active
        hud.wantsLayer = true
        hud.layer?.cornerRadius = 12
        hud.layer?.masksToBounds = true
        addSubview(hud)

        hudStack.orientation = .horizontal
        hudStack.alignment = .centerY
        hudStack.spacing = 6
        hudStack.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        hud.addSubview(hudStack)

        let brand = NSTextField(labelWithString: "◆ Synthon")
        brand.font = Theme.boldFont(size: 13)
        brand.textColor = Theme.cobalt
        brand.setContentHuggingPriority(.required, for: .horizontal)
        hudStack.addArrangedSubview(brand)

        hudStack.addArrangedSubview(makeHUDButton("Undo", action: #selector(undo(_:))))
        hudStack.addArrangedSubview(makeHUDButton("Redo", action: #selector(redo(_:))))
        diffButton = makeHUDButton("Diff", action: #selector(toggleDiff(_:)))
        hudStack.addArrangedSubview(diffButton)
        hudStack.addArrangedSubview(makeHUDButton("Demo", action: #selector(loadDemo(_:))))
        hudStack.addArrangedSubview(makeHUDButton("Export", action: #selector(exportSVG(_:))))
        hudStack.addArrangedSubview(makeHUDButton("Clear", action: #selector(clearDocument(_:))))
        hudStack.addArrangedSubview(makeHUDButton("?", action: #selector(toggleCheatSheet(_:))))

        feedbackLabel.font = Theme.font(size: 11)
        feedbackLabel.textColor = Theme.slate
        feedbackLabel.lineBreakMode = .byTruncatingTail
        feedbackLabel.alignment = .right
        feedbackLabel.widthAnchor.constraint(equalToConstant: 250).isActive = true
        feedbackLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hudStack.addArrangedSubview(feedbackLabel)

        cheatView.material = .hudWindow
        cheatView.blendingMode = .withinWindow
        cheatView.state = .active
        cheatView.wantsLayer = true
        cheatView.layer?.cornerRadius = 12
        cheatView.layer?.masksToBounds = true
        cheatView.isHidden = true
        addSubview(cheatView)

        cheatLabel.stringValue = """
        Click canvas: place ring   ·   Drag: zigzag chain   ·   Type a name: skeleton
        Atom: letters replace, Space/=/ # grows, ← → turn, ↑ ↓ stereo, Delete erases
        Bond click: cycle order   ·   Inside ring: aromatize   ·   Skeleton on atom: Tab changes the attach point
        ⌥drag: duplicate molecule   ·   ⌘drag: move molecule   ·   Space-drag or middle-drag: pan
        ⌘Z / ⇧⌘Z undo / redo   ·   Esc cancels   ·   Return commits typed input
        """
        cheatLabel.font = Theme.font(size: 11.5)
        cheatLabel.textColor = Theme.ink
        cheatLabel.maximumNumberOfLines = 5
        cheatView.addSubview(cheatLabel)
    }

    private func makeHUDButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.focusRingType = .none
        button.attributedTitle = hudTitle(title, color: Theme.ink)
        return button
    }

    private func hudTitle(_ title: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: title,
            attributes: [.font: Theme.font(size: 12, weight: .medium), .foregroundColor: color]
        )
    }

    private func updateDiffButton() {
        diffButton.attributedTitle = hudTitle(showDiff ? "Diff ●" : "Diff", color: showDiff ? Theme.cobalt : Theme.ink)
    }

    // MARK: - State

    func refresh() {
        preview = Editor.preview(editor, zoom: Double(zoom))
        schemeLayout = SchemeAutoLayout.layout(editor.document).layout
        feedbackLabel.stringValue = preview.hint
        needsDisplay = true
    }

    func loadDocument(_ document: Document) {
        editor = EditorState(document: SchemeAutoLayout.layout(document).document)
        refresh()
        fitToContent()
    }

    @objc func undo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        send(.undo)
    }

    @objc func redo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        send(.redo)
    }

    @objc func toggleDiff(_ sender: Any?) {
        window?.makeFirstResponder(self)
        showDiff.toggle()
        updateDiffButton()
        needsDisplay = true
    }

    @objc func loadDemo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        Editor.replaceDocument(DemoScheme.makeSuzukiDemo(), state: &editor, zoom: Double(zoom))
        refresh()
        fitToContent()
    }

    @objc func clearDocument(_ sender: Any?) {
        window?.makeFirstResponder(self)
        send(.clear)
    }

    @objc func toggleCheatSheet(_ sender: Any?) {
        window?.makeFirstResponder(self)
        cheatView.isHidden.toggle()
        needsDisplay = true
    }

    @objc func copy(_ sender: Any?) {
        window?.makeFirstResponder(self)
        PasteboardExporter.copy(document: editor.document, layout: schemeLayout)
    }

    @objc func exportSVG(_ sender: Any?) {
        window?.makeFirstResponder(self)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = "Synthon.svg"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SVGExporter.svg(for: editor.document, layout: schemeLayout)
                .write(to: url, atomically: true, encoding: .utf8)
            feedbackLabel.stringValue = "Saved \(url.lastPathComponent)"
        } catch {
            feedbackLabel.stringValue = "Export failed"
            NSApp.presentError(error)
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        drawCanvas(dirtyRect)
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let world = worldPoint(event)
        if spaceHeld {
            spacePanned = true
            beginPan(event)
            return
        }
        let hit = Editor.hit(editor, at: world, zoom: Double(zoom))
        switch hit {
        case .reactionHandle(let molecule):
            reactionDrag = ReactionDrag(molecule: molecule, start: world, current: world)
            feedbackLabel.stringValue = "Drag right to create the reaction"
            needsDisplay = true
            return
        case .reactionArrow(let arrow):
            showReagentEditor(arrow)
            return
        default:
            break
        }
        send(.pointerDown(point: world, button: .left, modifiers: modifiers(event)))
    }

    override func mouseDragged(with event: NSEvent) {
        if panning {
            panBy(event)
            return
        }
        let world = worldPoint(event)
        if reactionDrag != nil {
            reactionDrag?.current = world
            feedbackLabel.stringValue = "Release to create the reaction"
            needsDisplay = true
            return
        }
        send(.pointerMove(point: world, modifiers: modifiers(event)))
    }

    override func mouseUp(with event: NSEvent) {
        let world = worldPoint(event)
        if panning {
            panning = false
            return
        }
        if let drag = reactionDrag {
            reactionDrag = nil
            guard world.x - drag.start.x >= 24 / Double(zoom) else {
                refresh()
                return
            }
            let created = DocumentEngine.createReactionStep(editor.document, from: drag.molecule)
            if created.document != editor.document {
                Editor.replaceDocument(created.document, state: &editor, zoom: Double(zoom))
            }
            refresh()
            return
        }
        send(.pointerUp(point: world, button: .left, modifiers: modifiers(event)))
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        send(.pointerDown(point: worldPoint(event), button: .right, modifiers: modifiers(event)))
    }

    override func rightMouseDragged(with event: NSEvent) {
        send(.pointerMove(point: worldPoint(event), modifiers: modifiers(event)))
    }

    override func rightMouseUp(with event: NSEvent) {
        send(.pointerUp(point: worldPoint(event), button: .right, modifiers: modifiers(event)))
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            beginPan(event)
        } else {
            super.otherMouseDown(with: event)
        }
    }

    override func otherMouseDragged(with event: NSEvent) {
        if panning { panBy(event) } else { super.otherMouseDragged(with: event) }
    }

    override func otherMouseUp(with event: NSEvent) {
        panning = false
        super.otherMouseUp(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        send(.pointerMove(point: worldPoint(event), modifiers: modifiers(event)))
        NSCursor.crosshair.set()
    }

    override func mouseExited(with event: NSEvent) {
        editor.pointer = Point2D(x: -999, y: -999)
        editor.hover = .none
        refresh()
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        let local = convert(event.locationInWindow, from: nil)
        let world = Point2D(
            x: Double((local.x - pan.x) / zoom),
            y: Double((local.y - pan.y) / zoom)
        )
        let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.08 : 0.92
        let nextZoom = min(4, max(0.3, zoom * factor))
        pan = CGPoint(x: local.x - CGFloat(world.x) * nextZoom, y: local.y - CGFloat(world.y) * nextZoom)
        zoom = nextZoom
        editor.hover = Editor.hit(editor, at: editor.pointer, zoom: Double(zoom))
        refresh()
    }

    private func beginPan(_ event: NSEvent) {
        panning = true
        lastPanPoint = convert(event.locationInWindow, from: nil)
    }

    private func panBy(_ event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        pan.x += local.x - lastPanPoint.x
        pan.y += local.y - lastPanPoint.y
        lastPanPoint = local
        needsDisplay = true
    }

    // MARK: - Keyboard

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            if event.keyCode == 6 {
                if event.modifierFlags.contains(.shift) { redo(nil) } else { undo(nil) }
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
        if event.keyCode == 48 {
            handleKey(event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 49 {
            if event.isARepeat { return }
            spaceHeld = true
            spaceDown = true
            spacePanned = false
            return
        }
        handleKey(event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            spaceHeld = false
            if spaceDown && !spacePanned {
                handleKey(event)
            }
            spaceDown = false
        } else {
            super.keyUp(with: event)
        }
    }

    private func handleKey(_ event: NSEvent) {
        guard let key = editorKey(event) else { return }
        send(.key(key, modifiers: modifiers(event)))
    }

    private func editorKey(_ event: NSEvent) -> EditorKey? {
        let shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 36, 76: return .returnKey
        case 53: return .escape
        case 48: return .tab(shift: shift)
        case 51: return .backspace
        case 117: return .forwardDelete
        case 123: return .arrowLeft
        case 124: return .arrowRight
        case 125: return .arrowDown
        case 126: return .arrowUp
        case 49: return .space
        case 24: return .equals
        case 20: return shift ? .hash : .digit(3)
        case 27: return nil
        case 18: return .digit(1)
        case 19: return .digit(2)
        case 21: return .digit(4)
        case 22: return .digit(6)
        case 23: return .digit(5)
        case 25: return .digit(9)
        case 26: return .digit(7)
        case 28: return .digit(8)
        case 29: return .digit(0)
        case 82: return .digit(0)
        case 83: return .digit(1)
        case 84: return .digit(2)
        case 85: return .digit(3)
        case 86: return .digit(4)
        case 87: return .digit(5)
        case 88: return .digit(6)
        case 89: return .digit(7)
        case 91: return .digit(8)
        case 92: return .digit(9)
        default:
            guard let character = letter(for: event.keyCode) else { return nil }
            return .letter(character)
        }
    }

    /// ANSI letter key codes, so a Japanese input source does not change them.
    private func letter(for keyCode: UInt16) -> Character? {
        let map: [UInt16: Character] = [
            0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h",
            34: "i", 38: "j", 40: "k", 37: "l", 46: "m", 45: "n", 31: "o",
            35: "p", 12: "q", 15: "r", 1: "s", 17: "t", 32: "u", 9: "v",
            13: "w", 7: "x", 16: "y", 6: "z"
        ]
        return map[keyCode]
    }

    private func modifiers(_ event: NSEvent) -> EditorModifiers {
        var result: EditorModifiers = []
        if event.modifierFlags.contains(.option) { result.insert(.option) }
        if event.modifierFlags.contains(.command) { result.insert(.command) }
        if event.modifierFlags.contains(.control) { result.insert(.control) }
        if event.modifierFlags.contains(.shift) { result.insert(.shift) }
        return result
    }

    private func send(_ event: EditorEvent) {
        Editor.handle(event, state: &editor, zoom: Double(zoom))
        refresh()
    }

    // MARK: - Coordinates

    func worldPoint(_ event: NSEvent) -> Point2D {
        let local = convert(event.locationInWindow, from: nil)
        return Point2D(
            x: Double((local.x - pan.x) / zoom),
            y: Double((local.y - pan.y) / zoom)
        )
    }

    func viewPoint(_ point: Point2D) -> NSPoint {
        NSPoint(x: point.x * zoom + pan.x, y: point.y * zoom + pan.y)
    }

    func fitToContent() {
        let box = schemeLayout.totalBounds.expanded(by: 60)
        guard box.width > 1, box.height > 1 else {
            zoom = 1
            pan = .zero
            return
        }
        let availableWidth = bounds.width - 80
        let availableHeight = bounds.height - 180
        let boxWidth = CGFloat(box.width)
        let boxHeight = CGFloat(box.height)
        let boxMinX = CGFloat(box.minX)
        let boxMinY = CGFloat(box.minY)
        zoom = min(1.2, max(0.3, min(availableWidth / boxWidth, availableHeight / boxHeight)))
        pan = CGPoint(
            x: (bounds.width - boxWidth * zoom) / 2 - boxMinX * zoom,
            y: (bounds.height - boxHeight * zoom) / 2 + 30 - boxMinY * zoom
        )
        needsDisplay = true
    }

    // MARK: - Reactions

    private func showReagentEditor(_ arrowID: ReactionID) {
        guard let arrow = editor.document.arrows.first(where: { $0.id == arrowID }),
              let geometry = schemeLayout.arrows[arrowID] else { return }
        reagentPopover?.close()
        reagentEditBase = editor.document
        let controller = ReagentEditorController(top: arrow.reagentTop, bottom: arrow.reagentBottom)
        controller.onChange = { [weak self] top, bottom in
            guard let self else { return }
            let updated = DocumentEngine.updateReagents(
                self.editor.document,
                arrow: arrowID,
                top: top,
                bottom: bottom
            )
            self.editor.document = updated
            self.refresh()
        }
        let popover = NSPopover()
        popover.contentSize = NSSize(width: 280, height: 118)
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
        let midpoint = viewPoint(geometry.midpoint)
        popover.show(
            relativeTo: NSRect(x: midpoint.x - 8, y: midpoint.y - 4, width: 16, height: 8),
            of: self,
            preferredEdge: .maxY
        )
        reagentPopover = popover
    }
}

extension CanvasNSView: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        guard let base = reagentEditBase else { return }
        reagentEditBase = nil
        guard editor.document != base else { return }
        editor.undoStack.append(base)
        editor.redoStack.removeAll()
        refresh()
    }
}
