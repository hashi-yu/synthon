import Foundation

/// Shared ACS Document 1996 bond geometry used by the on-screen renderer and the SVG exporter.
public enum ACSGeometry {
    public static let doubleBondOffset: Double = 4.8
    public static let doubleBondTrim: Double = 3
    public static let wedgeWidth: Double = 9
    public static let dashCount = 6
    public static let dashBaseWidth: Double = 0.7
    public static let dashGrowth: Double = 2.6
    public static let dashLineWidth: Double = 1.2
    public static let arrowHeadLength: Double = 11
    public static let arrowHeadWidth: Double = 5

    /// Both the primary line and the offset companion line for a double bond.
    public static func doubleBondLines(for bond: Bond, in molecule: Molecule) -> [(Point2D, Point2D)] {
        guard let a = molecule.worldPosition(of: bond.a),
              let b = molecule.worldPosition(of: bond.b) else { return [] }
        let normal = molecule.inwardNormal(for: bond.id)
        let direction = (b - a).normalized()
        let start = a + normal * doubleBondOffset + direction * doubleBondTrim
        let end = b + normal * doubleBondOffset - direction * doubleBondTrim
        return [(a, b), (start, end)]
    }

    public static func tripleBondLines(for bond: Bond, in molecule: Molecule) -> [(Point2D, Point2D)] {
        guard let a = molecule.worldPosition(of: bond.a),
              let b = molecule.worldPosition(of: bond.b) else { return [] }
        let normal = molecule.inwardNormal(for: bond.id)
        return [
            (a, b),
            (a + normal * doubleBondOffset, b + normal * doubleBondOffset),
            (a - normal * doubleBondOffset, b - normal * doubleBondOffset)
        ]
    }

    /// A wedge with its narrow tip on the higher-degree (chiral) endpoint and its wide end on the substituent.
    public static func wedgePolygon(for bond: Bond, in molecule: Molecule, width: Double = wedgeWidth) -> [Point2D] {
        guard let endpoints = stereoEndpoints(for: bond, in: molecule) else { return [] }
        let direction = (endpoints.wide - endpoints.narrow).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)
        return [
            endpoints.narrow,
            endpoints.wide + normal * (width / 2),
            endpoints.wide - normal * (width / 2)
        ]
    }

    /// Dashes that widen from the chiral endpoint toward the substituent.
    public static func dashSegments(
        for bond: Bond,
        in molecule: Molecule,
        count: Int = dashCount
    ) -> [(start: Point2D, end: Point2D, width: Double)] {
        guard let endpoints = stereoEndpoints(for: bond, in: molecule) else { return [] }
        let direction = (endpoints.wide - endpoints.narrow).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)
        let length = endpoints.narrow.distance(to: endpoints.wide)
        return (0..<count).map { index in
            let t = (Double(index) + 0.5) / Double(count)
            let center = endpoints.narrow + direction * (length * t)
            let halfWidth = dashBaseWidth + dashGrowth * t
            return (
                center + normal * halfWidth,
                center - normal * halfWidth,
                dashLineWidth
            )
        }
    }

    public static func arrowHead(start: Point2D, end: Point2D) -> [Point2D] {
        let direction = (end - start).normalized()
        let normal = Point2D(x: -direction.y, y: direction.x)
        let back = end - direction * arrowHeadLength
        return [end, back + normal * arrowHeadWidth, back - normal * arrowHeadWidth]
    }

    /// Orders stereo bond endpoints so the narrow end sits on the higher-degree atom.
    public static func stereoEndpoints(
        for bond: Bond,
        in molecule: Molecule
    ) -> (narrow: Point2D, wide: Point2D)? {
        guard let a = molecule.worldPosition(of: bond.a),
              let b = molecule.worldPosition(of: bond.b) else { return nil }
        if molecule.degree(of: bond.a) >= molecule.degree(of: bond.b) {
            return (a, b)
        }
        return (b, a)
    }
}
