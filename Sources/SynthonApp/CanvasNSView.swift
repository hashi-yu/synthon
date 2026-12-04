import AppKit
import SynthonCore
import UniformTypeIdentifiers

final class CanvasNSView: NSView {
    private var history = History(Document())
    private var document = Document()
    private var schemeLayout = SchemeLayout()
    private var interaction: InteractionState = .idle
    private var zoom: CGFloat = 1
    private var pan = CGPoint.zero
    private var spaceHeld = false
    private var showDiff = false
    private var hovered: HitTarget = .empty
    private var hoveredMolecule: MoleculeID?
    private var selectedMolecule: MoleculeID?
    private var selectedAtom: AtomID?
    private var activeClassification: StrokeClassification = .none
    private var dragBase: Document?
    private var dragStartWorld = Point2D.zero
    private var lastWorld = Point2D.zero
    private var lastPanPoint = CGPoint.zero
    private var reagentPopover: NSPopover?
    private var reagentEditBase: Document?

    private let hud = NSVisualEffectView()
    private let hudStack = NSStackView()
    private let feedbackLabel = NSTextField(labelWithString: "Drag to draw")
    private let cheatView = NSVisualEffectView()
    private let cheatLabel = NSTextField(wrappingLabelWithString: "")
    private var diffButton: NSButton!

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
        setFeedback("Drag to draw · close a loop for rings")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach { removeTrackingArea($0) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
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
        feedbackLabel.widthAnchor.constraint(equalToConstant: 168).isActive = true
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
        Click bond: cycle order   ·   Click atom: sprout 120° bond   ·   Click canvas: 30° bond
        Drag: one bond / 120° zig-zag chain / close a loop for the ring selector
        Scribble inside a ring: aromatize   ·   Slash a bond: cut   ·   Trace a bond: cycle order
        Right-drag: radial flick menu   ·   Wheel: zoom / ring size   ·   Space-drag or middle-drag: pan
        Cmd-drag: move molecule (or atom)   ·   Hover + c o n s f l b p a 5 6 1 2 3 w d Delete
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
            attributes: [
                .font: Theme.font(size: 12, weight: .medium),
                .foregroundColor: color
            ]
        )
    }

    private func setFeedback(_ text: String) {
        feedbackLabel.stringValue = text
    }

    private func updateDiffButton() {
        diffButton.attributedTitle = hudTitle(showDiff ? "Diff ●" : "Diff", color: showDiff ? Theme.cobalt : Theme.ink)
    }

    @objc func undo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        guard history.undo() else {
            setFeedback("Nothing to undo")
            return
        }
        document = history.current
        refreshLayout()
        selectedMolecule = nil
        needsDisplay = true
        setFeedback("Undo")
    }

    @objc func redo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        guard history.redo() else {
            setFeedback("Nothing to redo")
            return
        }
        document = history.current
        refreshLayout()
        selectedMolecule = nil
        needsDisplay = true
        setFeedback("Redo")
    }

    @objc func toggleDiff(_ sender: Any?) {
        window?.makeFirstResponder(self)
        showDiff.toggle()
        updateDiffButton()
        needsDisplay = true
        setFeedback(showDiff ? "Reaction diff on" : "Reaction diff off")
    }

    @objc func loadDemo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        commit(DemoScheme.makeSuzukiDemo(), feedback: "Loaded Suzuki demo")
        fitToContent()
    }

    @objc func clearDocument(_ sender: Any?) {
        window?.makeFirstResponder(self)
        commit(Document(), feedback: "Cleared")
        selectedMolecule = nil
    }

    @objc func toggleCheatSheet(_ sender: Any?) {
        window?.makeFirstResponder(self)
        cheatView.isHidden.toggle()
        setFeedback(cheatView.isHidden ? "Cheat sheet hidden" : "Cheat sheet shown")
    }

    @objc func copy(_ sender: Any?) {
        window?.makeFirstResponder(self)
        PasteboardExporter.copy(document: document, layout: schemeLayout)
        setFeedback("Copied PDF · SVG · PNG")
    }

    @objc func exportSVG(_ sender: Any?) {
        window?.makeFirstResponder(self)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = "Synthon.svg"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SVGExporter.svg(for: document, layout: schemeLayout)
                .write(to: url, atomically: true, encoding: .utf8)
            setFeedback("Saved \(url.lastPathComponent)")
        } catch {
            setFeedback("Export failed")
            NSApp.presentError(error)
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        Theme.paper.setFill()
        dirtyRect.fill()
        drawDotGrid()

        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        context.cgContext.translateBy(x: pan.x, y: pan.y)
        context.cgContext.scaleBy(x: zoom, y: zoom)

        SchemeRenderer.draw(
            document: document,
            layout: schemeLayout,
            options: RenderOptions(
                showDiff: showDiff,
                hovered: hovered,
                hoveredMolecule: hoveredMolecule,
                showHandles: true,
                labelBackground: Theme.paper
            )
        )
        drawSelectionOutline()
        drawReactionDrag()
        drawHoverSprout()
        drawStroke()
        drawRadial()

        context.restoreGraphicsState()
        drawEmptyHint()
    }

    private func drawDotGrid() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let spacing = max(12, 24 * zoom)
        let radius: CGFloat = zoom > 0.7 ? 0.9 : 0.6
        var x = pan.x.truncatingRemainder(dividingBy: spacing)
        if x < 0 { x += spacing }
        var y = pan.y.truncatingRemainder(dividingBy: spacing)
        if y < 0 { y += spacing }
        context.setFillColor(Theme.grid.cgColor)
        while x < bounds.width {
            var cursorY = y
            while cursorY < bounds.height {
                context.fillEllipse(in: CGRect(x: x - radius, y: cursorY - radius, width: radius * 2, height: radius * 2))
                cursorY += spacing
            }
            x += spacing
        }
    }

    private func drawEmptyHint() {
        guard document.molecules.isEmpty, case .idle = interaction else { return }
        let title = NSAttributedString(
            string: "Draw a molecule",
            attributes: [
                .font: Theme.boldFont(size: 20),
                .foregroundColor: Theme.ink.withAlphaComponent(0.5)
            ]
        )
        let subtitle = NSAttributedString(
            string: "Drag to draw · close a loop to pick a ring · right-drag for the radial menu",
            attributes: [
                .font: Theme.font(size: 12),
                .foregroundColor: Theme.slate.withAlphaComponent(0.8)
            ]
        )
        let titleSize = title.size()
        let subtitleSize = subtitle.size()
        title.draw(at: NSPoint(
            x: bounds.midX - titleSize.width / 2,
            y: bounds.midY - titleSize.height
        ))
        subtitle.draw(at: NSPoint(
            x: bounds.midX - subtitleSize.width / 2,
            y: bounds.midY + 6
        ))
    }

    private func drawSelectionOutline() {
        guard let selectedMolecule,
              let molecule = document.molecule(selectedMolecule),
              !molecule.atoms.isEmpty else { return }
        let box = molecule.boundingBox.expanded(by: 12)
        let path = NSBezierPath(roundedRect: NSRect(
            x: box.minX,
            y: box.minY,
            width: box.width,
            height: box.height
        ), xRadius: 8, yRadius: 8)
        path.lineWidth = 1
        path.setLineDash([4, 4], count: 2, phase: 0)
        Theme.cobalt.withAlphaComponent(0.45).setStroke()
        path.stroke()
    }

    private func drawReactionDrag() {
        guard case .draggingReactionHandle(let moleculeID) = interaction,
              let molecule = document.molecule(moleculeID) else { return }
        let box = molecule.boundingBox
        let start = Point2D(x: box.maxX + 6, y: box.midY)
        let end = lastWorld
        let direction = (end - start).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: start.x, y: start.y))
        path.line(to: NSPoint(x: end.x, y: end.y))
        path.lineWidth = 2 / zoom
        path.setLineDash([5 / zoom, 4 / zoom], count: 2, phase: 0)
        Theme.cobalt.setStroke()
        path.stroke()

        let head = NSBezierPath()
        head.move(to: NSPoint(x: end.x, y: end.y))
        head.line(to: NSPoint(x: end.x - direction.x * 11 + normal.x * 5, y: end.y - direction.y * 11 + normal.y * 5))
        head.line(to: NSPoint(x: end.x - direction.x * 11 - normal.x * 5, y: end.y - direction.y * 11 - normal.y * 5))
        head.close()
        Theme.cobalt.setFill()
        head.fill()
    }

    private func drawHoverSprout() {
        guard case .idle = interaction,
              case .atom(let atomID) = hovered,
              let molecule = document.molecule(containing: atomID),
              let start = molecule.worldPosition(of: atomID),
              let direction = DocumentEngine.idealSproutDirection(for: atomID, in: document) else {
            return
        }
        let end = start + direction * DocumentEngine.bondLength
        let path = NSBezierPath()
        path.move(to: NSPoint(x: start.x, y: start.y))
        path.line(to: NSPoint(x: end.x, y: end.y))
        path.lineWidth = 1.5 / zoom
        path.lineCapStyle = .round
        path.setLineDash([4 / zoom, 4 / zoom], count: 2, phase: 0)
        Theme.cobalt.withAlphaComponent(0.35).setStroke()
        path.stroke()

        let dot = NSBezierPath(ovalIn: NSRect(
            x: end.x - 2.6 / zoom,
            y: end.y - 2.6 / zoom,
            width: 5.2 / zoom,
            height: 5.2 / zoom
        ))
        Theme.cobalt.withAlphaComponent(0.45).setFill()
        dot.fill()
    }

    private func drawStroke() {
        guard case .drawingStroke(let session) = interaction,
              session.points.count > 1 else { return }
        let strokePoints = session.points
        let path = NSBezierPath()
        path.move(to: NSPoint(x: strokePoints[0].x, y: strokePoints[0].y))
        for point in strokePoints.dropFirst() {
            path.line(to: NSPoint(x: point.x, y: point.y))
        }
        path.lineWidth = 2.2 / zoom
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        switch activeClassification {
        case .cut(let bondIDs):
            Theme.crimson.setStroke()
            path.stroke()
            for bondID in bondIDs {
                guard let molecule = document.molecule(containing: bondID),
                      let bond = molecule.bond(bondID),
                      let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                let midpoint = Point2D.midpoint(a, b)
                let direction = (b - a).normalized()
                let normal = Point2D(x: -direction.y, y: direction.x)
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: midpoint.x + normal.x * 12, y: midpoint.y + normal.y * 12))
                slash.line(to: NSPoint(x: midpoint.x - normal.x * 12, y: midpoint.y - normal.y * 12))
                slash.lineWidth = 2.4 / zoom
                Theme.crimson.setStroke()
                slash.stroke()
            }
        case .trace(let bondID):
            Theme.cobalt.setStroke()
            path.stroke()
            if let molecule = document.molecule(containing: bondID),
               let bond = molecule.bond(bondID),
               let a = molecule.worldPosition(of: bond.a),
               let b = molecule.worldPosition(of: bond.b) {
                let trace = NSBezierPath()
                trace.move(to: NSPoint(x: a.x, y: a.y))
                trace.line(to: NSPoint(x: b.x, y: b.y))
                trace.lineWidth = 4 / zoom
                Theme.cobalt.withAlphaComponent(0.4).setStroke()
                trace.stroke()
            }
        case .aromatize(let ring):
            Theme.cobalt.setStroke()
            path.stroke()
            guard let molecule = document.molecule(containing: ring.first ?? AtomID()) else { break }
            let polygon = molecule.worldPolygon(ring)
            guard polygon.count >= 3 else { break }
            let outline = NSBezierPath()
            outline.move(to: NSPoint(x: polygon[0].x, y: polygon[0].y))
            for point in polygon.dropFirst() {
                outline.line(to: NSPoint(x: point.x, y: point.y))
            }
            outline.close()
            outline.lineWidth = 2 / zoom
            outline.setLineDash([5 / zoom, 4 / zoom], count: 2, phase: 0)
            Theme.emerald.setStroke()
            outline.stroke()
        case .chain(let points):
            // Subtle raw trace underneath, crisp snapped ghost bonds on top.
            Theme.cobalt.withAlphaComponent(0.22).setStroke()
            path.lineWidth = 2.2 / zoom
            path.stroke()
            for (start, end) in zip(points, points.dropFirst()) {
                let ghost = NSBezierPath()
                ghost.move(to: NSPoint(x: start.x, y: start.y))
                ghost.line(to: NSPoint(x: end.x, y: end.y))
                ghost.lineWidth = 2.4 / zoom
                ghost.lineCapStyle = .round
                Theme.cobalt.setStroke()
                ghost.stroke()
            }
            for point in points {
                let dot = NSBezierPath(ovalIn: NSRect(
                    x: point.x - 2.5 / zoom,
                    y: point.y - 2.5 / zoom,
                    width: 5 / zoom,
                    height: 5 / zoom
                ))
                Theme.cobalt.setFill()
                dot.fill()
            }
            if points.count >= 3, let tip = points.last {
                let previous = points[points.count - 2]
                let direction = (tip - previous).normalized()
                let normal = Point2D(x: -direction.y, y: direction.x)
                let badge = tip + normal * (16 / zoom)
                drawCapsule("C\(points.count)", at: badge, active: true)
            }
        case .formingLoop(let center, let radius):
            Theme.cobalt.withAlphaComponent(0.18).setStroke()
            path.stroke()
            let ring = NSBezierPath(ovalIn: NSRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
            ring.lineWidth = 2 / zoom
            ring.setLineDash([7 / zoom, 5 / zoom], count: 2, phase: 0)
            Theme.cobalt.withAlphaComponent(0.8).setStroke()
            ring.stroke()
        case .loop:
            Theme.cobalt.setStroke()
            path.stroke()
        case .none:
            Theme.cobalt.setStroke()
            path.stroke()
        }
    }

    private func drawRadial() {
        switch interaction {
        case .drawingStroke(let session):
            if case .loopRadial(let radial) = session.phase {
                drawRingRadial(radial)
            }
        case .radialFlick(let session):
            drawFlickMenu(session)
        default:
            break
        }
    }

    private func drawRingRadial(_ session: RingRadialSession) {
        if let size = session.selected.ringSize {
            let polygon: [Point2D]
            switch session.attachment {
            case .fused(let bondID):
                if let molecule = document.molecule(containing: bondID),
                   let bond = molecule.bond(bondID),
                   let a = molecule.worldPosition(of: bond.a),
                   let b = molecule.worldPosition(of: bond.b) {
                    polygon = RingGeometry.fusedPolygon(
                        a: a,
                        b: b,
                        size: size,
                        outward: DocumentEngine.outwardNormal(for: bond, in: molecule)
                    )
                } else {
                    polygon = []
                }
            case .attached(let atomID, let direction):
                if let molecule = document.molecule(containing: atomID),
                   let anchor = molecule.worldPosition(of: atomID) {
                    polygon = RingGeometry.attachedPolygon(
                        anchor: anchor,
                        direction: direction,
                        size: size
                    )
                } else {
                    polygon = []
                }
            case .standalone:
                polygon = RingGeometry.standalonePolygon(center: session.ringCenter, size: size)
            }

            if let first = polygon.first {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: first.x, y: first.y))
                for point in polygon.dropFirst() {
                    path.line(to: NSPoint(x: point.x, y: point.y))
                }
                path.close()
                path.lineWidth = 2 / zoom
                path.setLineDash([6 / zoom, 4 / zoom], count: 2, phase: 0)
                Theme.cobalt.withAlphaComponent(0.85).setStroke()
                path.stroke()
                if session.selected == .benzene {
                    drawGhostDoubleBonds(polygon)
                }
            }
        }

        let deadzone = NSBezierPath(ovalIn: NSRect(
            x: session.anchor.x - session.deadzoneRadius,
            y: session.anchor.y - session.deadzoneRadius,
            width: session.deadzoneRadius * 2,
            height: session.deadzoneRadius * 2
        ))
        deadzone.lineWidth = 1.2 / zoom
        deadzone.setLineDash([4 / zoom, 4 / zoom], count: 2, phase: 0)
        Theme.cobalt.withAlphaComponent(0.45).setStroke()
        deadzone.stroke()

        let centerLabel = session.wheelSize.map { "\($0)-ring" } ?? "Benzene"
        let centerActive = session.wheelSize.map { session.selected == .ring($0) }
            ?? (session.selected == .benzene)
        drawCapsule(centerLabel, at: session.anchor, active: centerActive)
        let radius = 64.0
        for direction in RadialDirection.allCases {
            let point = session.anchor + direction.vector.normalized() * radius
            let expected: RingChoice = direction == .w ? .cancel : .ring(direction.ringSize ?? 6)
            let label = direction == .w ? "Cancel" : "\(direction.ringSize ?? 6)"
            drawCapsule(label, at: point, active: session.selected == expected)
        }
    }

    private func drawGhostDoubleBonds(_ polygon: [Point2D]) {
        guard polygon.count >= 6 else { return }
        let center = Point2D.centroid(of: polygon)
        for index in stride(from: 0, to: polygon.count, by: 2) {
            let a = polygon[index]
            let b = polygon[(index + 1) % polygon.count]
            let midpoint = Point2D.midpoint(a, b)
            let inward = (center - midpoint).normalized()
            guard inward != .zero else { continue }
            let offset = 4.2
            let first = a + inward * offset
            let second = b + inward * offset
            let direction = (second - first).normalized()
            let trimmedStart = first + direction * 3
            let trimmedEnd = second - direction * 3
            let path = NSBezierPath()
            path.move(to: NSPoint(x: trimmedStart.x, y: trimmedStart.y))
            path.line(to: NSPoint(x: trimmedEnd.x, y: trimmedEnd.y))
            path.lineWidth = 1.5 / zoom
            path.setLineDash([5 / zoom, 3 / zoom], count: 2, phase: 0)
            Theme.cobalt.withAlphaComponent(0.65).setStroke()
            path.stroke()
        }
    }

    private func drawFlickMenu(_ session: RadialFlickSession) {
        let deadzone = NSBezierPath(ovalIn: NSRect(
            x: session.anchor.x - session.menu.deadzoneRadius,
            y: session.anchor.y - session.menu.deadzoneRadius,
            width: session.menu.deadzoneRadius * 2,
            height: session.menu.deadzoneRadius * 2
        ))
        deadzone.lineWidth = 1.2 / zoom
        deadzone.setLineDash([4 / zoom, 4 / zoom], count: 2, phase: 0)
        Theme.cobalt.withAlphaComponent(0.45).setStroke()
        deadzone.stroke()

        let contextLabel: String
        switch session.context {
        case .atom: contextLabel = "Atom"
        case .bond: contextLabel = "Bond"
        case .empty: contextLabel = "Canvas"
        }
        drawCapsule(contextLabel, at: session.anchor, active: false)

        for slice in session.menu.slices {
            let point = session.anchor + slice.direction.vector.normalized() * 66
            drawCapsule(
                slice.label,
                at: point,
                active: session.hovered?.direction == slice.direction
            )
        }
    }

    private func drawCapsule(_ text: String, at point: Point2D, active: Bool) {
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: Theme.font(size: 10.5, weight: .medium),
                .foregroundColor: active ? NSColor.white : Theme.ink
            ]
        )
        let size = attributed.size()
        let rect = NSRect(
            x: point.x - size.width / 2 - 7,
            y: point.y - size.height / 2 - 3,
            width: size.width + 14,
            height: size.height + 6
        )
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        if active {
            Theme.cobalt.setFill()
        } else {
            Theme.paper.withAlphaComponent(0.96).setFill()
        }
        path.fill()
        (active ? Theme.cobalt : Theme.ink.withAlphaComponent(0.18)).setStroke()
        path.lineWidth = 1
        path.stroke()
        attributed.draw(in: NSRect(
            x: point.x - size.width / 2,
            y: point.y - size.height / 2,
            width: size.width,
            height: size.height
        ))
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if spaceHeld {
            beginPan(event)
            return
        }

        let world = worldPoint(event)
        lastWorld = world
        let hit = DocumentEngine.hitTest(document, at: world, layout: schemeLayout)
        hovered = hit
        hoveredMolecule = moleculeID(for: hit)
        needsDisplay = true

        switch hit {
        case .reactionHandle(let moleculeID):
            interaction = .draggingReactionHandle(moleculeID)
            dragBase = document
            dragStartWorld = world
            setFeedback("Drag right, release to create the reaction")
            return
        case .reactionArrow(let arrowID):
            showReagentEditor(arrowID)
            return
        case .atom(let atomID):
            if let molecule = document.molecule(containing: atomID) {
                selectedMolecule = molecule.id
                needsDisplay = true
            }
        case .bond, .empty:
            break
        }

        if event.modifierFlags.contains(.command) {
            if case .atom(let atomID) = hit,
               document.molecule(containing: atomID) != nil {
                interaction = .movingAtom(atomID)
                dragBase = document
                dragStartWorld = world
                setFeedback("Move atom")
                return
            }
            if let molecule = document.moleculeNear(world, padding: 8) {
                interaction = .movingMolecule(molecule.id)
                dragBase = document
                dragStartWorld = world
                setFeedback("Move molecule")
                return
            }
        }

        beginStroke(world)
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            beginPan(event)
        } else {
            super.otherMouseDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let world = worldPoint(event)
        lastWorld = world
        let hit = DocumentEngine.hitTest(document, at: world, layout: schemeLayout)
        let context: RadialContext
        switch hit {
        case .atom(let atomID): context = .atom(atomID)
        case .bond(let bondID): context = .bond(bondID)
        default: context = .empty
        }
        interaction = .radialFlick(RadialFlickSession(
            anchor: world,
            context: context,
            deadzoneRadius: 24 / Double(zoom)
        ))
        hovered = hit
        hoveredMolecule = moleculeID(for: hit)
        setFeedback("Radial menu")
        needsDisplay = true
    }

    private func handleDrag(_ event: NSEvent) {
        let world = worldPoint(event)
        lastWorld = world

        switch interaction {
        case .panning:
            let local = convert(event.locationInWindow, from: nil)
            pan.x += local.x - lastPanPoint.x
            pan.y += local.y - lastPanPoint.y
            lastPanPoint = local
            needsDisplay = true

        case .movingMolecule(let moleculeID):
            guard let base = dragBase else { return }
            document = DocumentEngine.moveMolecule(
                base,
                molecule: moleculeID,
                by: world - dragStartWorld
            )
            refreshLayout()
            setFeedback("Move molecule")
            needsDisplay = true

        case .movingAtom(let atomID):
            guard let base = dragBase else { return }
            document = DocumentEngine.moveAtom(base, atom: atomID, to: world)
            refreshLayout()
            setFeedback("Move atom")
            needsDisplay = true

        case .draggingReactionHandle:
            setFeedback("Release to create the reaction")
            needsDisplay = true

        case .drawingStroke(var session):
            let dragThreshold = 6 / Double(zoom)
            if !session.hasDragged {
                guard session.start.distance(to: world) > dragThreshold else { return }
                session.hasDragged = true
            }
            if let last = session.points.last,
               last.distance(to: world) < 1.2 / Double(zoom) { return }
            session.points.append(world)

            switch session.phase {
            case .tracing:
                let classification = StrokeClassifier.classify(session.points, in: document)
                activeClassification = classification
                if case .loop(let center, _) = classification {
                    let attachment = RingRadialSession.resolveAttachment(
                        start: session.start,
                        end: world,
                        loopCenter: center,
                        in: document
                    )
                    var radial = RingRadialSession(
                        anchor: world,
                        ringCenter: center,
                        deadzoneRadius: 28 / Double(zoom),
                        attachment: attachment
                    )
                    radial.update(cursor: world)
                    session.phase = .loopRadial(radial)
                    setFeedback("Ring selector · \(radial.selected.label)")
                } else {
                    session.phase = .tracing(preview(for: classification))
                    setFeedback(feedback(for: classification))
                }
                interaction = .drawingStroke(session)
            case .loopRadial(var radial):
                radial.update(cursor: world)
                session.phase = .loopRadial(radial)
                interaction = .drawingStroke(session)
                setFeedback("Ring selector · \(radial.selected.label)")
            }
            needsDisplay = true

        case .radialFlick(var session):
            session.update(cursor: world)
            interaction = .radialFlick(session)
            setFeedback(session.hovered?.label ?? "Radial menu")
            needsDisplay = true

        case .idle:
            break
        }
    }

    private func handleMouseUp(_ event: NSEvent) {
        let world = worldPoint(event)
        lastWorld = world
        defer {
            interaction = .idle
            activeClassification = .none
            dragBase = nil
            needsDisplay = true
        }

        switch interaction {
        case .drawingStroke(let session):
            if case .loopRadial(var radial) = session.phase {
                radial.update(cursor: world)
                applyRingChoice(radial)
            } else if session.hasDragged {
                applyStroke(
                    activeClassification,
                    at: session.start,
                    end: session.points.last ?? session.start
                )
            } else {
                let hit = DocumentEngine.hitTest(document, at: world, layout: schemeLayout)
                applyClick(hit, at: world)
            }

        case .radialFlick(var session):
            session.update(cursor: world)
            if let action = session.action {
                apply(action, context: session.context, anchor: session.anchor)
            }

        case .draggingReactionHandle(let moleculeID):
            guard world.x - dragStartWorld.x >= 24 / Double(zoom) else {
                setFeedback("Reaction cancelled")
                return
            }
            let created = DocumentEngine.createReactionStep(document, from: moleculeID)
            if created.document != document {
                commit(created.document, feedback: "Reaction step")
            } else {
                setFeedback("Reaction needs a molecule")
            }

        case .movingMolecule, .movingAtom:
            finishMove()

        case .panning, .idle:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) { handleDrag(event) }
    override func mouseUp(with event: NSEvent) { handleMouseUp(event) }
    override func rightMouseDragged(with event: NSEvent) { handleDrag(event) }
    override func rightMouseUp(with event: NSEvent) { handleMouseUp(event) }
    override func otherMouseDragged(with event: NSEvent) { handleDrag(event) }
    override func otherMouseUp(with event: NSEvent) { handleMouseUp(event) }

    override func mouseMoved(with event: NSEvent) {
        let world = worldPoint(event)
        lastWorld = world
        let hit = DocumentEngine.hitTest(document, at: world, layout: schemeLayout)
        if case .atom(let atomID) = hit {
            selectedAtom = atomID
        }
        if hit != hovered {
            hovered = hit
            hoveredMolecule = moleculeID(for: hit)
            needsDisplay = true
        }
        switch hit {
        case .reactionHandle, .reactionArrow:
            NSCursor.pointingHand.set()
        case .atom, .bond:
            NSCursor.crosshair.set()
        case .empty:
            NSCursor.arrow.set()
        }
        if case .idle = interaction {
            setFeedback(hoverDescription(hit))
        }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = .empty
        hoveredMolecule = nil
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        if case .drawingStroke(var session) = interaction,
           case .loopRadial(var radial) = session.phase {
            guard event.scrollingDeltaY != 0 else { return }
            radial.adjustWheel(by: event.scrollingDeltaY > 0 ? 1 : -1)
            session.phase = .loopRadial(radial)
            interaction = .drawingStroke(session)
            setFeedback("Ring selector · \(radial.selected.label)")
            needsDisplay = true
            return
        }

        let local = convert(event.locationInWindow, from: nil)
        let world = Point2D(
            x: Double((local.x - pan.x) / zoom),
            y: Double((local.y - pan.y) / zoom)
        )
        let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.08 : 0.92
        let nextZoom = min(4, max(0.3, zoom * factor))
        pan = CGPoint(
            x: local.x - CGFloat(world.x) * nextZoom,
            y: local.y - CGFloat(world.y) * nextZoom
        )
        zoom = nextZoom
        needsDisplay = true
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 51 || event.keyCode == 117 {
            switch hovered {
            case .atom(let atomID):
                handleAtomKey("\u{7f}", atomID: atomID)
            case .bond(let bondID):
                handleBondKey("\u{7f}", bondID: bondID)
            default:
                if let selectedAtom {
                    handleAtomKey("\u{7f}", atomID: selectedAtom)
                } else {
                    setFeedback("Hover an atom or bond to delete")
                }
            }
            return
        }

        guard let characters = event.charactersIgnoringModifiers?.lowercased(), !characters.isEmpty else {
            super.keyDown(with: event)
            return
        }
        if characters == " " || event.keyCode == 49 {
            spaceHeld = true
            return
        }

        switch hovered {
        case .atom(let atomID):
            handleAtomKey(characters, atomID: atomID)
        case .bond(let bondID):
            handleBondKey(characters, bondID: bondID)
        default:
            if let selectedAtom {
                handleAtomKey(characters, atomID: selectedAtom)
            } else {
                setFeedback("Hover an atom or bond, then press a key")
            }
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            spaceHeld = false
        } else {
            super.keyUp(with: event)
        }
    }

    private func handleAtomKey(_ key: String, atomID: AtomID) {
        guard let molecule = document.molecule(containing: atomID),
              let atom = molecule.atom(atomID) else { return }

        if key == "\u{7f}" || key == "\u{8}" {
            commit(DocumentEngine.deleteAtom(document, atom: atomID), feedback: "Deleted atom")
            return
        }

        let elementTokens: [String]?
        switch key {
        case "c": elementTokens = nil
        case "o": elementTokens = ["O"]
        case "n": elementTokens = ["N"]
        case "s": elementTokens = ["S"]
        case "f": elementTokens = ["F"]
        case "l": elementTokens = ["Cl"]
        case "b": elementTokens = ["Br"]
        default: elementTokens = nil
        }

        if ["c", "o", "n", "s", "f", "l", "b"].contains(key) {
            commit(
                DocumentEngine.setAtomTokens(document, atom: atomID, tokens: elementTokens),
                feedback: "Atom → \(elementTokens?.joined() ?? "C")"
            )
            return
        }

        switch key {
        case "p":
            commit(
                DocumentEngine.setAtomTokens(document, atom: atomID, tokens: ["Ph"]),
                feedback: "Atom → Ph"
            )
        case "a", "5", "6":
            let size = key == "5" ? 5 : 6
            let aromatic = key == "a"
            var direction = molecule.worldPosition(of: atom) - molecule.centroid()
            if direction == .zero { direction = Point2D(x: 1, y: 0) }
            commit(
                DocumentEngine.addRing(
                    document,
                    at: .zero,
                    size: size,
                    aromatic: aromatic,
                    attachment: .attached(atom: atomID, direction: direction.normalized())
                ),
                feedback: "Attached \(size)-ring"
            )
        default:
            break
        }
    }

    private func handleBondKey(_ key: String, bondID: BondID) {
        if key == "\u{7f}" || key == "\u{8}" {
            commit(DocumentEngine.deleteBond(document, bond: bondID), feedback: "Cut bond")
            return
        }
        switch key {
        case "1":
            commit(DocumentEngine.setBondOrder(document, bond: bondID, order: .single), feedback: "Single bond")
        case "2":
            commit(DocumentEngine.setBondOrder(document, bond: bondID, order: .double), feedback: "Double bond")
        case "3":
            commit(DocumentEngine.setBondOrder(document, bond: bondID, order: .triple), feedback: "Triple bond")
        case "w":
            commit(DocumentEngine.setBondStereo(document, bond: bondID, stereo: .wedge), feedback: "Wedge")
        case "d":
            commit(DocumentEngine.setBondStereo(document, bond: bondID, stereo: .dash), feedback: "Dash")
        case "a":
            commit(
                DocumentEngine.addRing(
                    document,
                    at: .zero,
                    size: 6,
                    aromatic: true,
                    attachment: .fused(bond: bondID)
                ),
                feedback: "Fused benzene"
            )
        case "5", "6":
            let size = key == "5" ? 5 : 6
            commit(
                DocumentEngine.addRing(
                    document,
                    at: .zero,
                    size: size,
                    attachment: .fused(bond: bondID)
                ),
                feedback: "Fused \(size)-ring"
            )
        default:
            break
        }
    }

    // MARK: - Actions

    private func beginPan(_ event: NSEvent) {
        interaction = .panning
        lastPanPoint = convert(event.locationInWindow, from: nil)
        setFeedback("Pan")
    }

    private func beginStroke(_ world: Point2D) {
        activeClassification = .none
        dragBase = document
        interaction = .drawingStroke(StrokeSession(
            start: world,
            points: [world]
        ))
        setFeedback("Draw")
    }

    private func applyClick(_ hit: HitTarget, at point: Point2D) {
        switch hit {
        case .bond(let bondID):
            commit(DocumentEngine.cycleBondOrder(document, bond: bondID), feedback: "Bond order")
        case .atom(let atomID):
            if let molecule = document.molecule(containing: atomID) {
                selectedMolecule = molecule.id
                selectedAtom = atomID
                needsDisplay = true
                commit(
                    DocumentEngine.sproutBond(document, atom: atomID),
                    feedback: "Bond · press an element key"
                )
            }
        case .reactionArrow(let arrowID):
            showReagentEditor(arrowID)
        case .reactionHandle:
            setFeedback("Drag the handle right to create a reaction")
        case .empty:
            commit(DocumentEngine.addStandardBond(document, at: point), feedback: "Bond")
            selectedMolecule = nil
            selectedAtom = nil
        }
    }

    private func applyStroke(_ classification: StrokeClassification, at point: Point2D, end: Point2D) {
        switch classification {
        case .aromatize(let ring):
            commit(DocumentEngine.aromatize(document, ring: ring), feedback: "Aromatized ring")
        case .cut(let bonds):
            guard !bonds.isEmpty else { return }
            commit(DocumentEngine.cut(document, bonds: bonds), feedback: "Cut \(bonds.count) bond(s)")
        case .trace(let bondID):
            commit(DocumentEngine.cycleBondOrder(document, bond: bondID), feedback: "Bond order")
        case .chain(let points):
            guard points.count >= 2 else { return }
            commit(DocumentEngine.addChain(document, points: points), feedback: "Chain")
        case .loop(let center, _):
            commit(
                DocumentEngine.addRing(document, at: center, size: 6, aromatic: true),
                feedback: "Benzene"
            )
        case .formingLoop(let center, _):
            let target = RingRadialSession.resolveAttachment(
                start: point,
                end: end,
                loopCenter: center,
                in: document
            )
            let attachment: RingAttachment
            switch target {
            case .standalone:
                attachment = .standalone
            case .attached(let atom, let direction):
                attachment = .attached(atom: atom, direction: direction)
            case .fused(let bond):
                attachment = .fused(bond: bond)
            }
            commit(
                DocumentEngine.addRing(
                    document,
                    at: center,
                    size: 6,
                    aromatic: true,
                    attachment: attachment
                ),
                feedback: "Benzene"
            )
        case .none:
            break
        }
    }

    private func applyRingChoice(_ session: RingRadialSession) {
        guard !session.selected.isCancel, let size = session.selected.ringSize else {
            setFeedback("Ring cancelled")
            return
        }
        let attachment: RingAttachment
        switch session.attachment {
        case .fused(let bondID):
            attachment = .fused(bond: bondID)
        case .attached(let atomID, let direction):
            attachment = .attached(atom: atomID, direction: direction)
        case .standalone:
            attachment = .standalone
        }
        let updated = DocumentEngine.addRing(
            document,
            at: session.ringCenter,
            size: size,
            aromatic: session.selected == .benzene,
            attachment: attachment
        )
        commit(updated, feedback: "Added \(session.selected.label)")
    }

    private func apply(_ action: RadialAction, context: RadialContext, anchor: Point2D) {
        let updated: Document
        let message: String

        switch action {
        case .setAtom(let tokens):
            guard let atomID = context.atomID else { return }
            updated = DocumentEngine.setAtomTokens(document, atom: atomID, tokens: tokens)
            message = "Atom → \(tokens?.joined() ?? "C")"
        case .deleteAtom:
            guard let atomID = context.atomID else { return }
            updated = DocumentEngine.deleteAtom(document, atom: atomID)
            message = "Deleted atom"
        case .setBondOrder(let order):
            guard let bondID = context.bondID else { return }
            updated = DocumentEngine.setBondOrder(document, bond: bondID, order: order)
            message = "Bond order \(order.rawValue)"
        case .setBondStereo(let stereo):
            guard let bondID = context.bondID else { return }
            updated = DocumentEngine.setBondStereo(document, bond: bondID, stereo: stereo)
            message = stereo.rawValue.capitalized
        case .cutBond:
            guard let bondID = context.bondID else { return }
            updated = DocumentEngine.cut(document, bonds: [bondID])
            message = "Cut bond"
        case .fuseRing(let size):
            guard let bondID = context.bondID else { return }
            updated = DocumentEngine.addRing(
                document,
                at: .zero,
                size: size,
                attachment: .fused(bond: bondID)
            )
            message = "Fused \(size)-ring"
        case .fuseBenzene:
            guard let bondID = context.bondID else { return }
            updated = DocumentEngine.addRing(
                document,
                at: .zero,
                size: 6,
                aromatic: true,
                attachment: .fused(bond: bondID)
            )
            message = "Fused benzene"
        case .benzene:
            updated = DocumentEngine.addRing(document, at: anchor, size: 6, aromatic: true)
            message = "Benzene"
        case .ring(let size):
            updated = DocumentEngine.addRing(document, at: anchor, size: size)
            message = "\(size)-ring"
        case .reactionArrow:
            guard let molecule = document.moleculeNear(anchor, padding: 48)
                ?? nearestMolecule(to: anchor) else {
                setFeedback("Draw a molecule first")
                return
            }
            updated = DocumentEngine.createReactionStep(document, from: molecule.id).document
            message = "Reaction step"
        case .clear:
            selectedMolecule = nil
            needsDisplay = true
            setFeedback("Selection cleared")
            return
        }

        commit(updated, feedback: message)
    }

    private func finishMove() {
        let laidOut = SchemeAutoLayout.layout(document)
        if laidOut.document != history.current {
            history.commit(laidOut.document)
        }
        document = laidOut.document
        schemeLayout = laidOut.layout
        setFeedback("Moved")
        needsDisplay = true
    }

    private func commit(_ newDocument: Document, feedback: String) {
        let laidOut = SchemeAutoLayout.layout(newDocument)
        guard laidOut.document != document else {
            setFeedback(feedback)
            return
        }
        history.commit(laidOut.document)
        document = laidOut.document
        schemeLayout = laidOut.layout
        setFeedback(feedback)
        needsDisplay = true
    }

    private func refreshLayout() {
        schemeLayout = SchemeAutoLayout.layout(document).layout
    }

    private func fitToContent() {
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

    // MARK: - Helpers

    private func showReagentEditor(_ arrowID: ReactionID) {
        guard let arrow = document.arrows.first(where: { $0.id == arrowID }),
              let geometry = schemeLayout.arrows[arrowID] else { return }
        reagentPopover?.close()

        // Live updates mutate the canvas so the arrow and downstream molecules
        // follow each keystroke; a single history commit lands when the popover
        // closes, so Undo steps over the whole edit rather than each character.
        reagentEditBase = document
        let controller = ReagentEditorController(top: arrow.reagentTop, bottom: arrow.reagentBottom)
        controller.onChange = { [weak self] top, bottom in
            guard let self else { return }
            let updated = DocumentEngine.updateReagents(
                self.document,
                arrow: arrowID,
                top: top,
                bottom: bottom
            )
            self.document = updated
            self.schemeLayout = SchemeAutoLayout.layout(updated).layout
            self.needsDisplay = true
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

    private func worldPoint(_ event: NSEvent) -> Point2D {
        let local = convert(event.locationInWindow, from: nil)
        return Point2D(
            x: Double((local.x - pan.x) / zoom),
            y: Double((local.y - pan.y) / zoom)
        )
    }

    private func viewPoint(_ point: Point2D) -> NSPoint {
        NSPoint(x: point.x * zoom + pan.x, y: point.y * zoom + pan.y)
    }

    private func moleculeID(for hit: HitTarget) -> MoleculeID? {
        switch hit {
        case .atom(let atomID):
            return document.molecule(containing: atomID)?.id
        case .bond(let bondID):
            return document.molecule(containing: bondID)?.id
        case .reactionHandle(let moleculeID):
            return moleculeID
        default:
            return nil
        }
    }

    private func nearestMolecule(to point: Point2D) -> Molecule? {
        document.molecules.min { first, second in
            first.boundingBox.center.distance(to: point) < second.boundingBox.center.distance(to: point)
        }
    }

    private func hoverDescription(_ hit: HitTarget) -> String {
        switch hit {
        case .atom:
            return "Atom · click sprouts a bond · c o n s f l b p a 5 6 Delete"
        case .bond:
            return "Bond · 1 2 3 w d a 5 6 Delete"
        case .reactionHandle:
            return "Drag the arrow handle for a reaction step"
        case .reactionArrow:
            return "Click to edit reagents"
        case .empty:
            return "Draw · right-drag for the radial menu"
        }
    }

    private func feedback(for classification: StrokeClassification) -> String {
        switch classification {
        case .chain: return "Chain"
        case .loop: return "Closed loop · release for the ring selector"
        case .formingLoop: return "Close loop for rings"
        case .cut(let bonds): return "Cut \(bonds.count) bond(s)"
        case .trace: return "Trace bond · cycle order"
        case .aromatize: return "Aromatize ring"
        case .none: return "Draw"
        }
    }

    private func preview(for classification: StrokeClassification) -> StrokePreview {
        switch classification {
        case .chain(let points): return .chain(points)
        case .loop: return .loop([])
        case .formingLoop(let center, let radius): return .formingLoop(center: center, radius: radius)
        case .cut(let bonds): return .slash(bonds)
        case .trace(let bond): return .trace(bond)
        case .aromatize(let atoms): return .aromatize(atoms)
        case .none: return .none
        }
    }
}

final class ReagentEditorController: NSViewController, NSTextFieldDelegate {
    var onChange: ((String, String) -> Void)?
    private let topField = NSTextField()
    private let bottomField = NSTextField()

    init(top: String, bottom: String) {
        super.init(nibName: nil, bundle: nil)
        topField.stringValue = top
        bottomField.stringValue = bottom
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 118))

        let topLabel = NSTextField(labelWithString: "Above arrow")
        topLabel.font = Theme.font(size: 11)
        topLabel.textColor = Theme.slate
        topLabel.frame = NSRect(x: 12, y: 86, width: 76, height: 17)
        container.addSubview(topLabel)

        let bottomLabel = NSTextField(labelWithString: "Below arrow")
        bottomLabel.font = Theme.font(size: 11)
        bottomLabel.textColor = Theme.slate
        bottomLabel.frame = NSRect(x: 12, y: 50, width: 76, height: 17)
        container.addSubview(bottomLabel)

        topField.frame = NSRect(x: 94, y: 80, width: 174, height: 24)
        bottomField.frame = NSRect(x: 94, y: 42, width: 174, height: 24)
        for field in [topField, bottomField] {
            field.font = Theme.font(size: 12)
            field.placeholderString = "Reagent"
            field.delegate = self
            field.bezelStyle = .roundedBezel
            container.addSubview(field)
        }

        let hint = NSTextField(labelWithString: "Live updates arrow length and Auto Layout")
        hint.font = Theme.font(size: 10)
        hint.textColor = Theme.slate
        hint.frame = NSRect(x: 12, y: 14, width: 256, height: 16)
        container.addSubview(hint)

        view = container
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(topField)
    }

    func controlTextDidChange(_ obj: Notification) {
        onChange?(topField.stringValue, bottomField.stringValue)
    }
}

extension CanvasNSView: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        guard let base = reagentEditBase else { return }
        reagentEditBase = nil
        guard document != base else { return }
        history.commit(document)
        setFeedback("Reagents updated")
    }
}
