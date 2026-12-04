import AppKit
import SynthonCore

struct RenderOptions {
    var showDiff = false
    var hovered: HitTarget = .empty
    var hoveredMolecule: MoleculeID?
    var showHandles = true
    var labelBackground: NSColor = Theme.paper
    var suppressedLabels: Set<AtomID> = []
}

enum SchemeRenderer {
    static let bondWidth = CGFloat(SVGExporter.strokeWidth)
    static let labelSize = CGFloat(SVGExporter.labelFontSize)

    private struct SchemeDiffHighlight {
        var atoms: Set<LineageID> = []
        var bonds: Set<LineageID> = []
        var arrows: Set<ReactionID> = []
        var molecules: Set<MoleculeID> = []

        var isEmpty: Bool { atoms.isEmpty && bonds.isEmpty }
    }

    static func draw(document: Document, layout: SchemeLayout, options: RenderOptions) {
        let highlight = options.showDiff ? diffHighlight(document) : SchemeDiffHighlight()

        if options.showDiff {
            drawDiffHalos(document: document, highlight: highlight)
        }

        for molecule in document.molecules {
            drawBonds(in: molecule, hovered: options.hovered)
        }
        for molecule in document.molecules {
            drawLabels(in: molecule, options: options, highlight: highlight)
        }
        drawCompoundNumbers(document: document, layout: layout)
        drawArrows(document: document, layout: layout, options: options, highlight: highlight)
        if options.showHandles {
            drawHandles(document: document, options: options)
        }
    }

    private static func diffHighlight(_ document: Document) -> SchemeDiffHighlight {
        var result = SchemeDiffHighlight()
        for arrow in document.arrows {
            guard let source = document.molecule(arrow.source),
                  let product = document.molecule(arrow.product) else { continue }
            let diff = ReactionDiff.compare(source: source, product: product)
            guard !diff.isEmpty else { continue }
            result.arrows.insert(arrow.id)
            result.molecules.insert(product.id)
            result.atoms.formUnion(diff.added)
            result.atoms.formUnion(diff.changed)
            result.bonds.formUnion(diff.addedBonds)
            result.bonds.formUnion(diff.changedBonds)
        }
        return result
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
                let points = ACSGeometry.wedgePolygon(for: bond, in: molecule)
                guard points.count == 3 else { continue }
                let polygon = NSBezierPath()
                polygon.move(to: point(points[0]))
                polygon.line(to: point(points[1]))
                polygon.line(to: point(points[2]))
                polygon.close()
                Theme.ink.setFill()
                polygon.fill()

            case .dash:
                for segment in ACSGeometry.dashSegments(for: bond, in: molecule) {
                    stroke(
                        linePath(segment.start, segment.end),
                        color: Theme.ink,
                        width: CGFloat(segment.width)
                    )
                }

            case .none:
                switch bond.order {
                case .single:
                    stroke(linePath(a, b), color: Theme.ink, width: bondWidth)
                case .double:
                    for (first, second) in ACSGeometry.doubleBondLines(for: bond, in: molecule) {
                        stroke(linePath(first, second), color: Theme.ink, width: bondWidth)
                    }
                case .triple:
                    for (first, second) in ACSGeometry.tripleBondLines(for: bond, in: molecule) {
                        stroke(linePath(first, second), color: Theme.ink, width: bondWidth)
                    }
                }
            }
        }
    }

    private static func drawLabels(
        in molecule: Molecule,
        options: RenderOptions,
        highlight: SchemeDiffHighlight
    ) {
        for atom in molecule.atoms {
            if options.suppressedLabels.contains(atom.id) { continue }
            let point = molecule.worldPosition(of: atom)
            if options.hovered.atomID == atom.id {
                let halo = NSBezierPath(ovalIn: NSRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18))
                Theme.cobalt.withAlphaComponent(0.16).setFill()
                halo.fill()
            }
            if highlight.molecules.contains(molecule.id), highlight.atoms.contains(atom.lineage) {
                let halo = NSBezierPath(ovalIn: NSRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20))
                Theme.emerald.withAlphaComponent(0.16).setFill()
                halo.fill()
                Theme.emerald.withAlphaComponent(0.45).setStroke()
                halo.lineWidth = 1
                halo.stroke()
            }

            guard var layout = molecule.labelLayout(for: atom.id) else { continue }
            let charge = molecule.chargeLabel(for: atom.id)
            if !charge.isEmpty {
                layout.groups.append(LabelGroup(text: charge))
            }
            drawGroups(
                layout,
                at: point,
                color: layout.isOverValent ? Theme.crimson : Theme.ink,
                underline: false,
                background: options.labelBackground
            )
        }
    }

    /// Lays out a token label around its anchor group. Groups before the anchor
    /// sit to the left, groups after it to the right, and digits become
    /// subscripts.
    static func drawGroups(
        _ layout: LabelLayout,
        at point: Point2D,
        color: NSColor,
        underline: Bool,
        background: NSColor? = nil
    ) {
        guard !layout.groups.isEmpty else { return }
        let mainFont = Theme.font(size: labelSize)
        let subFont = Theme.font(size: labelSize * 0.72)
        let metrics: [(main: CGFloat, sub: CGFloat)] = layout.groups.map { group in
            let main = (group.text as NSString).size(withAttributes: [.font: mainFont]).width
            let sub = group.sub.isEmpty
                ? 0
                : (group.sub as NSString).size(withAttributes: [.font: subFont]).width
            return (main, sub)
        }
        let anchor = min(max(layout.anchor, 0), layout.groups.count - 1)
        var x = CGFloat(point.x) - metrics[anchor].main / 2
        for index in 0..<anchor {
            x -= metrics[index].main + metrics[index].sub
        }
        let startX = x

        if let background {
            let total = metrics.reduce(CGFloat(0)) { $0 + $1.main + $1.sub }
            let rect = NSRect(x: startX - 2, y: point.y - 9, width: total + 4, height: 18)
            background.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
        }

        for (index, group) in layout.groups.enumerated() {
            let mainAttributes: [NSAttributedString.Key: Any] = [
                .font: mainFont,
                .foregroundColor: color
            ]
            let mainString = NSAttributedString(string: group.text, attributes: mainAttributes)
            let mainSize = mainString.size()
            mainString.draw(at: NSPoint(
                x: x,
                y: point.y - mainSize.height / 2 + 0.5
            ))
            x += metrics[index].main
            if !group.sub.isEmpty {
                let subString = NSAttributedString(
                    string: group.sub,
                    attributes: [.font: subFont, .foregroundColor: color]
                )
                let subSize = subString.size()
                subString.draw(at: NSPoint(
                    x: x,
                    y: point.y + 4.5 - subSize.height / 2
                ))
                x += metrics[index].sub
            }
        }

        if underline {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: startX, y: point.y + 10))
            path.line(to: NSPoint(x: x, y: point.y + 10))
            path.lineWidth = 1.2
            color.setStroke()
            path.stroke()
        }
    }

    private static func drawCompoundNumbers(document: Document, layout: SchemeLayout) {
        for molecule in document.molecules {
            guard let number = layout.compoundNumbers[molecule.id],
                  let box = layout.moleculeBounds[molecule.id],
                  !molecule.atoms.isEmpty else { continue }
            drawText(
                "\(number)",
                centeredAt: Point2D(x: box.midX, y: box.maxY + 18),
                size: 11,
                color: Theme.slate
            )
        }
    }

    private static func drawArrows(
        document: Document,
        layout: SchemeLayout,
        options: RenderOptions,
        highlight: SchemeDiffHighlight
    ) {
        for arrow in document.arrows {
            guard let geometry = layout.arrows[arrow.id] else { continue }
            let hovered = options.hovered == .reactionArrow(arrow.id)
            let changed = options.showDiff && highlight.arrows.contains(arrow.id)
            let color = hovered ? Theme.cobalt : (changed ? Theme.emerald : Theme.ink)

            stroke(
                linePath(geometry.start, geometry.end),
                color: color,
                width: hovered ? 2.2 : bondWidth
            )

            let headPoints = ACSGeometry.arrowHead(start: geometry.start, end: geometry.end)
            guard headPoints.count == 3 else { continue }
            let head = NSBezierPath()
            head.move(to: point(headPoints[0]))
            head.line(to: point(headPoints[1]))
            head.line(to: point(headPoints[2]))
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
        guard let hoveredID = options.hoveredMolecule else { return }
        for molecule in document.molecules where molecule.id == hoveredID && !molecule.atoms.isEmpty {
            let frame = DocumentEngine.reactionHandleFrame(for: molecule)
            let rect = NSRect(
                x: frame.minX,
                y: frame.minY,
                width: frame.width,
                height: frame.height
            )
            let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            Theme.cobalt.withAlphaComponent(0.14).setFill()
            path.fill()
            Theme.cobalt.withAlphaComponent(0.65).setStroke()
            path.lineWidth = 1
            path.stroke()

            let label = NSAttributedString(
                string: "→",
                attributes: [
                    .font: Theme.font(size: 13, weight: .medium),
                    .foregroundColor: Theme.cobalt
                ]
            )
            let size = label.size()
            label.draw(at: NSPoint(
                x: rect.midX - size.width / 2,
                y: rect.midY - size.height / 2
            ))
        }
    }

    private static func drawDiffHalos(
        document: Document,
        highlight: SchemeDiffHighlight
    ) {
        guard !highlight.isEmpty else { return }
        for molecule in document.molecules where highlight.molecules.contains(molecule.id) {
            for bond in molecule.bonds {
                let bondChanged = highlight.bonds.contains(bond.lineage)
                let firstChanged = molecule.atom(bond.a).map { highlight.atoms.contains($0.lineage) } ?? false
                let secondChanged = molecule.atom(bond.b).map { highlight.atoms.contains($0.lineage) } ?? false
                guard bondChanged || (firstChanged && secondChanged),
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
