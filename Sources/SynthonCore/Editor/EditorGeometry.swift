import Foundation

enum EditorGeometry {
    static let twoPi = Double.pi * 2
    /// The prototype's 34-unit geometry rebased to the 36-point bond length.
    static let structuralScale = DocumentEngine.structuralScale

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// Quantities computed from coordinates count as equal this close, so an
    /// exact geometric tie resolves as the prototype's comparison reads, not
    /// on rounding at 36 pt: the first option wins and cone edges are inside.
    static let tie = 1e-9

    static func distance(_ a: Point2D, _ b: Point2D) -> Double {
        (a - b).length
    }

    static func angle(_ from: Point2D, _ to: Point2D) -> Double {
        atan2(to.y - from.y, to.x - from.x)
    }

    /// Smallest absolute difference between two angles, in 0...π.
    static func angleDifference(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: twoPi)
        return d > .pi ? twoPi - d : d
    }

    static func normalizedAngle(_ angle: Double) -> Double {
        (angle.truncatingRemainder(dividingBy: twoPi) + twoPi).truncatingRemainder(dividingBy: twoPi)
    }

    static func point(_ origin: Point2D, angle: Double, length: Double) -> Point2D {
        Point2D(x: origin.x + length * cos(angle), y: origin.y + length * sin(angle))
    }

    // MARK: - Arrow navigation

    enum NavDirection: Int, CaseIterable {
        case right, down, left, up

        var angle: Double {
            switch self {
            case .right: return 0
            case .down: return .pi / 2
            case .left: return .pi
            case .up: return -.pi / 2
            }
        }

        var key: EditorKey {
            switch self {
            case .right: return .arrowRight
            case .down: return .arrowDown
            case .left: return .arrowLeft
            case .up: return .arrowUp
            }
        }
    }

    /// Every bonded neighbor gets an arrow of its own: the assignment with the
    /// least total squared angle difference. An arrow left over leads to the
    /// bonded neighbor nearest its direction within 75°, or, when none is that
    /// close, to the nearest unbonded atom inside a 60° cone. Ported from the
    /// prototype's `navAssign`; used for the document caret and the run caret.
    static func navAssign<ID: Hashable>(
        origin: Point2D,
        linked: [(id: ID, point: Point2D)],
        others: [(id: ID, point: Point2D)]
    ) -> [NavDirection: ID] {
        let nb = linked.map { entry -> (id: ID, angle: Double) in
            (entry.id, angle(origin, entry.point))
        }
        var out: [NavDirection: ID] = [:]
        let use = Array(nb.prefix(4))
        var bestCost = Double.infinity
        var bestPick: [Int]?

        func search(_ index: Int, _ used: Int, _ cost: Double, _ pick: [Int]) {
            if index == use.count {
                if cost < bestCost - 1e-9 {
                    bestCost = cost
                    bestPick = pick
                }
                return
            }
            for (directionIndex, direction) in NavDirection.allCases.enumerated() {
                if used & (1 << directionIndex) != 0 { continue }
                let delta = angleDifference(use[index].angle, direction.angle)
                search(index + 1, used | (1 << directionIndex), cost + delta * delta, pick + [directionIndex])
            }
        }
        search(0, 0, 0, [])

        if let bestPick {
            for (index, directionIndex) in bestPick.enumerated() where index < use.count {
                out[NavDirection.allCases[directionIndex]] = use[index].id
            }
        }

        for direction in NavDirection.allCases {
            if out[direction] != nil { continue }
            var near: [(id: ID, theta: Double, index: Int)] = []
            for (index, entry) in nb.enumerated() {
                let theta = angleDifference(entry.angle, direction.angle)
                if theta <= radians(75) + tie {
                    near.append((entry.id, theta, index))
                }
            }
            near.sort {
                $0.theta == $1.theta ? $0.index < $1.index : $0.theta < $1.theta
            }
            if !near.isEmpty, near.count == 1 || near[1].theta - near[0].theta > radians(1) {
                out[direction] = near[0].id
                continue
            }
            if !near.isEmpty { continue }
            var pick: (id: ID, score: Double)?
            for entry in others {
                let theta = angleDifference(angle(origin, entry.point), direction.angle)
                if theta > radians(60) + tie { continue }
                let score = distance(origin, entry.point) * (1 + pow(theta / radians(45), 2))
                if pick == nil || score < pick!.score - 1e-6 {
                    pick = (entry.id, score)
                }
            }
            if let pick { out[direction] = pick.id }
        }
        return out
    }

    static func nearestAtom(
        _ document: Document,
        to point: Point2D,
        within radius: Double,
        filter: ((AtomID) -> Bool)? = nil
    ) -> Atom? {
        var best: Atom?
        var bestDistance = radius
        for entry in EditorDocument.allAtoms(document) {
            if let filter, !filter(entry.atom.id) { continue }
            let d = distance(point, entry.point)
            if d <= bestDistance {
                bestDistance = d
                best = entry.atom
            }
        }
        return best
    }

    static func segmentDistance(_ point: Point2D, _ a: Point2D, _ b: Point2D) -> (distance: Double, t: Double) {
        let vx = b.x - a.x
        let vy = b.y - a.y
        let lengthSquared = vx * vx + vy * vy
        guard lengthSquared > 1e-12 else {
            return (distance(point, a), 0)
        }
        let raw = ((point.x - a.x) * vx + (point.y - a.y) * vy) / lengthSquared
        let t = max(0, min(1, raw))
        let closest = Point2D(x: a.x + vx * t, y: a.y + vy * t)
        return (distance(point, closest), raw)
    }

    static func nearestBond(
        _ document: Document,
        to point: Point2D,
        within radius: Double,
        interiorOnly: Bool
    ) -> (bond: Bond, distance: Double)? {
        var best: Bond?
        var bestDistance = radius
        for molecule in document.molecules {
            for bond in molecule.bonds {
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                let result = segmentDistance(point, a, b)
                if interiorOnly && (result.t < 0.02 || result.t > 0.98) { continue }
                if result.distance <= bestDistance {
                    bestDistance = result.distance
                    best = bond
                }
            }
        }
        guard let best else { return nil }
        return (best, bestDistance)
    }

    static func pointInPolygon(_ point: Point2D, _ polygon: [Point2D]) -> Bool {
        Point2D.pointInPolygon(point, polygon)
    }

    static func ring(at point: Point2D, in document: Document) -> [AtomID]? {
        var best: [AtomID]?
        for ring in EditorDocument.rings(document) where pointInPolygon(point, ring.polygon) {
            if best == nil || ring.ids.count < best!.count {
                best = ring.ids
            }
        }
        return best
    }

    // MARK: - Ring plans

    static func polygon(center: Point2D, start: Point2D, step: Double, count: Int) -> [Point2D] {
        let radius = distance(center, start)
        let startAngle = angle(center, start)
        return (0..<count).map { index in
            Point2D(
                x: center.x + radius * cos(startAngle + Double(index) * step),
                y: center.y + radius * sin(startAngle + Double(index) * step)
            )
        }
    }

    static func plan(
        from vertices: [Point2D],
        document: Document,
        ringSize: Int,
        ringAromatic: Bool,
        zoom: Double
    ) -> RingPlan? {
        var result: [RingVertex] = []
        for vertex in vertices {
            if let hit = nearestAtom(document, to: vertex, within: 7 / zoom) {
                if let point = EditorDocument.worldPosition(document, hit.id) {
                    result.append(RingVertex(point: point, atom: hit.id))
                    continue
                }
            }
            if nearestAtom(document, to: vertex, within: DocumentEngine.bondLength * 0.6) != nil {
                return nil
            }
            result.append(RingVertex(point: vertex))
        }
        let complete = result.indices.allSatisfy { index in
            let next = result[(index + 1) % result.count]
            guard let first = result[index].atom, let second = next.atom else { return false }
            return EditorDocument.bondBetween(document, first, second) != nil
        }
        if complete { return nil }
        return RingPlan(vertices: result, aromatic: ringAromatic && ringSize == 6)
    }

    static func fusedPlan(
        bond bondID: BondID,
        point: Point2D,
        document: Document,
        placement: Placement,
        zoom: Double
    ) -> RingPlan? {
        guard case .ring(let n, let aromatic) = placement else { return nil }
        guard let bond = EditorDocument.bond(document, bondID),
              let a = EditorDocument.worldPosition(document, bond.a),
              let b = EditorDocument.worldPosition(document, bond.b) else { return nil }
        let midpoint = Point2D.midpoint(a, b)
        let length = distance(a, b)
        guard length > 1e-9 else { return nil }
        var nx = -(b.y - a.y) / length
        var ny = (b.x - a.x) / length
        if (point.x - midpoint.x) * nx + (point.y - midpoint.y) * ny < 0 {
            nx = -nx
            ny = -ny
        }
        let apothem = length / (2 * tan(.pi / Double(n)))
        let center = Point2D(x: midpoint.x + nx * apothem, y: midpoint.y + ny * apothem)
        var step = angle(center, b) - angle(center, a)
        while step > .pi { step -= twoPi }
        while step < -.pi { step += twoPi }
        let vertices = polygon(center: center, start: a, step: step < 0 ? -twoPi / Double(n) : twoPi / Double(n), count: n)
        return plan(
            from: vertices,
            document: document,
            ringSize: n,
            ringAromatic: aromatic,
            zoom: zoom
        )
    }

    static func vertexPlan(
        tip: Point2D,
        neighbor: Point2D,
        document: Document,
        placement: Placement,
        zoom: Double
    ) -> RingPlan? {
        guard case .ring(let n, let aromatic) = placement else { return nil }
        let radius = DocumentEngine.bondLength / (2 * sin(.pi / Double(n)))
        let d = distance(tip, neighbor)
        guard d > 1e-9 else { return nil }
        let center = Point2D(
            x: tip.x + (tip.x - neighbor.x) / d * radius,
            y: tip.y + (tip.y - neighbor.y) / d * radius
        )
        let vertices = polygon(center: center, start: tip, step: twoPi / Double(n), count: n)
        return plan(
            from: vertices,
            document: document,
            ringSize: n,
            ringAromatic: aromatic,
            zoom: zoom
        )
    }

    static func freePlan(
        point: Point2D,
        document: Document,
        placement: Placement,
        zoom: Double
    ) -> RingPlan? {
        guard case .ring(let n, let aromatic) = placement else { return nil }
        let radius = DocumentEngine.bondLength / (2 * sin(.pi / Double(n)))
        let start = Point2D(x: point.x, y: point.y - radius)
        let vertices = polygon(center: point, start: start, step: twoPi / Double(n), count: n)
        return plan(
            from: vertices,
            document: document,
            ringSize: n,
            ringAromatic: aromatic,
            zoom: zoom
        )
    }

    /// One standard bond from the pointer, 30° above the horizontal on screen.
    static func bondPlan(point: Point2D, order: BondOrder) -> RingPlan {
        let end = EditorGeometry.point(point, angle: EditorGeometry.radians(-30), length: DocumentEngine.bondLength)
        return RingPlan(
            vertices: [RingVertex(point: point), RingVertex(point: end)],
            aromatic: false,
            order: order
        )
    }

    // MARK: - Sprout directions

    /// Directions already used by an atom's bonds.
    static func neighborAngles(_ document: Document, _ atomID: AtomID) -> [Double] {
        guard let origin = EditorDocument.worldPosition(document, atomID) else { return [] }
        return EditorDocument.neighbors(document, atomID).compactMap { neighbor in
            EditorDocument.worldPosition(document, neighbor).map { angle(origin, $0) }
        }
    }

    /// The ideal new-bond directions: 120° from one neighbour, the bisector of
    /// the largest gap otherwise, and the mirrored substituent for three bonds.
    static func idealDirections(_ document: Document, _ atomID: AtomID) -> (angles: [Double], ideal: [Double]) {
        let existing = neighborAngles(document, atomID)
        if existing.isEmpty { return (existing, []) }
        if existing.count == 1 {
            return (existing, [existing[0] + radians(120), existing[0] - radians(120)])
        }
        if existing.count == 3 {
            var best: (score: Double, angle: Double)?
            for (index, sub) in existing.enumerated() {
                let others = existing.enumerated().filter { $0.offset != index }.map(\.element)
                let inner = angleDifference(others[0], others[1])
                let outward = atan2(sin(others[0]) + sin(others[1]), cos(others[0]) + cos(others[1])) + .pi
                let mirrored = 2 * outward - sub
                if angleDifference(mirrored, sub) < radians(40) { continue }
                if existing.contains(where: { angleDifference($0, mirrored) < radians(50) }) { continue }
                let score = abs(inner - radians(120))
                if best == nil || score < best!.score - tie {
                    best = (score, mirrored)
                }
            }
            if let best { return (existing, [best.angle]) }
        }
        let sorted = existing.sorted()
        var gap = 0.0
        var middle = 0.0
        for (index, value) in sorted.enumerated() {
            let next = index + 1 < sorted.count ? sorted[index + 1] : sorted[0] + twoPi
            let candidate = next - value
            if candidate > gap + tie {
                gap = candidate
                middle = value + candidate / 2
            }
        }
        return (existing, [middle])
    }

    struct SproutCandidate {
        var point: Point2D
        var angle: Double
    }

    static func sproutCandidates(_ document: Document, _ atomID: AtomID) -> [SproutCandidate] {
        guard let origin = EditorDocument.worldPosition(document, atomID) else { return [] }
        let directions = idealDirections(document, atomID)
        let existing = directions.angles
        let neighbors = Set(EditorDocument.neighbors(document, atomID))
        let length = DocumentEngine.bondLength
        func at(_ angle: Double) -> SproutCandidate {
            SproutCandidate(point: point(origin, angle: angle, length: length), angle: angle)
        }
        let others = EditorDocument.allAtoms(document).filter { $0.atom.id != atomID }
        let notNear = others.filter { !neighbors.contains($0.atom.id) }
        func open(_ candidate: SproutCandidate) -> Double {
            others.map { distance($0.point, candidate.point) }.min() ?? 999
        }
        func room(_ candidate: SproutCandidate) -> Double {
            notNear.map { distance($0.point, candidate.point) }.min() ?? 999
        }

        var first = directions.ideal.map(at).sorted { room($0) > room($1) + tie }
        if first.isEmpty { first = [at(radians(-30))] }
        var rest: [SproutCandidate] = []
        for index in 0..<12 {
            let candidateAngle = radians(30 * Double(index))
            if existing.allSatisfy({ angleDifference($0, candidateAngle) >= radians(50) }),
               first.allSatisfy({ angleDifference($0.angle, candidateAngle) >= radians(16) }),
               (existing.count < 2 || angleDifference(first[0].angle, candidateAngle) <= radians(100)) {
                rest.append(at(candidateAngle))
            }
        }
        // No tolerance here: with no neighbors first[0] is the constant -30°,
        // so these angles round exactly as the prototype's do.
        rest.sort {
            angleDifference($0.angle, first[0].angle) < angleDifference($1.angle, first[0].angle)
        }
        return (first + rest).filter { open($0) > 7 * structuralScale }
    }

    // MARK: - Hit

    static func hit(
        _ document: Document,
        at point: Point2D,
        zoom: Double,
        placement: Placement,
        shiftHeld: Bool = false
    ) -> EditorHit {
        if let atom = nearestAtom(document, to: point, within: 11 / zoom) {
            return .atom(atom.id)
        }
        if let hit = nearestBond(document, to: point, within: 6 / zoom, interiorOnly: false) {
            return .bond(hit.bond.id)
        }
        if let ring = ring(at: point, in: document) {
            return .ring(ring)
        }

        if shiftHeld, let handle = reactionHandleHit(document, at: point) {
            return .reactionHandle(handle)
        }
        if let arrow = reactionArrowHit(document, at: point) {
            return .reactionArrow(arrow)
        }

        if case .bond(let order) = placement {
            if let tip = nearestAtom(document, to: point, within: 62 / zoom),
               let tipPoint = EditorDocument.worldPosition(document, tip.id) {
                let neighbors = EditorDocument.neighbors(document, tip.id)
                if neighbors.count == 1,
                   let neighborPoint = EditorDocument.worldPosition(document, neighbors[0]) {
                    let beyond = (point.x - tipPoint.x) * (tipPoint.x - neighborPoint.x)
                        + (point.y - tipPoint.y) * (tipPoint.y - neighborPoint.y) > 0
                    if beyond { return .none }
                }
            }
            if nearestBond(document, to: point, within: 46 / zoom, interiorOnly: false) != nil {
                return .none
            }
            if nearestAtom(document, to: point, within: DocumentEngine.bondLength * 1.5) == nil {
                return .stamp(bondPlan(point: point, order: order), .free)
            }
            return .none
        }

        let tip = nearestAtom(document, to: point, within: 62 / zoom)
        let side = nearestBond(document, to: point, within: 46 / zoom, interiorOnly: true)
        if let tip, let tipPoint = EditorDocument.worldPosition(document, tip.id) {
            let neighbors = EditorDocument.neighbors(document, tip.id)
            if neighbors.count == 1,
               let neighborPoint = EditorDocument.worldPosition(document, neighbors[0]) {
                let beyond = (point.x - tipPoint.x) * (tipPoint.x - neighborPoint.x)
                    + (point.y - tipPoint.y) * (tipPoint.y - neighborPoint.y) > 0
                if beyond && (side == nil || distance(point, tipPoint) < side!.distance) {
                    if let plan = vertexPlan(
                        tip: tipPoint,
                        neighbor: neighborPoint,
                        document: document,
                        placement: placement,
                        zoom: zoom
                    ) {
                        return .stamp(plan, .vertex)
                    }
                }
            }
        }
        if let side {
            if let plan = fusedPlan(
                bond: side.bond.id,
                point: point,
                document: document,
                placement: placement,
                zoom: zoom
            ) {
                return .stamp(plan, .fused)
            }
        }
        if nearestAtom(document, to: point, within: 52 / zoom) == nil {
            if let plan = freePlan(
                point: point,
                document: document,
                placement: placement,
                zoom: zoom
            ) {
                return .stamp(plan, .free)
            }
        }
        return .none
    }

    /// The reaction handle is a target only while Shift is held and the pointer
    /// is over that molecule or the handle itself.
    static func reactionHandleHit(_ document: Document, at point: Point2D) -> MoleculeID? {
        for molecule in document.molecules where !molecule.atoms.isEmpty {
            let overMolecule = molecule.boundingBox.contains(point)
            let overHandle = DocumentEngine.reactionHandleFrame(for: molecule).contains(point)
            if overMolecule || overHandle {
                return molecule.id
            }
        }
        return nil
    }

    static func reactionArrowHit(_ document: Document, at point: Point2D) -> ReactionID? {
        let layout = SchemeAutoLayout.layout(document).layout
        for arrow in document.arrows {
            guard let geometry = layout.arrows[arrow.id] else { continue }
            let box = BoundingBox(
                minX: min(geometry.start.x, geometry.end.x) - 8,
                minY: geometry.start.y - 34,
                maxX: max(geometry.start.x, geometry.end.x) + 8,
                maxY: geometry.start.y + 34
            )
            if box.contains(point) { return arrow.id }
        }
        return nil
    }
}

