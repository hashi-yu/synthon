import Foundation

public enum StrokeClassification: Hashable, Sendable {
    case loop(center: Point2D, radius: Double)
    case formingLoop(center: Point2D, radius: Double)
    case aromatize([AtomID])
    case cut([BondID])
    case trace(BondID)
    case chain([Point2D])
    case none
}

public struct StrokeClassifier {
    /// A short straight drag becomes exactly one bond. A longer straight drag
    /// becomes a 120-degree zig-zag chain. Anything deliberate that bends walks
    /// the stroke in fixed 36pt steps that always turn 60 degrees.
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
        let deviation = maxDeviation(of: points)
        let winding = signedTurnAngle(points)

        if let ring = detectAromatize(points, pathLength: pathLength, in: document) {
            return .aromatize(ring)
        }
        if let loop = detectLoop(points, pathLength: pathLength, winding: winding) {
            return .loop(center: loop.center, radius: loop.radius)
        }
        if let loop = detectFormingLoop(points, pathLength: pathLength, chord: chord, winding: winding) {
            return .formingLoop(center: loop.center, radius: loop.radius)
        }
        if let bonds = detectCut(
            points,
            in: document,
            pathLength: pathLength,
            straightness: straightness,
            deviation: deviation,
            winding: winding
        ) {
            return .cut(bonds)
        }
        if let bond = detectTrace(points, in: document, tolerance: tolerance) {
            return .trace(bond)
        }
        if pathLength >= 10 {
            let chain = buildChain(
                points,
                in: document,
                chord: chord,
                deviation: deviation
            )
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
        let points = compact(rawPoints)
        guard points.count >= 2 else { return [] }
        let chord = points[0].distance(to: points[points.count - 1])
        return buildChain(
            points,
            in: document,
            chord: chord,
            deviation: maxDeviation(of: points),
            bondLength: bondLength,
            snapRadius: snapRadius
        )
    }

    // MARK: - Chain generation

    private static func buildChain(
        _ points: [Point2D],
        in document: Document,
        chord: Double,
        deviation: Double,
        bondLength: Double = DocumentEngine.bondLength,
        snapRadius: Double = DocumentEngine.chainSnap
    ) -> [Point2D] {
        guard points.count >= 2 else { return [] }
        let dragDirection = (points[points.count - 1] - points[0]).normalized()

        if deviation <= 20 {
            if chord >= 10, chord <= 58 {
                return singleBond(
                    from: points[0],
                    toward: dragDirection,
                    in: document,
                    bondLength: bondLength,
                    snapRadius: snapRadius
                )
            }
            if chord > 58 {
                return zigzagChain(
                    from: points[0],
                    toward: dragDirection,
                    chord: chord,
                    in: document,
                    bondLength: bondLength,
                    snapRadius: snapRadius
                )
            }
            return []
        }

        return bentChain(
            points,
            in: document,
            bondLength: bondLength,
            snapRadius: snapRadius
        )
    }

    /// One crisp bond. When the drag starts on an atom we prefer the nearest
    /// ideal 120-degree direction, then fall back to a 30-degree compass step.
    private static func singleBond(
        from rawStart: Point2D,
        toward dragDirection: Point2D,
        in document: Document,
        bondLength: Double,
        snapRadius: Double
    ) -> [Point2D] {
        let context = nearestAtomContext(to: rawStart, in: document, within: snapRadius)
        let start = context?.position ?? rawStart
        let direction: Point2D

        if let context {
            let incident = incidentDirections(of: context)
            let target = dragDirection.angle
            if let magnetized = magnetizedDirection(
                from: incident,
                toward: target,
                tolerance: 20 * .pi / 180
            ) {
                direction = magnetized
            } else {
                direction = avoidingOverlap(
                    Point2D(angle: snappedAxisAngle(target)),
                    incident: incident,
                    toward: target
                )
            }
        } else {
            direction = Point2D(angle: snappedAxisAngle(dragDirection.angle))
        }

        guard direction.length > 1e-9 else { return [start] }
        var end = start + direction.normalized() * bondLength
        if let atom = nearestAtomPoint(to: end, in: document, within: snapRadius),
           atom.distance(to: start) > 4 {
            end = atom
        }
        return [start, end]
    }

    /// A straight drag longer than one bond becomes an alternating 120-degree
    /// zig-zag. Segment angles alternate +30 and -30 degrees from the drag axis,
    /// so every vertex has a 120-degree interior angle and no two bonds are
    /// colinear.
    private static func zigzagChain(
        from rawStart: Point2D,
        toward dragDirection: Point2D,
        chord: Double,
        in document: Document,
        bondLength: Double,
        snapRadius: Double
    ) -> [Point2D] {
        let context = nearestAtomContext(to: rawStart, in: document, within: snapRadius)
        let start = context?.position ?? rawStart
        let incident = context.map(incidentDirections(of:)) ?? []

        let axis: Double
        if incident.isEmpty {
            axis = snappedAxisAngle(dragDirection.angle)
        } else {
            axis = openAxis(incident: incident, toward: dragDirection.angle)
        }

        let step = bondLength * cos(Double.pi / 6)
        let count = max(2, Int((chord / step).rounded()))
        let sign = initialZigzagSign(axis: axis, incident: incident)

        var result = [start]
        var current = start
        for index in 0..<count {
            let offset = (index % 2 == 0 ? sign : -sign) * Double.pi / 6
            let direction = Point2D(angle: axis + offset)
            current += direction * bondLength
            result.append(current)
        }

        if let atom = nearestAtomPoint(to: current, in: document, within: snapRadius),
           atom.distance(to: result[result.count - 2]) > 4 {
            result[result.count - 1] = atom
        }
        return result
    }

    /// Follow a deliberately curved stroke in 36pt steps. Each step must turn
    /// 60 degrees from the previous one; the chain never runs straight ahead.
    private static func bentChain(
        _ points: [Point2D],
        in document: Document,
        bondLength: Double,
        snapRadius: Double
    ) -> [Point2D] {
        let samples = resample(points, spacing: 6)
        guard samples.count >= 2 else { return [] }

        let context = nearestAtomContext(to: points[0], in: document, within: snapRadius)
        var current = context?.position ?? points[0]
        var result = [current]
        var previousDirection: Point2D?
        var index = 1
        let maxSteps = max(1, Int((length(of: points) / bondLength).rounded()))

        while index < samples.count, result.count <= maxSteps {
            let delta = samples[index] - current
            if delta.length < bondLength * 0.35 {
                index += 1
                continue
            }

            let desired = delta.normalized()
            let direction: Point2D
            if let previous = previousDirection {
                let left = previous.rotated(by: Double.pi / 3)
                let right = previous.rotated(by: -Double.pi / 3)
                direction = Point2D.angleBetween(left, desired) <= Point2D.angleBetween(right, desired)
                    ? left
                    : right
            } else {
                direction = Point2D(angle: snappedAxisAngle(desired.angle))
            }

            var next = current + direction * bondLength
            if let atom = nearestAtomPoint(to: next, in: document, within: snapRadius),
               atom.distance(to: current) > 4 {
                next = atom
            }
            guard next.distance(to: current) >= 4 else { break }

            result.append(next)
            current = next
            previousDirection = direction

            while index < samples.count,
                  samples[index].distance(to: current) < bondLength * 0.5 {
                index += 1
            }
        }
        return result
    }

    // MARK: - Loop detection

    private static func detectLoop(
        _ points: [Point2D],
        pathLength: Double,
        winding: Double
    ) -> (center: Point2D, radius: Double)? {
        guard points.count >= 4,
              pathLength >= 56,
              abs(winding) >= 2.6,
              polygonArea(points) >= 180 else { return nil }

        let box = BoundingBox(points: points)
        let boxRadius = max(box.width, box.height) / 2
        guard boxRadius >= 10 else { return nil }

        let start = points[0]
        let end = points[points.count - 1]
        let closureLimit = max(34.0, min(60.0, boxRadius * 0.95))
        let earlyCount = max(1, points.count / 4)
        let closes = end.distance(to: start) <= closureLimit
            || points.prefix(earlyCount).contains { end.distance(to: $0) <= closureLimit }
        guard closes || hasSelfIntersection(points) else { return nil }

        let center = box.center
        let radius = points.map { $0.distance(to: center) }.reduce(0, +) / Double(points.count)
        return (center, radius)
    }

    /// Shown while a loop is still open. It keeps the preview calm: a dashed
    /// ring, never a slash or a chain.
    private static func detectFormingLoop(
        _ points: [Point2D],
        pathLength: Double,
        chord: Double,
        winding: Double
    ) -> (center: Point2D, radius: Double)? {
        guard pathLength >= 48,
              abs(winding) >= 2.4,
              chord < pathLength * 0.65 else { return nil }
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

    private static func signedTurnAngle(_ points: [Point2D]) -> Double {
        let samples = resample(points, spacing: 8)
        guard samples.count >= 3 else { return 0 }
        var total = 0.0
        for index in 1..<(samples.count - 1) {
            let incoming = samples[index] - samples[index - 1]
            let outgoing = samples[index + 1] - samples[index]
            guard incoming.length > 1e-9, outgoing.length > 1e-9 else { continue }
            total += atan2(incoming.cross(outgoing), incoming.dot(outgoing))
        }
        return total
    }

    private static func hasSelfIntersection(_ points: [Point2D]) -> Bool {
        guard points.count >= 4 else { return false }
        let lastSegment = points.count - 2
        guard lastSegment >= 2 else { return false }
        for i in 0..<(lastSegment - 1) {
            for j in (i + 2)...lastSegment {
                if i == 0 && j == lastSegment { continue }
                if Point2D.segmentIntersection(
                    points[i], points[i + 1],
                    points[j], points[j + 1]
                ) != nil {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Other gestures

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

    /// A cut must be a straight, near-instant slash outside any atom and across
    /// the interior of a bond. Curved strokes never flash red.
    private static func detectCut(
        _ points: [Point2D],
        in document: Document,
        pathLength: Double,
        straightness: Double,
        deviation: Double,
        winding: Double
    ) -> [BondID]? {
        guard pathLength >= 18,
              pathLength <= 420,
              straightness <= 1.25,
              deviation <= 12,
              abs(winding) < 0.9 else { return nil }

        let startsOnAtom = document.molecules.contains { molecule in
            molecule.atomNear(points[0], within: DocumentEngine.atomHitRadius) != nil
        }
        guard !startsOnAtom else { return nil }

        let chord = points[points.count - 1] - points[0]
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
                guard angle > Double.pi / 6, angle < Double.pi - Double.pi / 6 else { continue }

                let crosses = zip(points, points.dropFirst()).contains { start, end in
                    guard let hit = Point2D.segmentIntersection(start, end, a, b) else { return false }
                    let u = (hit - a).dot(bondDirection) / lengthSquared
                    return u > 0.10 && u < 0.90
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

    // MARK: - Geometry helpers

    private struct AtomContext {
        var molecule: Molecule
        var atom: Atom
        var position: Point2D
    }

    private static func nearestAtomContext(
        to point: Point2D,
        in document: Document,
        within radius: Double
    ) -> AtomContext? {
        var best: AtomContext?
        var bestDistance = Double.greatestFiniteMagnitude
        for molecule in document.molecules {
            for atom in molecule.atoms {
                let world = molecule.worldPosition(of: atom)
                let distance = world.distance(to: point)
                if distance <= radius, distance < bestDistance {
                    best = AtomContext(molecule: molecule, atom: atom, position: world)
                    bestDistance = distance
                }
            }
        }
        return best
    }

    private static func nearestAtomPoint(
        to point: Point2D,
        in document: Document,
        within radius: Double
    ) -> Point2D? {
        nearestAtomContext(to: point, in: document, within: radius)?.position
    }

    private static func incidentDirections(of context: AtomContext) -> [Point2D] {
        context.molecule.bonds.compactMap { bond -> Point2D? in
            guard bond.a == context.atom.id || bond.b == context.atom.id,
                  let otherID = bond.other(than: context.atom.id),
                  let other = context.molecule.worldPosition(of: otherID) else { return nil }
            let direction = (other - context.position).normalized()
            return direction == .zero ? nil : direction
        }
    }

    private static func magnetizedDirection(
        from incident: [Point2D],
        toward target: Double,
        tolerance: Double
    ) -> Point2D? {
        guard !incident.isEmpty else { return nil }
        let candidates = incident.flatMap { direction in
            [direction.rotated(by: 2 * Double.pi / 3), direction.rotated(by: -2 * Double.pi / 3)]
        }.filter { !overlaps($0, incident: incident) }
        guard let best = candidates.min(by: {
            angularDistance($0.angle, target) < angularDistance($1.angle, target)
        }) else { return nil }
        guard angularDistance(best.angle, target) <= tolerance else { return nil }
        return best.normalized()
    }

    /// Keeps a single bond off an existing bond line, including the 180-degree
    /// case, by falling back to the nearest ideal 120-degree direction.
    private static func avoidingOverlap(
        _ candidate: Point2D,
        incident: [Point2D],
        toward target: Double
    ) -> Point2D {
        guard !incident.isEmpty, overlaps(candidate, incident: incident) else {
            return candidate
        }
        let ideals = incident.flatMap { direction in
            [direction.rotated(by: 2 * Double.pi / 3), direction.rotated(by: -2 * Double.pi / 3)]
        }.filter { !overlaps($0, incident: incident) }
        guard let best = ideals.min(by: {
            angularDistance($0.angle, target) < angularDistance($1.angle, target)
        }) else {
            return candidate
        }
        return best.normalized()
    }

    private static func overlaps(_ direction: Point2D, incident: [Point2D]) -> Bool {
        incident.contains { other in
            let angle = Point2D.angleBetween(direction, other)
            return angle < Double.pi / 6 || angle > Double.pi - Double.pi / 6
        }
    }

    private static func openAxis(incident: [Point2D], toward target: Double) -> Double {
        let candidates = incident.flatMap { direction in
            [direction.rotated(by: 2 * Double.pi / 3), direction.rotated(by: -2 * Double.pi / 3)]
        }
        guard let best = candidates.min(by: {
            angularDistance($0.angle, target) < angularDistance($1.angle, target)
        }) else {
            return snappedAxisAngle(target)
        }
        return best.angle
    }

    private static func initialZigzagSign(axis: Double, incident: [Point2D]) -> Double {
        guard !incident.isEmpty else { return 1 }
        let plus = Point2D(angle: axis + Double.pi / 6)
        let minus = Point2D(angle: axis - Double.pi / 6)
        let ideal = 2 * Double.pi / 3
        let plusScore = incident.map { abs(Point2D.angleBetween(plus, $0) - ideal) }.min() ?? 0
        let minusScore = incident.map { abs(Point2D.angleBetween(minus, $0) - ideal) }.min() ?? 0
        return plusScore <= minusScore ? 1 : -1
    }

    private static func snappedAxisAngle(_ angle: Double) -> Double {
        let step = Double.pi / 6
        return (angle / step).rounded() * step
    }

    private static func angularDistance(_ first: Double, _ second: Double) -> Double {
        abs(atan2(sin(first - second), cos(first - second)))
    }

    private static func maxDeviation(of points: [Point2D]) -> Double {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return 0 }
        return points.map { Point2D.pointToSegmentDistance($0, first, last) }.max() ?? 0
    }

    private static func resample(_ points: [Point2D], spacing: Double) -> [Point2D] {
        guard points.count >= 2, spacing > 0 else { return points }
        var result = [points[0]]
        var carry = 0.0
        for index in 1..<points.count {
            let start = points[index - 1]
            let end = points[index]
            let segment = end.distance(to: start)
            guard segment > 1e-9 else { continue }
            var travelled = spacing - carry
            while travelled <= segment {
                result.append(start + (end - start) * (travelled / segment))
                travelled += spacing
            }
            carry = segment - (travelled - spacing)
        }
        if let last = points.last, result.last?.distance(to: last) ?? 0 > 1e-6 {
            result.append(last)
        }
        return result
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

private extension Point2D {
    init(angle: Double) {
        self.init(x: cos(angle), y: sin(angle))
    }
}
