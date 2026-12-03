import Foundation

public enum StrokeClassification: Hashable, Sendable {
    case loop(center: Point2D, radius: Double)
    case aromatize([AtomID])
    case cut([BondID])
    case trace(BondID)
    case chain([Point2D])
    case none
}

public struct StrokeClassifier {
    public static func classify(
        _ rawPoints: [Point2D],
        in document: Document,
        tolerance: Double = 8
    ) -> StrokeClassification {
        let points = compact(rawPoints)
        guard points.count >= 2 else { return .none }

        let pathLength = length(of: points)
        let chord = points[0].distance(to: points[points.count - 1])
        let straightness = pathLength / max(chord, 1)

        if let loop = detectLoop(points, pathLength: pathLength) {
            return .loop(center: loop.center, radius: loop.radius)
        }
        if let ring = detectAromatize(points, pathLength: pathLength, in: document) {
            return .aromatize(ring)
        }
        if let bonds = detectCut(
            points,
            in: document,
            pathLength: pathLength,
            straightness: straightness
        ) {
            return .cut(bonds)
        }
        if let bond = detectTrace(points, in: document, tolerance: tolerance) {
            return .trace(bond)
        }
        if pathLength > 16 {
            let chain = magnetize(points, in: document)
            if chain.count >= 2 { return .chain(chain) }
        }
        return .none
    }

    public static func magnetize(
        _ rawPoints: [Point2D],
        in document: Document,
        bondLength: Double = DocumentEngine.bondLength,
        snapRadius: Double = DocumentEngine.chainSnap
    ) -> [Point2D] {
        let simplified = simplify(compact(rawPoints), epsilon: 6)
        guard simplified.count >= 2 else { return [] }

        var result: [Point2D] = []
        let first = nearestAtom(to: simplified[0], in: document, within: snapRadius) ?? simplified[0]
        result.append(first)
        var current = first

        var previousDirection: Point2D?
        for rawPoint in simplified.dropFirst() {
            let delta = rawPoint - current
            guard delta.length >= 8 else { continue }

            let direction: Point2D
            if let previous = previousDirection {
                // Prefer a 120-degree interior angle (±60° turn) over a 90-degree turn.
                let candidates = [
                    previous,
                    previous.rotated(by: Double.pi / 3),
                    previous.rotated(by: -Double.pi / 3)
                ]
                direction = candidates.min {
                    Point2D.angleBetween($0, delta) < Point2D.angleBetween($1, delta)
                } ?? previous
            } else {
                let step = Double.pi / 6
                let snappedAngle = (delta.angle / step).rounded() * step
                direction = Point2D(x: cos(snappedAngle), y: sin(snappedAngle))
            }

            let unit = direction.normalized() == .zero ? Point2D(x: 1, y: 0) : direction.normalized()
            let steps = max(1, Int((delta.length / bondLength).rounded()))
            for _ in 0..<steps {
                var next = current + unit * bondLength

                if let atom = nearestAtom(to: next, in: document, within: snapRadius),
                   atom.distance(to: current) > 4 {
                    next = atom
                } else if result.count >= 2,
                          next.distance(to: first) <= snapRadius {
                    next = first
                }

                guard next.distance(to: current) >= 4 else { continue }
                result.append(next)
                current = next
                previousDirection = unit
            }
        }

        return result
    }

    private static func detectLoop(
        _ points: [Point2D],
        pathLength: Double
    ) -> (center: Point2D, radius: Double)? {
        guard points.count >= 3, pathLength >= 64 else { return nil }
        let start = points[0]
        let end = points[points.count - 1]
        let closureLimit = 28.0
        let earlyCount = max(1, points.count / 4)
        let closes = end.distance(to: start) <= closureLimit
            || points.prefix(earlyCount).contains { end.distance(to: $0) <= closureLimit }
        guard closes else { return nil }
        guard polygonArea(points) >= 280 else { return nil }
        let center = BoundingBox(points: points).center
        let radius = points.map { $0.distance(to: center) }.reduce(0, +) / Double(points.count)
        guard radius >= 10 else { return nil }
        return (center, radius)
    }

    private static func polygonArea(_ points: [Point2D]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum = 0.0
        var previous = points[points.count - 1]
        for point in points {
            sum += previous.cross(point)
            previous = point
        }
        return abs(sum) / 2
    }

    private static func detectAromatize(
        _ points: [Point2D],
        pathLength: Double,
        in document: Document
    ) -> [AtomID]? {
        guard pathLength >= 24 else { return nil }
        let box = BoundingBox(points: points)
        guard box.width >= 10, box.height >= 10 else { return nil }

        for molecule in document.molecules {
            for ring in molecule.sixMemberedRings() {
                let polygon = molecule.worldPolygon(ring)
                guard polygon.count == 6 else { continue }
                let inside = points.allSatisfy { Point2D.pointInPolygon($0, polygon) }
                if inside { return ring }
            }
        }
        return nil
    }

    private static func detectCut(
        _ points: [Point2D],
        in document: Document,
        pathLength: Double,
        straightness: Double
    ) -> [BondID]? {
        guard pathLength >= 18, pathLength <= 420, straightness <= 1.5 else { return nil }

        // A stroke that begins on an atom is a draw gesture, not a cut. This
        // keeps a drag outward from a terminal atom from slicing its own bond.
        let startsOnAtom = document.molecules.contains { molecule in
            molecule.atomNear(points[0], within: DocumentEngine.atomHitRadius) != nil
        }
        guard !startsOnAtom else { return nil }

        let chord = points[0] - points[points.count - 1]
        guard chord.length >= 8 else { return nil }

        var hitBonds: [BondID] = []
        for molecule in document.molecules {
            for bond in molecule.bonds {
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                let bondDirection = b - a
                let lengthSquared = bondDirection.lengthSquared
                guard lengthSquared > 1e-9 else { continue }
                let angle = Point2D.angleBetween(chord, bondDirection)
                guard angle > Double.pi / 7.2, angle < Double.pi - Double.pi / 7.2 else { continue }

                let crosses = zip(points, points.dropFirst()).contains { start, end in
                    guard let hit = Point2D.segmentIntersection(start, end, a, b) else { return false }
                    let u = (hit - a).dot(bondDirection) / lengthSquared
                    return u > 0.08 && u < 0.92
                }
                if crosses { hitBonds.append(bond.id) }
            }
        }
        return hitBonds.isEmpty ? nil : hitBonds
    }

    private static func detectTrace(
        _ points: [Point2D],
        in document: Document,
        tolerance: Double
    ) -> BondID? {
        let start = points[0]
        let end = points[points.count - 1]
        let chord = end - start
        guard chord.length >= 12 else { return nil }

        for molecule in document.molecules {
            for bond in molecule.bonds {
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                let bondVector = b - a
                let angle = Point2D.angleBetween(chord, bondVector)
                guard min(angle, Double.pi - angle) < Double.pi / 10 else { continue }
                guard points.allSatisfy({
                    Point2D.pointToSegmentDistance($0, a, b) <= tolerance + 4
                }) else { continue }

                let lengthSquared = bondVector.lengthSquared
                guard lengthSquared > 1e-9 else { continue }
                let t0 = (start - a).dot(bondVector) / lengthSquared
                let t1 = (end - a).dot(bondVector) / lengthSquared
                if abs(t1 - t0) >= 0.4 { return bond.id }
            }
        }
        return nil
    }

    private static func nearestAtom(
        to point: Point2D,
        in document: Document,
        within radius: Double
    ) -> Point2D? {
        var best: (point: Point2D, distance: Double)?
        for molecule in document.molecules {
            for atom in molecule.atoms {
                let world = molecule.worldPosition(of: atom)
                let distance = world.distance(to: point)
                if distance <= radius, best == nil || distance < best!.distance {
                    best = (world, distance)
                }
            }
        }
        return best?.point
    }

    private static func simplify(_ points: [Point2D], epsilon: Double) -> [Point2D] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        func reduce(_ first: Int, _ last: Int) {
            var maximum = 0.0
            var index = -1
            guard last > first + 1 else { return }
            for position in (first + 1)..<last {
                let distance = Point2D.pointToSegmentDistance(points[position], points[first], points[last])
                if distance > maximum {
                    maximum = distance
                    index = position
                }
            }
            if maximum > epsilon, index > 0 {
                keep[index] = true
                reduce(first, index)
                reduce(index, last)
            }
        }

        reduce(0, points.count - 1)
        return points.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    private static func compact(_ points: [Point2D]) -> [Point2D] {
        var result: [Point2D] = []
        for point in points where result.last?.distance(to: point) ?? .greatestFiniteMagnitude > 0.5 {
            result.append(point)
        }
        return result
    }

    private static func length(of points: [Point2D]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }
}
