import Foundation

public struct Molecule: Identifiable, Codable, Hashable, Sendable {
    public var id: MoleculeID
    public var lineage: LineageID
    public var atoms: [Atom]
    public var bonds: [Bond]
    public var origin: Point2D
    public var name: String?

    public init(
        id: MoleculeID = MoleculeID(),
        lineage: LineageID = LineageID(),
        atoms: [Atom] = [],
        bonds: [Bond] = [],
        origin: Point2D = .zero,
        name: String? = nil
    ) {
        self.id = id
        self.lineage = lineage
        self.atoms = atoms
        self.bonds = bonds
        self.origin = origin
        self.name = name
    }

    public func atom(_ id: AtomID) -> Atom? {
        atoms.first { $0.id == id }
    }

    public func atomIndex(_ id: AtomID) -> Int? {
        atoms.firstIndex { $0.id == id }
    }

    public func bond(_ id: BondID) -> Bond? {
        bonds.first { $0.id == id }
    }

    public func bond(between first: AtomID, and second: AtomID) -> Bond? {
        bonds.first { $0.connects(first, second) }
    }

    public func worldPosition(of atomID: AtomID) -> Point2D? {
        atom(atomID).map { $0.localPosition + origin }
    }

    public func worldPosition(of atom: Atom) -> Point2D {
        atom.localPosition + origin
    }

    public func localPoint(fromWorld point: Point2D) -> Point2D {
        point - origin
    }

    public func localBoundingBox() -> BoundingBox {
        BoundingBox(points: atoms.map(\.localPosition))
    }

    public var boundingBox: BoundingBox {
        localBoundingBox().translated(by: origin)
    }

    public func neighbors(of atomID: AtomID) -> [AtomID] {
        bonds.compactMap { $0.other(than: atomID) }
    }

    public func bondOrderSum(for atomID: AtomID) -> Int {
        bonds.reduce(0) { total, bond in
            bond.a == atomID || bond.b == atomID ? total + bond.order.rawValue : total
        }
    }

    public func degree(of atomID: AtomID) -> Int {
        bonds.reduce(0) { $0 + (($1.a == atomID || $1.b == atomID) ? 1 : 0) }
    }

    public func hydrogenCount(for atomID: AtomID) -> Int {
        guard let atom = atom(atomID),
              let head = atom.tokens?.first,
              let valence = Chemistry.valence[head] else { return 0 }
        return max(0, valence - bondOrderSum(for: atomID))
    }

    /// The token label as plain text, with implicit hydrogens resolved. Used by
    /// tests and by callers that need a single string.
    public func labelText(for atomID: AtomID) -> String {
        guard let layout = labelLayout(for: atomID) else { return "" }
        return layout.groups.map { $0.text + $0.sub }.joined()
    }

    /// The label prepared for drawing: groups, subscripts, reversal, and the
    /// red-overflow check.
    public func labelLayout(for atomID: AtomID) -> LabelLayout? {
        guard let atom = atom(atomID) else { return nil }
        let neighborAtoms = neighbors(of: atomID).compactMap { self.atom($0) }
        let dx = neighborAtoms.reduce(0.0) { $0 + ($1.localPosition.x - atom.localPosition.x) }
        return Chemistry.groups(
            tokens: atom.tokens,
            orderSum: bondOrderSum(for: atomID),
            neighborDX: dx,
            hasNeighbor: !neighborAtoms.isEmpty
        )
    }

    public func chargeLabel(for atomID: AtomID) -> String {
        guard let charge = atom(atomID)?.charge, charge != 0 else { return "" }
        let magnitude = abs(charge) == 1 ? "" : "\(abs(charge))"
        return magnitude + (charge > 0 ? "+" : "−")
    }

    /// The prototype's ring discovery: for each bond, the shortest alternate
    /// path between its ends, up to eight steps deep, deduplicated by atom set.
    /// The path is rebuilt backwards from the bond's second atom, so its order
    /// matches the reference traversal that ring clicks and double-bond phases
    /// depend on.
    public func rings(maxLength: Int = 16) -> [[AtomID]] {
        var adjacency: [AtomID: [AtomID]] = [:]
        for atom in atoms { adjacency[atom.id] = [] }
        for bond in bonds {
            adjacency[bond.a, default: []].append(bond.b)
            adjacency[bond.b, default: []].append(bond.a)
        }

        var found: [[AtomID]] = []
        var seen = Set<Set<AtomID>>()

        for bond in bonds {
            var previous: [AtomID: AtomID] = [:]
            var queue: [AtomID] = [bond.a]
            var reached = false
            for _ in 0..<8 {
                if queue.isEmpty || reached { break }
                var next: [AtomID] = []
                search: for current in queue {
                    for neighbour in adjacency[current] ?? [] {
                        if current == bond.a && neighbour == bond.b { continue }
                        if neighbour == bond.a || previous[neighbour] != nil { continue }
                        previous[neighbour] = current
                        if neighbour == bond.b {
                            reached = true
                            break search
                        }
                        next.append(neighbour)
                    }
                }
                queue = next
            }
            guard reached else { continue }

            var path: [AtomID] = []
            var cursor: AtomID? = bond.b
            while let id = cursor {
                path.append(id)
                if id == bond.a { break }
                cursor = previous[id]
            }
            guard path.count >= 3, path.count <= maxLength else { continue }
            if seen.insert(Set(path)).inserted { found.append(path) }
        }
        return found
    }

    public func sixMemberedRings() -> [[AtomID]] {
        rings(maxLength: 6).filter { $0.count == 6 }
    }

    public func ring(containing atomID: AtomID, size: Int? = nil) -> [AtomID]? {
        rings(maxLength: max(size ?? 16, 3)).first {
            $0.contains(atomID) && (size == nil || $0.count == size)
        }
    }

    public func ring(containing bondID: BondID) -> [AtomID]? {
        rings().first { ring in
            zip(ring, ring.dropFirst() + [ring[0]]).contains { pair in
                bond(between: pair.0, and: pair.1)?.id == bondID
            }
        }
    }

    public func worldPolygon(_ ring: [AtomID]) -> [Point2D] {
        ring.compactMap { worldPosition(of: $0) }
    }

    public func ringCenter(for bondID: BondID) -> Point2D? {
        guard let ring = ring(containing: bondID) else { return nil }
        return Point2D.centroid(of: worldPolygon(ring))
    }

    public func inwardNormal(for bondID: BondID) -> Point2D {
        guard let bond = bond(bondID),
              let a = worldPosition(of: bond.a),
              let b = worldPosition(of: bond.b) else { return Point2D(x: 0, y: 1) }
        let direction = (b - a).normalized()
        var normal = Point2D(x: -direction.y, y: direction.x)
        if let center = ringCenter(for: bondID) {
            let midpoint = Point2D.midpoint(a, b)
            if normal.dot(center - midpoint) < 0 { normal = -normal }
        }
        return normal
    }

    public func centroid() -> Point2D {
        Point2D.centroid(of: atoms.map { $0.localPosition + origin })
    }

    public func atomNear(_ point: Point2D, within radius: Double) -> Atom? {
        atoms.first { worldPosition(of: $0).distance(to: point) <= radius }
    }

    public func bondNear(_ point: Point2D, within radius: Double) -> Bond? {
        bonds.first { bond in
            guard let a = worldPosition(of: bond.a), let b = worldPosition(of: bond.b) else { return false }
            return Point2D.pointToSegmentDistance(point, a, b) <= radius
        }
    }
}
