import Foundation

public struct RingGeometry {
    public static func radius(for size: Int, bondLength: Double = DocumentEngine.bondLength) -> Double {
        let sides = max(3, size)
        return bondLength / (2 * sin(Double.pi / Double(sides)))
    }

    public static func standalonePolygon(
        center: Point2D,
        size: Int,
        bondLength: Double = DocumentEngine.bondLength
    ) -> [Point2D] {
        let sides = max(3, size)
        let radius = radius(for: sides, bondLength: bondLength)
        let startAngle = -Double.pi / 2
        return (0..<sides).map { index in
            let angle = startAngle + 2 * Double.pi * Double(index) / Double(sides)
            return center + Point2D(x: cos(angle), y: sin(angle)) * radius
        }
    }

    public static func fusedPolygon(
        a: Point2D,
        b: Point2D,
        size: Int,
        outward: Point2D
    ) -> [Point2D] {
        let sides = max(3, size)
        let edge = b - a
        let length = edge.length
        guard length > 1e-9 else { return [a, b] }
        let turn = 2 * Double.pi / Double(sides)

        func walk(sign: Double) -> [Point2D] {
            var vertices = [a, b]
            var direction = edge.normalized()
            var current = b
            for _ in 0..<(sides - 2) {
                direction = direction.rotated(by: turn * sign)
                current = current + direction * length
                vertices.append(current)
            }
            return vertices
        }

        let forward = walk(sign: 1)
        let backward = walk(sign: -1)
        let midpoint = Point2D.midpoint(a, b)
        let candidate = Point2D.centroid(of: forward) - midpoint
        let other = Point2D.centroid(of: backward) - midpoint
        return candidate.dot(outward) >= other.dot(outward) ? forward : backward
    }

    public static func attachedPolygon(
        anchor: Point2D,
        direction: Point2D,
        size: Int,
        bondLength: Double = DocumentEngine.bondLength
    ) -> [Point2D] {
        let sides = max(3, size)
        let unit = direction.normalized() == .zero ? Point2D(x: 1, y: 0) : direction.normalized()
        let radius = radius(for: sides, bondLength: bondLength)
        let center = anchor + unit * (bondLength + radius)
        let baseAngle = (-unit).angle
        return (0..<sides).map { index in
            let angle = baseAngle + 2 * Double.pi * Double(index) / Double(sides)
            return center + Point2D(x: cos(angle), y: sin(angle)) * radius
        }
    }
}
