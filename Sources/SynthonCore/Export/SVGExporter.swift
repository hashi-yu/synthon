import Foundation

public struct SVGExporter {
    public static let strokeWidth: Double = 1.6
    public static let labelFontSize: Double = 13
    public static let labelFontFamily = "Helvetica Neue"
    public static let ink = "#0F172A"
    public static let invalid = "#DC2626"

    public static func svg(
        for document: Document,
        layout: SchemeLayout? = nil,
        padding: Double = 40
    ) -> String {
        let resolved = layout ?? SchemeAutoLayout.layout(document).layout
        var bounds = resolved.totalBounds
        let hasContent = !document.molecules.isEmpty || !document.arrows.isEmpty
        if !hasContent || !bounds.isFinite {
            bounds = BoundingBox(minX: 0, minY: 0, maxX: 400, maxY: 300)
        }
        // Padding alone centres a degenerate axis-aligned drawing: a vertical
        // chain has zero width and receives one padding on each side.
        let offset = Point2D(x: padding - bounds.minX, y: padding - bounds.minY)
        let width = max(1, bounds.width + padding * 2)
        let height = max(1, bounds.height + padding * 2)

        var body: [String] = []
        body.append("<rect x=\"0\" y=\"0\" width=\"\(format(width))\" height=\"\(format(height))\" fill=\"#FFFFFF\"/>")

        for molecule in document.molecules {
            body.append(contentsOf: bondElements(for: molecule, offset: offset))
            body.append(contentsOf: labelElements(for: molecule, offset: offset))
        }

        body.append(contentsOf: arrowElements(document: document, layout: resolved, offset: offset))
        body.append(contentsOf: compoundNumberElements(document: document, layout: resolved, offset: offset))

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(format(width))" height="\(format(height))" viewBox="0 0 \(format(width)) \(format(height))">
        <title>Synthon</title>
        <metadata>Synthon - ACS Document 1996 structure export</metadata>
        \(body.joined(separator: "\n"))
        </svg>
        """
    }

    private static func bondElements(for molecule: Molecule, offset: Point2D) -> [String] {
        var elements: [String] = []
        for bond in molecule.bonds {
            guard let a = molecule.worldPosition(of: bond.a),
                  let b = molecule.worldPosition(of: bond.b) else { continue }
            let start = a + offset
            let end = b + offset

            switch bond.stereo {
            case .wedge:
                let polygon = ACSGeometry.wedgePolygon(for: bond, in: molecule).map { $0 + offset }
                elements.append(polygonElement(polygon, fill: ink))
            case .dash:
                for segment in ACSGeometry.dashSegments(for: bond, in: molecule) {
                    elements.append(lineElement(
                        segment.start + offset,
                        segment.end + offset,
                        width: segment.width
                    ))
                }
            case .none:
                switch bond.order {
                case .single:
                    elements.append(lineElement(start, end))
                case .double:
                    for (first, second) in ACSGeometry.doubleBondLines(for: bond, in: molecule) {
                        elements.append(lineElement(first + offset, second + offset))
                    }
                case .triple:
                    for (first, second) in ACSGeometry.tripleBondLines(for: bond, in: molecule) {
                        elements.append(lineElement(first + offset, second + offset))
                    }
                }
            }
        }
        return elements
    }

    private static func labelElements(for molecule: Molecule, offset: Point2D) -> [String] {
        var elements: [String] = []
        for atom in molecule.atoms {
            guard var layout = molecule.labelLayout(for: atom.id) else { continue }
            let charge = molecule.chargeLabel(for: atom.id)
            if !charge.isEmpty { layout.groups.append(LabelGroup(text: charge)) }
            guard !layout.groups.isEmpty else { continue }
            let point = molecule.worldPosition(of: atom) + offset
            let mainWidths = layout.groups.map { max(7.4, Double($0.text.count) * 7.4) }
            let subWidths = layout.groups.map { Double($0.sub.count) * 5.3 }
            let anchor = min(max(layout.anchor, 0), layout.groups.count - 1)
            var x = point.x - mainWidths[anchor] / 2
            for index in 0..<anchor {
                x -= mainWidths[index] + subWidths[index]
            }
            let startX = x
            let total = zip(mainWidths, subWidths).reduce(0.0) { $0 + $1.0 + $1.1 }
            elements.append("<rect x=\"\(format(startX - 2))\" y=\"\(format(point.y - 8))\" width=\"\(format(total + 4))\" height=\"16\" fill=\"#FFFFFF\"/>")

            let color = layout.isOverValent ? invalid : ink
            for (index, group) in layout.groups.enumerated() {
                elements.append(textElement(
                    group.text,
                    at: Point2D(x: x, y: point.y + 4.5),
                    size: labelFontSize,
                    anchor: "start",
                    fill: color
                ))
                x += mainWidths[index]
                if !group.sub.isEmpty {
                    elements.append(textElement(
                        group.sub,
                        at: Point2D(x: x, y: point.y + 8.5),
                        size: labelFontSize * 0.72,
                        anchor: "start",
                        fill: color
                    ))
                    x += subWidths[index]
                }
            }
        }
        return elements
    }

    private static func arrowElements(
        document: Document,
        layout: SchemeLayout,
        offset: Point2D
    ) -> [String] {
        var elements: [String] = []
        for arrow in document.arrows {
            guard let geometry = layout.arrows[arrow.id] else { continue }
            let start = geometry.start + offset
            let end = geometry.end + offset
            elements.append(lineElement(start, end))
            elements.append(polygonElement(
                ACSGeometry.arrowHead(start: start, end: end),
                fill: ink
            ))

            let midpoint = Point2D.midpoint(start, end)
            if !arrow.reagentTop.isEmpty {
                elements.append(textElement(
                    arrow.reagentTop,
                    at: Point2D(x: midpoint.x, y: midpoint.y - 13),
                    size: labelFontSize,
                    anchor: "middle"
                ))
            }
            if !arrow.reagentBottom.isEmpty {
                elements.append(textElement(
                    arrow.reagentBottom,
                    at: Point2D(x: midpoint.x, y: midpoint.y + 25),
                    size: labelFontSize,
                    anchor: "middle"
                ))
            }
        }
        return elements
    }

    private static func compoundNumberElements(
        document: Document,
        layout: SchemeLayout,
        offset: Point2D
    ) -> [String] {
        document.molecules.compactMap { molecule in
            guard let number = layout.compoundNumbers[molecule.id],
                  let box = layout.moleculeBounds[molecule.id],
                  !molecule.atoms.isEmpty else { return nil }
            return textElement(
                "\(number)",
                at: Point2D(x: box.midX + offset.x, y: box.maxY + offset.y + 18),
                size: 11,
                anchor: "middle",
                weight: "700"
            )
        }
    }

    private static func lineElement(
        _ start: Point2D,
        _ end: Point2D,
        width: Double = strokeWidth
    ) -> String {
        "<line x1=\"\(format(start.x))\" y1=\"\(format(start.y))\" x2=\"\(format(end.x))\" y2=\"\(format(end.y))\" stroke=\"\(ink)\" stroke-width=\"\(format(width))\" stroke-linecap=\"round\"/>"
    }

    private static func polygonElement(_ points: [Point2D], fill: String) -> String {
        let value = points.map { "\(format($0.x)),\(format($0.y))" }.joined(separator: " ")
        return "<polygon points=\"\(value)\" fill=\"\(fill)\"/>"
    }

    private static func textElement(
        _ text: String,
        at point: Point2D,
        size: Double,
        anchor: String,
        weight: String = "400",
        fill: String = ink
    ) -> String {
        "<text x=\"\(format(point.x))\" y=\"\(format(point.y))\" font-family=\"\(labelFontFamily)\" font-size=\"\(format(size))\" font-weight=\"\(weight)\" text-anchor=\"\(anchor)\" dominant-baseline=\"middle\" fill=\"\(fill)\">\(escape(text))</text>"
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func format(_ value: Double) -> String {
        let safe = abs(value) < 0.0005 ? 0 : value
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), safe)
    }
}
