import Foundation

/// World-coordinate access to the document plus the edit primitives the editor
/// needs. Molecule local coordinates are only used when atoms are added.
enum EditorDocument {
    static let bondLength = DocumentEngine.bondLength

    // MARK: - Lookup

    static func worldPosition(_ document: Document, _ atomID: AtomID) -> Point2D? {
        guard let molecule = document.molecule(containing: atomID) else { return nil }
        return molecule.worldPosition(of: atomID)
    }

    static func atom(_ document: Document, _ atomID: AtomID) -> Atom? {
        document.molecule(containing: atomID)?.atom(atomID)
    }

    static func bond(_ document: Document, _ bondID: BondID) -> Bond? {
        document.molecule(containing: bondID)?.bond(bondID)
    }

    static func moleculeID(_ document: Document, containing atomID: AtomID) -> MoleculeID? {
        document.molecule(containing: atomID)?.id
    }

    static func bondBetween(_ document: Document, _ first: AtomID, _ second: AtomID) -> Bond? {
        document.molecule(containing: first)?.bond(between: first, and: second)
    }

    static func bonds(of document: Document, _ atomID: AtomID) -> [Bond] {
        document.molecule(containing: atomID)?.bonds.filter { $0.a == atomID || $0.b == atomID } ?? []
    }

    static func neighbors(_ document: Document, _ atomID: AtomID) -> [AtomID] {
        document.molecule(containing: atomID)?.neighbors(of: atomID) ?? []
    }

    static func orderSum(_ document: Document, _ atomID: AtomID) -> Int {
        document.molecule(containing: atomID)?.bondOrderSum(for: atomID) ?? 0
    }

    static func degree(_ document: Document, _ atomID: AtomID) -> Int {
        document.molecule(containing: atomID)?.degree(of: atomID) ?? 0
    }

    static func allAtoms(_ document: Document) -> [(atom: Atom, point: Point2D, moleculeID: MoleculeID)] {
        document.molecules.flatMap { molecule in
            molecule.atoms.map { ($0, molecule.worldPosition(of: $0), molecule.id) }
        }
    }

    // MARK: - Edits

    @discardableResult
    static func addAtom(_ document: inout Document, at world: Point2D, into moleculeID: MoleculeID? = nil) -> AtomID {
        if let moleculeID, let index = document.moleculeIndex(moleculeID) {
            let atom = Atom(localPosition: document.molecules[index].localPoint(fromWorld: world))
            document.molecules[index].atoms.append(atom)
            return atom.id
        }
        let atom = Atom(localPosition: .zero)
        document.molecules.append(Molecule(atoms: [atom], origin: world))
        return atom.id
    }

    @discardableResult
    static func addBond(
        _ document: inout Document,
        from first: AtomID,
        to second: AtomID,
        order: BondOrder = .single,
        stereo: BondStereo = .none
    ) -> BondID {
        guard let firstMolecule = document.molecules.firstIndex(where: { $0.atom(first) != nil }),
              let secondMolecule = document.molecules.firstIndex(where: { $0.atom(second) != nil }) else {
            return BondID()
        }
        var index = firstMolecule
        if firstMolecule != secondMolecule {
            index = merge(&document, otherIndex: secondMolecule, into: firstMolecule)
        }
        if let existing = document.molecules[index].bond(between: first, and: second) {
            return existing.id
        }
        let bond = Bond(a: first, b: second, order: order, stereo: stereo)
        document.molecules[index].bonds.append(bond)
        return bond.id
    }

    /// Folds one molecule into another without moving any atom. Arrows that
    /// referenced the removed molecule now point at the survivor.
    @discardableResult
    static func merge(_ document: inout Document, otherIndex: Int, into keepIndex: Int) -> Int {
        guard otherIndex != keepIndex,
              document.molecules.indices.contains(otherIndex),
              document.molecules.indices.contains(keepIndex) else { return keepIndex }
        let keepID = document.molecules[keepIndex].id
        let otherID = document.molecules[otherIndex].id
        let targetOrigin = document.molecules[keepIndex].origin
        var other = document.molecules[otherIndex]
        let shift = other.origin - targetOrigin
        for index in other.atoms.indices {
            other.atoms[index].localPosition += shift
        }
        document.molecules[keepIndex].atoms.append(contentsOf: other.atoms)
        document.molecules[keepIndex].bonds.append(contentsOf: other.bonds)
        document.molecules.remove(at: otherIndex)
        for index in document.arrows.indices {
            if document.arrows[index].source == otherID { document.arrows[index].source = keepID }
            if document.arrows[index].product == otherID { document.arrows[index].product = keepID }
        }
        guard let newIndex = document.moleculeIndex(keepID) else { return 0 }
        return newIndex
    }

    static func deleteAtom(_ document: Document, _ atomID: AtomID) -> Document {
        DocumentEngine.deleteAtom(document, atom: atomID)
    }

    static func deleteBond(_ document: Document, _ bondID: BondID) -> Document {
        DocumentEngine.deleteBond(document, bond: bondID)
    }

    /// Removes an unlabelled atom that has no bonds, then splits what is left.
    static func prune(_ document: Document) -> Document {
        var document = document
        for index in document.molecules.indices {
            let molecule = document.molecules[index]
            document.molecules[index].atoms.removeAll { atom in
                atom.tokens == nil && molecule.degree(of: atom.id) == 0
            }
        }
        return DocumentEngine.normalize(document)
    }

    static func split(_ document: Document) -> Document {
        DocumentEngine.normalize(document)
    }

    static func cycleBondOrder(_ document: Document, _ bondID: BondID) -> Document {
        guard let molecule = document.molecule(containing: bondID),
              let index = document.moleculeIndex(molecule.id),
              let position = document.molecules[index].bonds.firstIndex(where: { $0.id == bondID }) else {
            return document
        }
        var document = document
        var bond = document.molecules[index].bonds[position]
        bond.order = bond.order.nextCycled
        bond.stereo = .none
        document.molecules[index].bonds[position] = bond
        return document
    }

    // MARK: - Rings

    struct RingInfo {
        var ids: [AtomID]
        var polygon: [Point2D]
        var center: Point2D
    }

    static func rings(_ document: Document) -> [RingInfo] {
        document.molecules.flatMap { molecule -> [RingInfo] in
            molecule.rings().compactMap { ids in
                let polygon = molecule.worldPolygon(ids)
                guard polygon.count == ids.count, polygon.count >= 3 else { return nil }
                return RingInfo(ids: ids, polygon: polygon, center: Point2D.centroid(of: polygon))
            }
        }
    }
}

/// Pure geometry shared by hit testing, plans, and the pen.
enum EditorGeometry {
    static let twoPi = Double.pi * 2
    /// The prototype's 34-unit geometry rebased to the 36-point bond length.
    static let structuralScale = DocumentEngine.bondLength / 34.0

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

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
        let value = angle.truncatingRemainder(dividingBy: twoPi)
        return value < 0 ? value + twoPi : value
    }

    static func point(_ origin: Point2D, angle: Double, length: Double) -> Point2D {
        Point2D(x: origin.x + length * cos(angle), y: origin.y + length * sin(angle))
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
                if best == nil || score < best!.score {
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
            if candidate > gap {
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

        var first = directions.ideal.map(at).sorted { room($0) > room($1) }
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
        rest.sort {
            angleDifference($0.angle, first[0].angle) < angleDifference($1.angle, first[0].angle)
        }
        return (first + rest).filter { open($0) > 7 * structuralScale }
    }

    // MARK: - Hit

    static func hit(_ document: Document, at point: Point2D, zoom: Double, placement: Placement) -> EditorHit {
        if let atom = nearestAtom(document, to: point, within: 11 / zoom) {
            return .atom(atom.id)
        }
        if let hit = nearestBond(document, to: point, within: 6 / zoom, interiorOnly: false) {
            return .bond(hit.bond.id)
        }
        if let ring = ring(at: point, in: document) {
            return .ring(ring)
        }

        if let handle = reactionHandleHit(document, at: point) {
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

    static func reactionHandleHit(_ document: Document, at point: Point2D) -> MoleculeID? {
        for molecule in document.molecules where !molecule.atoms.isEmpty {
            if DocumentEngine.reactionHandleFrame(for: molecule).contains(point) {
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
