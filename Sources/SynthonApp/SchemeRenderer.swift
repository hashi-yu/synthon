import AppKit
import SynthonCore

struct RenderOptions {
    var showDiff = false
    var hovered: HitTarget = .empty
    var hoveredMolecule: MoleculeID?
    var showHandles = true
    var labelBackground: NSColor = Theme.paper
}

enum SchemeRenderer {
    static let bondWidth = CGFloat(SVGExporter.strokeWidth)
    static let doubleOffset = CGFloat(SVGExporter.doubleBondOffset)
    static let labelSize = CGFloat(SVGExporter.labelFontSize)
    static let arrowWidth = CGFloat(SVGExporter.strokeWidth)

    static func draw(document: Document, layout: SchemeLayout, options: RenderOptions) {
        let affected = options.showDiff ? affectedLineages(document) : []

        if options.showDiff {
            drawDiffHalos(document: document, affected: affected)
        }

        for molecule in document.molecules {
            drawBonds(in: molecule, hovered: options.hovered)
        }
        for molecule in document.molecules {
            drawLabels(in: molecule, options: options, affected: affected)
        }
        drawCompoundNumbers(document: document, layout: layout)
        drawArrows(document: document, layout: layout, options: options)
        if options.showHandles {
            drawHandles(document: document, options: options)
        }
    }

    static func affectedLineages(_ document: Document) -> Set<LineageID> {
        var affected = Set<LineageID>()
        for arrow in document.arrows {
            guard let source = document.molecule(arrow.source),
                  let product = document.molecule(arrow.product) else { continue }
            let diff = ReactionDiff.compare(source: source, product: product)
            affected.formUnion(diff.changed)
            affected.formUnion(diff.added)
            affected.formUnion(diff.removed)
        }
        return affected
    }

    static func arrowDiffRenamed(_ arrow: ReactionArrow, in document: Document) -> Bool {
        guard let source = document.molecule(arrow.source),
              let product = document.molecule(arrow.product) else { return false }
        return !ReactionDiff.compare(source: source, product: product).isEmpty
    }

    private static func drawBonds(in molecule: Molecule, hovered: HitTarget) {
        for bond in molecule.bonds {
            guard let a = molecule.worldPosition(of: bond.a),
                  let b = molecule.worldPosition(of: bond.b) else { continue }
            let hoveredBond = hovered.bondID == bond.id
            if hoveredBond {
                let halo = linePath(a, b)
                Theme.cobalt.withAlphaComponent(0.18).setStroke()
                halo.lineWidth = 7
                halo.stroke()
            }

            switch bond.stereo {
            case .wedge:
                let polygon = NSBezierPath()
                let direction = (b - a).normalized()
                let normal = Point2D(x: -direction.y, y: direction.x)
                let first = b + normal * 4.5
                let second = b - normal * 4.5
                polygon.move(to: point(a))
                polygon.line(to: point(first))
                polygon.line(to: point(second))
                polygon.close()
                Theme.ink.setFill()
                polygon.fill()

            case .dash:
                let direction = (b - a).normalized()
                let normal = Point2D(x: -direction.y, y: direction.x)
                let length = a.distance(to: b)
                for index in 0..<6 {
                    let t = (CGFloat(index) + 0.5) / 6
                    let center = a + direction * (length * t)
                    let halfWidth = 0.7 + 2.6 * t
                    let path = linePath(center + normal * halfWidth, center - normal * halfWidth)
                    stroke(path, color: Theme.ink, width: 1.2)
                }

            case .none:
                switch bond.order {
                case .single:
                    stroke(linePath(a, b), color: Theme.ink, width: bondWidth)
                case .double:
                    stroke(linePath(a, b), color: Theme.ink, width: bondWidth)
                    let normal = molecule.inwardNormal(for: bond.id)
                    let direction = (b - a).normalized()
                    let start = a + normal * doubleOffset + direction * 3
                    let end = b + normal * doubleOffset - direction * 3
                    stroke(linePath(start, end), color: Theme.ink, width: bondWidth)
                case .triple:
                    let normal = molecule.inwardNormal(for: bond.id)
                    stroke(linePath(a, b), color: Theme.ink, width: bondWidth)
                    stroke(linePath(a + normal * doubleOffset, b + normal * doubleOffset), color: Theme.ink, width: bondWidth)
                    stroke(linePath(a - normal * doubleOffset, b - normal * doubleOffset), color: Theme.ink, width: bondWidth)
                }
            }
        }
    }

    private static func drawLabels(in molecule: Molecule, options: RenderOptions, affected: Set<LineageID>) {
        for atom in molecule.atoms {
            let point = molecule.worldPosition(of: atom)
            if options.hovered.atomID == atom.id {
                let halo = NSBezierPath(ovalIn: NSRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18))
                Theme.cobalt.withAlphaComponent(0.16).setFill()
                halo.fill()
            }
            if affected.contains(atom.lineage) {
                let halo = NSBezierPath(ovalIn: NSRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20))
                Theme.emerald.withAlphaComponent(0.16).setFill()
                halo.fill()
                Theme.emerald.withAlphaComponent(0.45).setStroke()
                halo.lineWidth = 1
                halo.stroke()
            }

            var label = molecule.displayLabel(for: atom.id)
            if label.isEmpty { continue }
            let charge = molecule.chargeLabel(for: atom.id)
            if !charge.isEmpty { label += charge }
            drawText(
                label,
                centeredAt: point,
                size: labelSize,
                color: Theme.ink,
                background: options.labelBackground
            )
        }
    }

    private static func drawCompoundNumbers(document: Document, layout: SchemeLayout) {
        for molecule in document.molecules {
            guard let number = layout.compoundNumbers[molecule.id],
                  let box = layout.moleculeBounds[molecule.id],
                  !molecule.atoms.isEmpty else { continue }
            let text = NSAttributedString(
                string: "\(number)",
                attributes: [
                    .font: Theme.boldFont(size: 11),
                    .foregroundColor: Theme.slate
                ]
            )
            text.draw(at: NSPoint(x: box.minX, y: box.minY - 18))
        }
    }

    private static func drawArrows(document: Document, layout: SchemeLayout, options: RenderOptions) {
        for arrow in document.arrows {
            guard let geometry = layout.arrows[arrow.id] else { continue }
            let hovered = options.hovered == .reactionArrow(arrow.id)
            let changed = options.showDiff && arrowDiffRenamed(arrow, in: document)
            let color = hovered ? Theme.cobalt : (changed ? Theme.emerald : Theme.ink)

            let path = linePath(geometry.start, geometry.end)
            stroke(path, color: color, width: hovered ? 2.2 : arrowWidth)

            let direction = geometry.direction
            let normal = Point2D(x: -direction.y, y: direction.x)
            let tip = geometry.end
            let back = geometry.end - direction * 11
            let head = NSBezierPath()
            head.move(to: point(tip))
            head.line(to: point(back + normal * 5))
            head.line(to: point(back - normal * 5))
            head.close()
            color.setFill()
            head.fill()

            let midpoint = geometry.midpoint
            if !arrow.reagentTop.isEmpty {
                drawText(
                    arrow.reagentTop,
                    centeredAt: Point2D(x: midpoint.x, y: midpoint.y - 13),
                    size: 13,
                    color: Theme.ink
                )
            }
            if !arrow.reagentBottom.isEmpty {
                drawText(
                    arrow.reagentBottom,
                    centeredAt: Point2D(x: midpoint.x, y: midpoint.y + 25),
                    size: 13,
                    color: Theme.ink
                )
            }
        }
    }

    private static func drawHandles(document: Document, options: RenderOptions) {
        for molecule in document.molecules where !molecule.atoms.isEmpty {
            let frame = DocumentEngine.reactionHandleFrame(for: molecule)
            let hovered = options.hoveredMolecule == molecule.id
            let rect = NSRect(
                x: frame.minX,
                y: frame.minY,
                width: frame.width,
                height: frame.height
            )
            let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            (hovered ? Theme.cobalt.withAlphaComponent(0.14) : Theme.ink.withAlphaComponent(0.04)).setFill()
            path.fill()
            (hovered ? Theme.cobalt.withAlphaComponent(0.65) : Theme.ink.withAlphaComponent(0.18)).setStroke()
            path.lineWidth = 1
            path.stroke()

            let label = NSAttributedString(
                string: "→",
                attributes: [
                    .font: Theme.font(size: 13, weight: .medium),
                    .foregroundColor: hovered ? Theme.cobalt : Theme.ink.withAlphaComponent(0.45)
                ]
            )
            let size = label.size()
            label.draw(at: NSPoint(
                x: rect.midX - size.width / 2,
                y: rect.midY - size.height / 2
            ))
        }
    }

    private static func drawDiffHalos(document: Document, affected: Set<LineageID>) {
        guard !affected.isEmpty else { return }
        for molecule in document.molecules {
            for bond in molecule.bonds {
                guard let first = molecule.atom(bond.a),
                      let second = molecule.atom(bond.b),
                      affected.contains(first.lineage),
                      affected.contains(second.lineage),
                      let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                stroke(linePath(a, b), color: Theme.emerald.withAlphaComponent(0.28), width: 5)
            }
        }
    }

    static func drawText(
        _ text: String,
        centeredAt point: Point2D,
        size: CGFloat,
        color: NSColor,
        background: NSColor? = nil
    ) {
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: Theme.font(size: size),
                .foregroundColor: color
            ]
        )
        let textSize = attributed.size()
        let rect = NSRect(
            x: point.x - textSize.width / 2,
            y: point.y - textSize.height / 2,
            width: textSize.width,
            height: textSize.height
        )
        if let background {
            let backgroundRect = rect.insetBy(dx: -2.5, dy: -1)
            let path = NSBezierPath(roundedRect: backgroundRect, xRadius: 3, yRadius: 3)
            background.setFill()
            path.fill()
        }
        attributed.draw(in: rect)
    }

    private static func linePath(_ start: Point2D, _ end: Point2D) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: point(start))
        path.line(to: point(end))
        path.lineCapStyle = .round
        return path
    }

    private static func stroke(_ path: NSBezierPath, color: NSColor, width: CGFloat) {
        color.setStroke()
        path.lineWidth = width
        path.stroke()
    }

    private static func point(_ value: Point2D) -> NSPoint {
        NSPoint(x: value.x, y: value.y)
    }
}
