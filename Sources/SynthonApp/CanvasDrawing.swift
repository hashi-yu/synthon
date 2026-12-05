import AppKit
import SynthonCore

extension CanvasNSView {
    func drawCanvas(_ dirtyRect: NSRect) {
        Theme.paper.setFill()
        dirtyRect.fill()
        drawDotGrid()

        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        context.cgContext.translateBy(x: pan.x, y: pan.y)
        context.cgContext.scaleBy(x: zoom, y: zoom)

        let suppressed = suppressedTypedAtom()
        let marks = Editor.overlayMarks(editor, zoom: Double(zoom))
        SchemeRenderer.draw(
            document: preview.room?.document ?? editor.document,
            layout: layoutAroundPreview(),
            options: RenderOptions(
                showDiff: showDiff,
                hovered: legacyHit(editor.hover),
                hoveredMolecule: hoveredMolecule(),
                showHandles: editor.shiftHeld,
                labelBackground: Theme.paper,
                suppressedLabels: suppressed.map { [$0] } ?? []
            )
        )

        drawHover()
        if let plan = preview.ringPlan { drawRingPlan(plan) }
        drawPendingPenBonds()
        drawTypedPreview(marks)
        drawPenPreview(marks)
        drawNamingPreview()
        drawTunePreview()
        drawOverlayMarks(marks)
        drawReactionDrag()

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
                context.fillEllipse(in: CGRect(
                    x: x - radius,
                    y: cursorY - radius,
                    width: radius * 2,
                    height: radius * 2
                ))
                cursorY += spacing
            }
            x += spacing
        }
    }

    private func drawEmptyHint() {
        guard editor.document.molecules.isEmpty, case .idle = editor.mode else { return }
        let title = NSAttributedString(
            string: "Draw a molecule",
            attributes: [
                .font: Theme.boldFont(size: 20),
                .foregroundColor: Theme.ink.withAlphaComponent(0.5)
            ]
        )
        let subtitle = NSAttributedString(
            string: "Click to place a \(editor.placement.name) · drag for a chain · type a name for a skeleton",
            attributes: [
                .font: Theme.font(size: 12),
                .foregroundColor: Theme.slate.withAlphaComponent(0.8)
            ]
        )
        let titleSize = title.size()
        let subtitleSize = subtitle.size()
        title.draw(at: NSPoint(x: bounds.midX - titleSize.width / 2, y: bounds.midY - titleSize.height))
        subtitle.draw(at: NSPoint(x: bounds.midX - subtitleSize.width / 2, y: bounds.midY + 6))
    }

    // MARK: - Hover

    private func drawHover() {
        switch editor.hover {
        case .ring(let ids):
            guard let molecule = editor.document.molecule(containing: ids.first ?? AtomID()),
                  !ids.isEmpty else { return }
            let polygon = molecule.worldPolygon(ids)
            guard polygon.count >= 3 else { return }
            let path = NSBezierPath()
            path.move(to: point(polygon[0]))
            for vertex in polygon.dropFirst() { path.line(to: point(vertex)) }
            path.close()
            Theme.cobalt.withAlphaComponent(0.09).setFill()
            path.fill()
        case .bond(let id):
            guard let molecule = editor.document.molecule(containing: id),
                  let bond = molecule.bond(id),
                  let a = molecule.worldPosition(of: bond.a),
                  let b = molecule.worldPosition(of: bond.b) else { return }
            let halo = NSBezierPath()
            halo.move(to: point(a))
            halo.line(to: point(b))
            halo.lineWidth = 11
            Theme.cobalt.withAlphaComponent(0.2).setStroke()
            halo.stroke()
        case .atom(let id):
            guard let position = atomPosition(id) else { return }
            let halo = NSBezierPath(ovalIn: NSRect(
                x: position.x - 10,
                y: position.y - 10,
                width: 20,
                height: 20
            ))
            Theme.cobalt.withAlphaComponent(0.16).setFill()
            halo.fill()
        default:
            break
        }
    }

    /// The caret ring, start dot, run caret, and rail marks all come from
    /// `Editor.overlayMarks`.
    private func drawOverlayMarks(_ marks: EditorOverlay) {
        if let dot = marks.startDot, let position = atomPosition(dot.atom) {
            let center = Point2D(x: position.x, y: position.y + (dot.labeled ? 13 : 0))
            let circle = NSBezierPath(ovalIn: NSRect(
                x: center.x - 3,
                y: center.y - 3,
                width: 6,
                height: 6
            ))
            Theme.cobalt.withAlphaComponent(0.55).setFill()
            circle.fill()
        }
        if let caret = marks.caret, let position = atomPosition(caret) {
            let ring = NSBezierPath(ovalIn: NSRect(
                x: position.x - 9,
                y: position.y - 9,
                width: 18,
                height: 18
            ))
            ring.lineWidth = 1.2
            Theme.cobalt.withAlphaComponent(0.55).setStroke()
            ring.stroke()
        }
        if let run = marks.runCaret {
            let ring = NSBezierPath(ovalIn: NSRect(
                x: run.point.x - run.radius,
                y: run.point.y - run.radius,
                width: run.radius * 2,
                height: run.radius * 2
            ))
            ring.lineWidth = 1.2
            Theme.cobalt.withAlphaComponent(0.55).setStroke()
            ring.stroke()
        }
    }

    // MARK: - Ring plan

    private func drawRingPlan(_ plan: RingPlan) {
        let vertices = plan.vertices
        if let order = plan.order, vertices.count == 2 {
            let a = vertices[0].point
            let b = vertices[1].point
            let length = (b - a).length
            guard length > 1e-9 else { return }
            let unit = (b - a) / length
            let normal = Point2D(x: -unit.y, y: unit.x)
            let offsets: [Double]
            switch order {
            case .single: offsets = [0]
            case .double: offsets = [-2.4, 2.4]
            case .triple: offsets = [-4, 0, 4]
            }
            for offset in offsets {
                strokeLine(
                    a + normal * offset,
                    b + normal * offset,
                    color: Theme.cobalt.withAlphaComponent(0.55),
                    width: 1.5 / Double(zoom)
                )
            }
            return
        }
        guard vertices.count >= 3 else { return }
        let center = Point2D.centroid(of: vertices.map(\.point))
        Theme.cobalt.withAlphaComponent(0.55).setStroke()

        for index in vertices.indices {
            let a = vertices[index]
            let b = vertices[(index + 1) % vertices.count]
            if let first = a.atom, let second = b.atom, hasBond(first, second) { continue }
            strokeLine(a.point, b.point, color: Theme.cobalt.withAlphaComponent(0.55), width: 1.5 / Double(zoom))
        }

        if plan.aromatic {
            let k = 0.78
            let m = 0.15
            for index in stride(from: 0, to: vertices.count, by: 2) {
                let a = vertices[index].point
                let b = vertices[(index + 1) % vertices.count].point
                let ax = center.x + (a.x - center.x) * k
                let ay = center.y + (a.y - center.y) * k
                let bx = center.x + (b.x - center.x) * k
                let by = center.y + (b.y - center.y) * k
                strokeLine(
                    Point2D(x: ax + (bx - ax) * m, y: ay + (by - ay) * m),
                    Point2D(x: bx - (bx - ax) * m, y: by - (by - ay) * m),
                    color: Theme.cobalt.withAlphaComponent(0.55),
                    width: 1.5 / Double(zoom)
                )
            }
        } else {
            drawText(
                "\(vertices.count)",
                at: center,
                size: 12,
                color: Theme.cobalt.withAlphaComponent(0.75),
                centered: true
            )
        }
    }

    // MARK: - Pen

    private func drawPendingPenBonds() {
        guard case .pen(let pen) = editor.mode else { return }
        for step in pen.steps {
            guard let bondID = step.bond,
                  let molecule = editor.document.molecule(containing: bondID),
                  let bond = molecule.bond(bondID),
                  let a = molecule.worldPosition(of: bond.a),
                  let b = molecule.worldPosition(of: bond.b) else { continue }
            strokeLine(a, b, color: Theme.cobalt, width: 1.6 / Double(zoom))
        }
    }

    private func drawPenPreview(_ marks: EditorOverlay) {
        guard let tip = marks.railTip else { return }
        Theme.cobalt.withAlphaComponent(0.45).setFill()
        for candidate in marks.railCandidates {
            let dot = NSBezierPath(ovalIn: NSRect(
                x: candidate.x - 2.2,
                y: candidate.y - 2.2,
                width: 4.4,
                height: 4.4
            ))
            dot.fill()
        }

        let dashed = NSBezierPath()
        dashed.move(to: point(tip))
        dashed.line(to: point(editor.pointer))
        dashed.lineWidth = 1 / Double(zoom)
        dashed.setLineDash([3 / zoom, 4 / zoom], count: 2, phase: 0)
        Theme.cobalt.withAlphaComponent(0.3).setStroke()
        dashed.stroke()

        Theme.cobalt.setFill()
        let tipDot = NSBezierPath(ovalIn: NSRect(
            x: tip.x - 3.2,
            y: tip.y - 3.2,
            width: 6.4,
            height: 6.4
        ))
        tipDot.fill()

        if let count = marks.railCarbonCount {
            drawText(
                "C\(count)",
                at: Point2D(x: tip.x + 9, y: tip.y - 11),
                size: 11,
                color: Theme.cobalt,
                centered: false
            )
        }
    }

    // MARK: - Typed preview

    private func drawTypedPreview(_ marks: EditorOverlay) {
        guard let typed = preview.typed else { return }
        switch typed {
        case .replace(_, _, let layout, let bad):
            guard let atomID = suppressedTypedAtom(), let position = atomPosition(atomID), let layout else { return }
            SchemeRenderer.drawGroups(
                layout,
                at: position,
                color: bad ? Theme.crimson : Theme.cobalt,
                underline: true,
                background: Theme.paper
            )
        case .sprout(let atom, let points, let alternatives, _, _, let head, _):
            drawTypedHead(atom: atom, head: head)
            drawTypedChain(atom: atom, head: head, points: points)
            drawTypedAlternatives(alternatives)
        case .skeleton(let atom, let core, _, let wherePoints, let points, let alternatives, _, let head, _, let position):
            drawTypedHead(atom: atom, head: head)
            drawTypedChain(atom: atom, head: head, points: points)
            if let position, let at = points.last?.point ?? atomPosition(atom) {
                drawText(
                    "\(position) 位",
                    at: Point2D(x: at.x + 9, y: at.y - 13),
                    size: 12,
                    color: Theme.cobalt,
                    centered: false
                )
            }
            drawGhostSkeleton(core, positions: wherePoints)
            drawTypedAlternatives(alternatives)
        }
        _ = marks
    }

    private func drawTypedHead(atom: AtomID, head: TypingHead?) {
        guard let head, let layout = head.layout, let position = atomPosition(atom) else { return }
        SchemeRenderer.drawGroups(
            layout,
            at: position,
            color: layout.isOverValent ? Theme.crimson : Theme.cobalt,
            underline: true,
            background: Theme.paper
        )
    }

    private func drawTypedChain(atom: AtomID, head: TypingHead?, points: [PreviewPoint]) {
        guard let start = atomPosition(atom) else { return }
        // The start atom's label is the one the preview shows, so a relabeled
        // start trims its new bonds as any labeled atom does.
        let startLayout = head?.layout ?? editor.document.molecule(containing: atom)?.labelLayout(for: atom)
        for (index, point) in points.enumerated() {
            let from = point.parent < 0 ? start : points[point.parent].point
            let fromTrim = point.parent < 0
                ? trimFor(startLayout)
                : (points[point.parent].layout != nil ? 9.5 : 0)
            let tipTrim = point.layout != nil ? 9.5 : 0
            let length = (point.point - from).length
            guard length > 1e-9 else { continue }
            let unit = (point.point - from) / length
            let a = from + unit * fromTrim
            let b = point.point - unit * tipTrim
            if point.order == .single, point.stereo != .none {
                drawPreviewStereo(a, b, point.stereo)
            } else {
                let offsets: [Double]
                switch point.order {
                case .single: offsets = [0]
                case .double: offsets = [-2.4, 2.4]
                case .triple: offsets = [-4, 0, 4]
                }
                let normal = Point2D(x: -unit.y, y: unit.x)
                for offset in offsets {
                    strokeLine(
                        a + normal * offset,
                        b + normal * offset,
                        color: Theme.cobalt,
                        width: 1.6 / Double(zoom)
                    )
                }
            }
            if let layout = point.layout {
                SchemeRenderer.drawGroups(layout, at: point.point, color: Theme.cobalt, underline: true)
            }
            _ = index
        }
    }

    private func drawTypedAlternatives(_ alternatives: [Point2D]) {
        Theme.cobalt.withAlphaComponent(0.4).setFill()
        for alternative in alternatives {
            let dot = NSBezierPath(ovalIn: NSRect(
                x: alternative.x - 2.2,
                y: alternative.y - 2.2,
                width: 4.4,
                height: 4.4
            ))
            dot.fill()
        }
    }

    // MARK: - Naming

    private func drawNamingPreview() {
        guard let naming = preview.naming else { return }
        let pointer = editor.pointer
        if let core = naming.core {
            var positions: [Int: Point2D] = [:]
            for atom in core.atoms {
                positions[atom.id] = atom.point + pointer
            }
            drawGhostSkeleton(core, positions: positions)
        }

        let color = naming.core != nil
            ? Theme.cobalt
            : (naming.knownPrefix ? Theme.ink : Theme.crimson)
        drawText(
            naming.text,
            at: Point2D(
                x: pointer.x + 14,
                y: pointer.y + (naming.core != nil ? 62 : 16)
            ),
            size: 13,
            color: color.withAlphaComponent(naming.core != nil ? 1 : 0.75),
            centered: false
        )
    }

    private func drawGhostSkeleton(_ core: CoreSkeleton, positions: [Int: Point2D]) {
        guard let center = positions.values.isEmpty ? nil : Point2D.centroid(of: Array(positions.values)) else { return }
        for bond in core.bonds {
            guard let a = positions[bond.a], let b = positions[bond.b] else { continue }
            if bond.order == .double {
                let midpoint = Point2D.midpoint(a, b)
                let away = (midpoint - center).normalized()
                let offset = away * 4.5
                let direction = (b - a).normalized()
                strokeLine(
                    a + offset + direction * ((b - a).length * 0.18),
                    b + offset - direction * ((b - a).length * 0.18),
                    color: Theme.cobalt.withAlphaComponent(0.6),
                    width: 1.5 / Double(zoom)
                )
            }
            strokeLine(a, b, color: Theme.cobalt.withAlphaComponent(0.6), width: 1.5 / Double(zoom))
        }
        for atom in core.atoms {
            guard let tokens = atom.tokens, !tokens.isEmpty, let position = positions[atom.id] else { continue }
            let label = tokens.joined()
            let away = (position - center).normalized()
            drawText(
                label,
                at: position + away * 0.28,
                size: 12,
                color: Theme.cobalt,
                centered: true
            )
        }
    }

    // MARK: - Bond tune

    private func drawTunePreview() {
        guard let tune = preview.tune, tune.length > 1e-9 else { return }
        let scale = Double(zoom)
        let ux = (tune.grabbed.x - tune.pivot.x) / tune.length
        let uy = (tune.grabbed.y - tune.pivot.y) / tune.length

        if tune.onAngle {
            strokeLine(tune.pivot, tune.grabbed, color: Theme.cobalt, width: 2.4 / scale)
            let end = Point2D(
                x: tune.grabbed.x + ux * 26 / scale,
                y: tune.grabbed.y + uy * 26 / scale
            )
            let dashed = NSBezierPath()
            dashed.move(to: point(tune.grabbed))
            dashed.line(to: point(end))
            dashed.lineWidth = 1 / scale
            dashed.setLineDash([3 / scale, 4 / scale], count: 2, phase: 0)
            Theme.cobalt.withAlphaComponent(0.35).setStroke()
            dashed.stroke()
        }

        if tune.onLength {
            let radius = 3.4 / scale
            let dot = NSBezierPath(ovalIn: NSRect(
                x: tune.grabbed.x - radius,
                y: tune.grabbed.y - radius,
                width: radius * 2,
                height: radius * 2
            ))
            Theme.cobalt.setFill()
            dot.fill()
        }

        var parts: [(text: String, on: Bool)] = []
        if let angle = tune.bondAngle {
            parts.append((String(format: tune.onAngle ? "%.0f°" : "%.1f°", angle), tune.onAngle))
        }
        let percent = Int((tune.length / DocumentEngine.bondLength * 100).rounded())
        parts.append(("\(percent)%", tune.onLength))

        var x = tune.grabbed.x - uy * 16 / scale + ux * 6 / scale - 18 / scale
        let y = tune.grabbed.y + ux * 16 / scale + uy * 6 / scale
        for part in parts {
            drawText(
                part.text,
                at: Point2D(x: x, y: y),
                size: 11,
                color: part.on ? Theme.cobalt : Theme.slate,
                centered: false
            )
            let width = (part.text as NSString).size(withAttributes: [.font: Theme.font(size: 11)]).width
            x += width + 6 / scale
        }
    }

    // MARK: - Reaction drag

    private func drawReactionDrag() {
        guard let drag = reactionDrag,
              let molecule = editor.document.molecule(drag.molecule) else { return }
        let box = molecule.boundingBox
        let start = Point2D(x: box.maxX + 6, y: box.midY)
        let end = drag.current
        let direction = (end - start).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)

        let path = NSBezierPath()
        path.move(to: point(start))
        path.line(to: point(end))
        path.lineWidth = 2 / zoom
        path.setLineDash([5 / zoom, 4 / zoom], count: 2, phase: 0)
        Theme.cobalt.setStroke()
        path.stroke()

        let head = NSBezierPath()
        head.move(to: point(end))
        head.line(to: point(end - direction * 11 + normal * 5))
        head.line(to: point(end - direction * 11 - normal * 5))
        head.close()
        Theme.cobalt.setFill()
        head.fill()
    }

    // MARK: - Utilities

    /// The compound number sits below the molecule and everything the typed
    /// preview adds to it, so it stays clear of the preview's labels and locant.
    private func layoutAroundPreview() -> SchemeLayout {
        var layout = schemeLayout
        let atom: AtomID
        var added: [Point2D]
        switch preview.typed {
        case .sprout(let start, let points, _, _, _, _, _):
            atom = start
            added = points.map(\.point)
        case .skeleton(let start, _, _, let wherePoints, let points, _, _, _, _, _):
            atom = start
            added = points.map(\.point) + Array(wherePoints.values)
        default:
            return layout
        }
        guard let molecule = editor.document.molecule(containing: atom),
              let box = layout.moleculeBounds[molecule.id] else { return layout }
        added += [Point2D(x: box.minX, y: box.minY), Point2D(x: box.maxX, y: box.maxY)]
        layout.moleculeBounds[molecule.id] = BoundingBox(points: added)
        return layout
    }

    /// The atom whose document label the typed preview replaces or relabels.
    private func suppressedTypedAtom() -> AtomID? {
        switch preview.typed {
        case .replace(let atom, _, _, _):
            return atom
        case .sprout(let atom, _, _, _, _, let head, _):
            return head == nil ? nil : atom
        case .skeleton(let atom, _, _, _, _, _, _, let head, _, _):
            return head == nil ? nil : atom
        default:
            return nil
        }
    }

    private func atomPosition(_ id: AtomID) -> Point2D? {
        guard let molecule = editor.document.molecule(containing: id) else { return nil }
        return molecule.worldPosition(of: id)
    }

    private func hasBond(_ first: AtomID, _ second: AtomID) -> Bool {
        editor.document.molecule(containing: first)?.bond(between: first, and: second) != nil
    }

    /// The handle shows only while Shift is held and the pointer is over a
    /// molecule or its handle. It is what the hit test uses too.
    private func hoveredMolecule() -> MoleculeID? {
        guard editor.shiftHeld else { return nil }
        for molecule in editor.document.molecules where !molecule.atoms.isEmpty {
            if molecule.boundingBox.contains(editor.pointer)
                || DocumentEngine.reactionHandleFrame(for: molecule).contains(editor.pointer) {
                return molecule.id
            }
        }
        return nil
    }

    private func legacyHit(_ hit: EditorHit) -> HitTarget {
        switch hit {
        case .atom(let atom): return .atom(atom)
        case .bond(let bond): return .bond(bond)
        case .reactionHandle(let molecule): return .reactionHandle(molecule)
        case .reactionArrow(let arrow): return .reactionArrow(arrow)
        default: return .empty
        }
    }

    private func trimFor(_ layout: LabelLayout?) -> Double {
        guard let layout, !layout.groups.isEmpty else { return 0 }
        let group = layout.groups[min(layout.anchor, layout.groups.count - 1)]
        let width = (group.text as NSString).size(withAttributes: [.font: Theme.font(size: 13)]).width
        return max(9, Double(width) / 2 + 3.5)
    }

    private func drawPreviewStereo(_ a: Point2D, _ b: Point2D, _ stereo: BondStereo) {
        let length = (b - a).length
        guard length > 1e-9 else { return }
        let normal = Point2D(x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
        let width = 3.4
        if stereo == .wedge {
            let path = NSBezierPath()
            path.move(to: point(a))
            path.line(to: point(b + normal * width))
            path.line(to: point(b - normal * width))
            path.close()
            Theme.cobalt.setFill()
            path.fill()
            return
        }
        let count = max(4, Int((length / 4.2).rounded()))
        for index in 1...count {
            let t = Double(index) / Double(count)
            let half = 0.6 + (width - 0.6) * t
            let center = a + (b - a) * t
            strokeLine(
                center + normal * half,
                center - normal * half,
                color: Theme.cobalt,
                width: 1.1 / Double(zoom)
            )
        }
    }

    private func strokeLine(_ a: Point2D, _ b: Point2D, color: NSColor, width: Double) {
        let path = NSBezierPath()
        path.move(to: point(a))
        path.line(to: point(b))
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }

    private func drawText(
        _ text: String,
        at position: Point2D,
        size: CGFloat,
        color: NSColor,
        centered: Bool
    ) {
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: Theme.font(size: size), .foregroundColor: color]
        )
        let textSize = attributed.size()
        let origin = centered
            ? NSPoint(x: position.x - textSize.width / 2, y: position.y - textSize.height / 2)
            : NSPoint(x: position.x, y: position.y - textSize.height / 2)
        attributed.draw(at: origin)
    }

    private func point(_ value: Point2D) -> NSPoint {
        NSPoint(x: value.x, y: value.y)
    }
}
