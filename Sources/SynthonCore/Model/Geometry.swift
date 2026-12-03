import Foundation

public struct Point2D: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Point2D(x: 0, y: 0)

    public var length: Double { (x * x + y * y).squareRoot() }
    public var lengthSquared: Double { x * x + y * y }
    public var angle: Double { atan2(y, x) }

    public func distance(to other: Point2D) -> Double {
        (self - other).length
    }

    public func normalized() -> Point2D {
        let magnitude = length
        guard magnitude > 1e-12 else { return .zero }
        return self / magnitude
    }

    public func dot(_ other: Point2D) -> Double { x * other.x + y * other.y }

    public func cross(_ other: Point2D) -> Double { x * other.y - y * other.x }

    public func rotated(by radians: Double) -> Point2D {
        let c = cos(radians)
        let s = sin(radians)
        return Point2D(x: x * c - y * s, y: x * s + y * c)
    }

    public func projected(onto direction: Point2D) -> Point2D {
        let unit = direction.normalized()
        return unit * dot(unit)
    }

    public static func midpoint(_ a: Point2D, _ b: Point2D) -> Point2D {
        Point2D(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    public static func centroid(of points: [Point2D]) -> Point2D {
        guard !points.isEmpty else { return .zero }
        let total = points.reduce(Point2D.zero, +)
        return total / Double(points.count)
    }

    public static func + (lhs: Point2D, rhs: Point2D) -> Point2D {
        Point2D(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    public static func - (lhs: Point2D, rhs: Point2D) -> Point2D {
        Point2D(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    public static prefix func - (value: Point2D) -> Point2D {
        Point2D(x: -value.x, y: -value.y)
    }

    public static func * (lhs: Point2D, rhs: Double) -> Point2D {
        Point2D(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    public static func * (lhs: Double, rhs: Point2D) -> Point2D { rhs * lhs }

    public static func / (lhs: Point2D, rhs: Double) -> Point2D {
        Point2D(x: lhs.x / rhs, y: lhs.y / rhs)
    }

    public static func += (lhs: inout Point2D, rhs: Point2D) { lhs = lhs + rhs }
    public static func -= (lhs: inout Point2D, rhs: Point2D) { lhs = lhs - rhs }

    public static func segmentIntersection(
        _ a1: Point2D, _ a2: Point2D,
        _ b1: Point2D, _ b2: Point2D
    ) -> Point2D? {
        let r = a2 - a1
        let s = b2 - b1
        let denominator = r.cross(s)
        guard abs(denominator) > 1e-9 else { return nil }
        let t = (b1 - a1).cross(s) / denominator
        let u = (b1 - a1).cross(r) / denominator
        guard t >= 0, t <= 1, u >= 0, u <= 1 else { return nil }
        return a1 + r * t
    }

    public static func pointToSegmentDistance(
        _ point: Point2D, _ a: Point2D, _ b: Point2D
    ) -> Double {
        let ab = b - a
        let lengthSquared = ab.lengthSquared
        guard lengthSquared > 1e-12 else { return point.distance(to: a) }
        let t = max(0, min(1, (point - a).dot(ab) / lengthSquared))
        return point.distance(to: a + ab * t)
    }

    public static func pointInPolygon(_ point: Point2D, _ polygon: [Point2D]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > point.y) != (b.y > point.y) {
                let x = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    public static func angleBetween(_ a: Point2D, _ b: Point2D) -> Double {
        let denominator = a.length * b.length
        guard denominator > 1e-12 else { return 0 }
        return acos(max(-1, min(1, a.dot(b) / denominator)))
    }
}

public struct BoundingBox: Hashable, Codable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    public init(points: [Point2D]) {
        guard let first = points.first else {
            self.init(minX: 0, minY: 0, maxX: 0, maxY: 0)
            return
        }
        var minX = first.x
        var minY = first.y
        var maxX = first.x
        var maxY = first.y
        for point in points.dropFirst() {
            minX = Swift.min(minX, point.x)
            minY = Swift.min(minY, point.y)
            maxX = Swift.max(maxX, point.x)
            maxY = Swift.max(maxY, point.y)
        }
        self.init(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var midX: Double { (minX + maxX) / 2 }
    public var midY: Double { (minY + maxY) / 2 }
    public var center: Point2D { Point2D(x: midX, y: midY) }
    public var isEmpty: Bool { width == 0 && height == 0 }

    public var corners: [Point2D] {
        [
            Point2D(x: minX, y: minY),
            Point2D(x: maxX, y: minY),
            Point2D(x: maxX, y: maxY),
            Point2D(x: minX, y: maxY)
        ]
    }

    public func expanded(by amount: Double) -> BoundingBox {
        BoundingBox(minX: minX - amount, minY: minY - amount, maxX: maxX + amount, maxY: maxY + amount)
    }

    public func inset(by amount: Double) -> BoundingBox {
        expanded(by: -amount)
    }

    public func union(_ other: BoundingBox) -> BoundingBox {
        BoundingBox(
            minX: Swift.min(minX, other.minX),
            minY: Swift.min(minY, other.minY),
            maxX: Swift.max(maxX, other.maxX),
            maxY: Swift.max(maxY, other.maxY)
        )
    }

    public func contains(_ point: Point2D) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func translated(by delta: Point2D) -> BoundingBox {
        BoundingBox(minX: minX + delta.x, minY: minY + delta.y, maxX: maxX + delta.x, maxY: maxY + delta.y)
    }
}
