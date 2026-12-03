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
        guard let atom = atom(atomID), let valence = atom.kind.valence else { return 0 }
        return max(0, valence - bondOrderSum(for: atomID))
    }

    public func neighborDirection(for atomID: AtomID) -> HorizontalDirection? {
        let neighbors = self.neighbors(of: atomID)
        guard neighbors.count == 1,
              let current = atom(atomID),
              let neighbor = atom(neighbors[0]) else { return nil }
        let delta = neighbor.localPosition.x - current.localPosition.x
        if abs(delta) < 1e-6 { return HorizontalDirection.none }
        return delta < 0 ? .left : .right
    }

    public func displayLabel(for atomID: AtomID) -> String {
        guard let atom = atom(atomID) else { return "" }
        switch atom.kind {
        case .group(let group):
            return group.text
        case .element(let element):
            let hasBonds = degree(of: atomID) > 0
            return element.displayLabel(
                hydrogenCount: hydrogenCount(for: atomID),
                neighborDirection: neighborDirection(for: atomID),
                isExplicit: atom.isExplicitLabel,
                hasBonds: hasBonds
            )
        }
    }

    public func chargeLabel(for atomID: AtomID) -> String {
        guard let charge = atom(atomID)?.charge, charge != 0 else { return "" }
        let magnitude = abs(charge) == 1 ? "" : "\(abs(charge))"
        return magnitude + (charge > 0 ? "+" : "−")
    }

    /// Keeps the heteroatom glyph on the bond axis instead of centring the whole
    /// multi-character label on the atom. `measure` returns the rendered width of
    /// a string in the caller's font.
    public func labelAxisOffset(
        for atomID: AtomID,
        measure: (String) -> Double
    ) -> Double {
        guard let atom = atom(atomID),
              case .element(let element) = atom.kind,
              let direction = neighborDirection(for: atomID) else { return 0 }
        let label = displayLabel(for: atomID) + chargeLabel(for: atomID)
        let delta = max(0, (measure(label) - measure(element.symbol)) / 2)
        switch direction {
        case .left: return delta
        case .right: return -delta
        case .none: return 0
        }
    }

    public func rings(maxLength: Int = 16) -> [[AtomID]] {
        let index = Dictionary(uniqueKeysWithValues: atoms.enumerated().map { ($1.id, $0) })
        var adjacency: [AtomID: [AtomID]] = [:]
        for atom in atoms { adjacency[atom.id] = [] }
        for bond in bonds {
            adjacency[bond.a, default: []].append(bond.b)
            adjacency[bond.b, default: []].append(bond.a)
        }

        var found: [[AtomID]] = []
        var seen = Set<Set<AtomID>>()

        for start in atoms {
            guard let startIndex = index[start.id] else { continue }
            var path: [AtomID] = [start.id]
            var visited: Set<AtomID> = [start.id]

            func walk(_ current: AtomID) {
                for next in adjacency[current] ?? [] {
                    if next == start.id {
                        if path.count >= 3, path.count <= maxLength {
                            let key = Set(path)
                            if seen.insert(key).inserted { found.append(path) }
                        }
                        continue
                    }
                    guard let nextIndex = index[next],
                          nextIndex > startIndex,
                          !visited.contains(next),
                          path.count < maxLength else { continue }
                    visited.insert(next)
                    path.append(next)
                    walk(next)
                    path.removeLast()
                    visited.remove(next)
                }
            }

            walk(start.id)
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
        rings().sorted { $0.count < $1.count }.first { ring in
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
