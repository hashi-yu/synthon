import Foundation

public struct SVGExporter {
    public static let bondLength: Double = 36
    public static let strokeWidth: Double = 1.6
    public static let doubleBondOffset: Double = 4.8
    public static let labelFontSize: Double = 13
    public static let labelFontFamily = "Helvetica Neue"
    public static let ink = "#0F172A"

    public static func svg(
        for document: Document,
        layout: SchemeLayout? = nil,
        padding: Double = 40
    ) -> String {
        let resolved = layout ?? SchemeAutoLayout.layout(document).layout
        var bounds = resolved.totalBounds
        if bounds.width < 1 || bounds.height < 1 {
            bounds = BoundingBox(minX: 0, minY: 0, maxX: 400, maxY: 300)
        }
        let offset = Point2D(x: padding - bounds.minX, y: padding - bounds.minY)
        let width = bounds.width + padding * 2
        let height = bounds.height + padding * 2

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

    public static func data(for document: Document, layout: SchemeLayout? = nil) -> Data {
        Data(svg(for: document, layout: layout).utf8)
    }

    public static func doubleBondLines(for bond: Bond, in molecule: Molecule) -> [(Point2D, Point2D)] {
        guard let a = molecule.worldPosition(of: bond.a),
              let b = molecule.worldPosition(of: bond.b) else { return [] }
        let normal = molecule.inwardNormal(for: bond.id)
        let direction = (b - a).normalized()
        let trim = 3.0
        let start = a + normal * doubleBondOffset + direction * trim
        let end = b + normal * doubleBondOffset - direction * trim
        return [(a, b), (start, end)]
    }

    public static func wedgePolygon(
        for bond: Bond,
        in molecule: Molecule,
        width: Double = 9
    ) -> [Point2D] {
        guard let a = molecule.worldPosition(of: bond.a),
              let b = molecule.worldPosition(of: bond.b) else { return [] }
        let direction = (b - a).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)
        return [a, b + normal * (width / 2), b - normal * (width / 2)]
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
                let polygon = wedgePolygon(for: bond, in: molecule).map { $0 + offset }
                elements.append(polygonElement(polygon, fill: ink))
            case .dash:
                elements.append(contentsOf: dashElements(from: a, to: b, offset: offset))
            case .none:
                switch bond.order {
                case .single:
                    elements.append(lineElement(start, end))
                case .double:
                    for (first, second) in doubleBondLines(for: bond, in: molecule) {
                        elements.append(lineElement(first + offset, second + offset))
                    }
                case .triple:
                    let normal = molecule.inwardNormal(for: bond.id)
                    elements.append(lineElement(start, end))
                    elements.append(lineElement(start + normal * doubleBondOffset, end + normal * doubleBondOffset))
                    elements.append(lineElement(start - normal * doubleBondOffset, end - normal * doubleBondOffset))
                }
            }
        }
        return elements
    }

    private static func dashElements(from a: Point2D, to b: Point2D, offset: Point2D) -> [String] {
        let direction = (b - a).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)
        let length = a.distance(to: b)
        var elements: [String] = []
        let count = 6
        for index in 0..<count {
            let t = (Double(index) + 0.5) / Double(count)
            let center = a + direction * (length * t)
            let halfWidth = 0.7 + 2.6 * t
            elements.append(lineElement(
                center + normal * halfWidth + offset,
                center - normal * halfWidth + offset,
                width: 1.2
            ))
        }
        return elements
    }

    private static func labelElements(for molecule: Molecule, offset: Point2D) -> [String] {
        var elements: [String] = []
        for atom in molecule.atoms {
            var label = molecule.displayLabel(for: atom.id)
            if label.isEmpty { continue }
            let charge = molecule.chargeLabel(for: atom.id)
            if !charge.isEmpty { label += charge }
            let point = molecule.worldPosition(of: atom) + offset
            let width = max(10, Double(label.count) * 7.4)
            elements.append("<rect x=\"\(format(point.x - width / 2))\" y=\"\(format(point.y - 8))\" width=\"\(format(width))\" height=\"16\" fill=\"#FFFFFF\"/>")
            elements.append(textElement(
                label,
                at: Point2D(x: point.x, y: point.y + 4.5),
                size: labelFontSize,
                anchor: "middle"
            ))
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
            let direction = (end - start).normalized()
            let normal = Point2D(x: -direction.y, y: direction.x)
            let tip = end
            let back = end - direction * 11
            let head = [tip, back + normal * 5, back - normal * 5]
            elements.append(lineElement(start, end))
            elements.append(polygonElement(head, fill: ink))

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
                at: Point2D(x: box.minX + offset.x, y: box.minY + offset.y - 8),
                size: 11,
                anchor: "start",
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
        weight: String = "400"
    ) -> String {
        "<text x=\"\(format(point.x))\" y=\"\(format(point.y))\" font-family=\"\(labelFontFamily)\" font-size=\"\(format(size))\" font-weight=\"\(weight)\" text-anchor=\"\(anchor)\" dominant-baseline=\"middle\" fill=\"\(ink)\">\(escape(text))</text>"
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
