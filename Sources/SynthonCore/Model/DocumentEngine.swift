import Foundation

public enum RingAttachment: Hashable, Sendable {
    case standalone
    case attached(atom: AtomID, direction: Point2D)
    case fused(bond: BondID)
}

public enum DocumentEngine {
    public static let bondLength: Double = 36
    public static let atomHitRadius: Double = 12
    public static let bondHitRadius: Double = 6
    public static let defaultSnap: Double = 14
    public static let chainSnap: Double = 18

    public static func reactionHandleFrame(for molecule: Molecule) -> BoundingBox {
        let box = molecule.boundingBox
        return BoundingBox(
            minX: box.maxX + 6,
            minY: box.midY - 10,
            maxX: box.maxX + 40,
            maxY: box.midY + 10
        )
    }

    public static func hitTest(
        _ document: Document,
        at point: Point2D,
        layout: SchemeLayout? = nil
    ) -> HitTarget {
        for molecule in document.molecules where !molecule.atoms.isEmpty {
            if let atom = molecule.atomNear(point, within: atomHitRadius) {
                return .atom(atom.id)
            }
            if let bond = molecule.bondNear(point, within: bondHitRadius) {
                return .bond(bond.id)
            }
            if reactionHandleFrame(for: molecule).contains(point) {
                return .reactionHandle(molecule.id)
            }
        }

        let resolved = layout ?? SchemeAutoLayout.layout(document).layout
        for arrow in document.arrows {
            guard let geometry = resolved.arrows[arrow.id] else { continue }
            let box = BoundingBox(
                minX: min(geometry.start.x, geometry.end.x) - 8,
                minY: geometry.start.y - 34,
                maxX: max(geometry.start.x, geometry.end.x) + 8,
                maxY: geometry.start.y + 34
            )
            if box.contains(point) { return .reactionArrow(arrow.id) }
        }

        return .empty
    }

    public static func addBond(
        _ document: Document,
        from start: Point2D,
        to end: Point2D,
        order: BondOrder = .single,
        stereo: BondStereo = .none,
        snapRadius: Double = defaultSnap
    ) -> Document {
        var document = document
        let startHit = atomHit(in: document, near: start, within: snapRadius)
        let startPoint = startHit?.point ?? start
        let moleculeIndex = startHit?.moleculeIndex

        guard let index = moleculeIndex else {
            guard startPoint.distance(to: end) > 4 else { return document }
            var molecule = Molecule(origin: startPoint)
            let first = Atom(localPosition: .zero)
            let second = Atom(localPosition: end - startPoint)
            molecule.atoms = [first, second]
            molecule.bonds = [Bond(a: first.id, b: second.id, order: order, stereo: stereo)]
            document.molecules.append(molecule)
            return document
        }

        var molecule = document.molecules[index]
        var startAtom = startHit?.atomID
        var endAtom: AtomID?

        if let hit = atomHit(in: molecule, near: end, within: snapRadius), hit.atomID != startAtom {
            endAtom = hit.atomID
        }

        if startAtom == nil {
            startAtom = appendAtom(to: &molecule, world: startPoint)
        }
        if endAtom == nil {
            guard startPoint.distance(to: end) > 4 else { return document }
            endAtom = appendAtom(to: &molecule, world: end)
        }

        guard let first = startAtom, let second = endAtom else { return document }
        if molecule.bond(between: first, and: second) == nil {
            molecule.bonds.append(Bond(a: first, b: second, order: order, stereo: stereo))
        }
        document.molecules[index] = molecule
        return document
    }

    public static func addStandardBond(_ document: Document, at point: Point2D) -> Document {
        let end = point + Point2D(x: cos(Double.pi / 6), y: -sin(Double.pi / 6)) * bondLength
        return addBond(document, from: point, to: end)
    }

    /// The most open chemical direction around an atom: as close to the ideal
    /// 120-degree angle as its existing bonds allow. A 180-degree colinear
    /// sprout is never chosen. An isolated atom sprouts up-right.
    public static func idealSproutDirection(
        for atomID: AtomID,
        in document: Document
    ) -> Point2D? {
        guard let molecule = document.molecule(containing: atomID),
              let position = molecule.worldPosition(of: atomID) else { return nil }

        let incident: [Point2D] = molecule.bonds.compactMap { bond in
            guard bond.a == atomID || bond.b == atomID,
                  let otherID = bond.other(than: atomID),
                  let other = molecule.worldPosition(of: otherID) else { return nil }
            let direction = (other - position).normalized()
            return direction == .zero ? nil : direction
        }
        guard !incident.isEmpty else {
            return Point2D(x: cos(-Double.pi / 6), y: sin(-Double.pi / 6))
        }

        var candidates: [Point2D] = (0..<12).map { index in
            let angle = Double(index) * Double.pi / 6
            return Point2D(x: cos(angle), y: sin(angle))
        }
        for direction in incident {
            candidates.append(direction.rotated(by: 2 * Double.pi / 3))
            candidates.append(direction.rotated(by: -2 * Double.pi / 3))
        }

        let centroid = molecule.centroid()
        let outward = (position - centroid).normalized()
        let ideal = 2 * Double.pi / 3
        var best: (direction: Point2D, score: Double, outward: Double)?

        for candidate in candidates {
            let unit = candidate.normalized()
            guard unit != .zero else { continue }
            let largestOverlap = incident
                .map { Point2D.angleBetween(unit, $0) }
                .min() ?? .pi
            guard largestOverlap >= Double.pi / 6 else { continue }
            let score = -abs(largestOverlap - ideal)
            let outwardDot = unit.dot(outward)
            if let current = best {
                if score > current.score + 1e-9
                    || (abs(score - current.score) <= 1e-9 && outwardDot > current.outward + 1e-9) {
                    best = (unit, score, outwardDot)
                }
            } else {
                best = (unit, score, outwardDot)
            }
        }
        return best?.direction
    }

    public static func sproutBond(_ document: Document, atom atomID: AtomID) -> Document {
        guard let molecule = document.molecule(containing: atomID),
              let start = molecule.worldPosition(of: atomID),
              let direction = idealSproutDirection(for: atomID, in: document) else {
            return document
        }
        return addBond(document, from: start, to: start + direction * bondLength)
    }

    public static func addChain(
        _ document: Document,
        points: [Point2D],
        order: BondOrder = .single,
        snapRadius: Double = chainSnap
    ) -> Document {
        guard points.count >= 2 else { return document }
        var document = document
        var moleculeIndex: Int
        var currentAtom: AtomID

        if let hit = atomHit(in: document, near: points[0], within: snapRadius) {
            moleculeIndex = hit.moleculeIndex
            currentAtom = hit.atomID
        } else {
            var molecule = Molecule(origin: points[0])
            let atom = Atom(localPosition: .zero)
            molecule.atoms = [atom]
            document.molecules.append(molecule)
            moleculeIndex = document.molecules.count - 1
            currentAtom = atom.id
        }

        for point in points.dropFirst() {
            guard let currentWorld = document.molecules[moleculeIndex].worldPosition(of: currentAtom) else { break }
            if point.distance(to: currentWorld) < 4 { continue }

            var nextAtom: AtomID?
            if let hit = atomHit(in: document, near: point, within: snapRadius), hit.atomID != currentAtom {
                if hit.moleculeIndex != moleculeIndex {
                    moleculeIndex = merge(&document, molecule: hit.moleculeIndex, into: moleculeIndex)
                }
                nextAtom = hit.atomID
            }
            if nextAtom == nil {
                var molecule = document.molecules[moleculeIndex]
                nextAtom = appendAtom(to: &molecule, world: point)
                document.molecules[moleculeIndex] = molecule
            }
            guard let next = nextAtom else { break }
            if document.molecules[moleculeIndex].bond(between: currentAtom, and: next) == nil {
                document.molecules[moleculeIndex].bonds.append(Bond(a: currentAtom, b: next, order: order))
            }
            currentAtom = next
        }

        document.removeDanglingArrows()
        return document
    }

    public static func addRing(
        _ document: Document,
        at center: Point2D,
        size: Int,
        aromatic: Bool = false,
        attachment: RingAttachment = .standalone
    ) -> Document {
        let sides = min(16, max(3, size))
        var document = document

        switch attachment {
        case .standalone:
            let polygon = RingGeometry.standalonePolygon(center: center, size: sides)
            var molecule = Molecule(origin: center)
            molecule.atoms = polygon.map {
                Atom(localPosition: $0 - center)
            }
            for index in 0..<sides {
                let next = (index + 1) % sides
                molecule.bonds.append(Bond(a: molecule.atoms[index].id, b: molecule.atoms[next].id))
            }
            if aromatic { applyAlternatingBonds(molecule: &molecule, bondIDs: molecule.bonds.map(\.id), startingDouble: true) }
            document.molecules.append(molecule)

        case .attached(let anchorID, let direction):
            guard let index = document.molecules.firstIndex(where: { $0.atom(anchorID) != nil }),
                  let anchor = document.molecules[index].worldPosition(of: anchorID) else { return document }
            var molecule = document.molecules[index]
            var unit = direction.normalized()
            if unit == .zero {
                let relative = anchor - molecule.centroid()
                unit = relative.normalized() == .zero ? Point2D(x: 1, y: 0) : relative.normalized()
            }
            let polygon = RingGeometry.attachedPolygon(anchor: anchor, direction: unit, size: sides)
            let ringAtoms = polygon.map { appendAtom(to: &molecule, world: $0) }
            molecule.bonds.append(Bond(a: anchorID, b: ringAtoms[0]))
            var ringBondIDs: [BondID] = []
            for position in 0..<sides {
                let next = (position + 1) % sides
                let bond = Bond(a: ringAtoms[position], b: ringAtoms[next])
                molecule.bonds.append(bond)
                ringBondIDs.append(bond.id)
            }
            if aromatic { applyAlternatingBonds(molecule: &molecule, bondIDs: ringBondIDs, startingDouble: true) }
            document.molecules[index] = molecule

        case .fused(let bondID):
            guard let index = document.molecules.firstIndex(where: { $0.bond(bondID) != nil }) else { return document }
            var molecule = document.molecules[index]
            guard let bond = molecule.bond(bondID),
                  let a = molecule.worldPosition(of: bond.a),
                  let b = molecule.worldPosition(of: bond.b) else { return document }
            let outward = outwardNormal(for: bond, in: molecule)
            let polygon = RingGeometry.fusedPolygon(a: a, b: b, size: sides, outward: outward)
            guard polygon.count == sides else { return document }
            let newAtoms = polygon.dropFirst(2).map { vertex -> AtomID in
                if let existing = molecule.atomNear(vertex, within: chainSnap),
                   existing.id != bond.a,
                   existing.id != bond.b {
                    return existing.id
                }
                return appendAtom(to: &molecule, world: vertex)
            }
            var ringBondIDs: [BondID] = []
            var previous = bond.b
            for atom in newAtoms + [bond.a] where atom != previous {
                if let existingBond = molecule.bond(between: previous, and: atom) {
                    ringBondIDs.append(existingBond.id)
                } else {
                    let newBond = Bond(a: previous, b: atom)
                    molecule.bonds.append(newBond)
                    ringBondIDs.append(newBond.id)
                }
                previous = atom
            }
            if aromatic {
                // Include the shared bond so its phase decides the new ring's
                // alternation: bonds adjacent to a double shared bond stay single.
                applyAlternatingBonds(
                    molecule: &molecule,
                    bondIDs: [bondID] + ringBondIDs,
                    startingDouble: true
                )
            }
            document.molecules[index] = molecule
        }

        return document
    }

    public static func outwardNormal(for bond: Bond, in molecule: Molecule) -> Point2D {
        guard let a = molecule.worldPosition(of: bond.a),
              let b = molecule.worldPosition(of: bond.b) else { return Point2D(x: 0, y: -1) }
        let midpoint = Point2D.midpoint(a, b)
        if let ringCenter = molecule.ringCenter(for: bond.id) {
            let away = (midpoint - ringCenter).normalized()
            if away != .zero { return away }
        }
        let away = (midpoint - molecule.centroid()).normalized()
        if away != .zero { return away }
        let direction = (b - a).normalized()
        return Point2D(x: -direction.y, y: direction.x)
    }

    public static func aromatize(_ document: Document, ring: [AtomID]) -> Document {
        guard ring.count >= 3,
              var molecule = document.molecules.first(where: { candidate in
                  ring.allSatisfy { candidate.atom($0) != nil }
              }) else { return document }
        let pairs = zip(ring, ring.dropFirst() + [ring[0]])
        let bonds = pairs.compactMap { molecule.bond(between: $0.0, and: $0.1) }
        guard bonds.count == ring.count else { return document }

        let doubles = bonds.enumerated().filter { $0.element.order == .double }.map(\.offset)
        let alternatingTriple = bonds.count % 2 == 0
            && doubles.count == bonds.count / 2
            && Set(doubles.map { $0 % 2 }).count == 1

        for (index, bond) in bonds.enumerated() {
            guard let position = molecule.bonds.firstIndex(where: { $0.id == bond.id }) else { continue }
            if alternatingTriple {
                molecule.bonds[position].order = .single
            } else {
                let parity = doubles.first.map { $0 % 2 } ?? 0
                molecule.bonds[position].order = index % 2 == parity ? .double : .single
            }
        }
        return document.replacing(molecule)
    }

    public static func aromatizeRing(_ document: Document, containing atomID: AtomID) -> Document {
        guard let molecule = document.molecule(containing: atomID),
              let ring = molecule.ring(containing: atomID, size: 6) else { return document }
        return aromatize(document, ring: ring)
    }

    public static func cycleBondOrder(_ document: Document, bond bondID: BondID) -> Document {
        guard let index = document.molecules.firstIndex(where: { $0.bond(bondID) != nil }),
              let position = document.molecules[index].bonds.firstIndex(where: { $0.id == bondID }) else { return document }
        var document = document
        var bond = document.molecules[index].bonds[position]
        bond.order = bond.order.nextCycled
        if bond.order != .single { bond.stereo = .none }
        document.molecules[index].bonds[position] = bond
        return document
    }

    public static func setBondOrder(_ document: Document, bond bondID: BondID, order: BondOrder) -> Document {
        guard let index = document.molecules.firstIndex(where: { $0.bond(bondID) != nil }),
              let position = document.molecules[index].bonds.firstIndex(where: { $0.id == bondID }) else { return document }
        var document = document
        document.molecules[index].bonds[position].order = order
        if order != .single {
            document.molecules[index].bonds[position].stereo = .none
        }
        return document
    }

    public static func setBondStereo(_ document: Document, bond bondID: BondID, stereo: BondStereo) -> Document {
        guard let index = document.molecules.firstIndex(where: { $0.bond(bondID) != nil }),
              let position = document.molecules[index].bonds.firstIndex(where: { $0.id == bondID }) else { return document }
        var document = document
        var bond = document.molecules[index].bonds[position]
        bond.stereo = stereo
        if stereo != .none { bond.order = .single }
        document.molecules[index].bonds[position] = bond
        return document
    }

    public static func setAtomTokens(_ document: Document, atom atomID: AtomID, tokens: [String]?) -> Document {
        guard let moleculeIndex = document.molecules.firstIndex(where: { $0.atom(atomID) != nil }),
              let atomIndex = document.molecules[moleculeIndex].atomIndex(atomID) else { return document }
        var document = document
        document.molecules[moleculeIndex].atoms[atomIndex].tokens = tokens
        return document
    }

    public static func deleteAtom(_ document: Document, atom atomID: AtomID) -> Document {
        var document = document
        guard let index = document.molecules.firstIndex(where: { $0.atom(atomID) != nil }) else { return document }
        document.molecules[index].atoms.removeAll { $0.id == atomID }
        document.molecules[index].bonds.removeAll { $0.a == atomID || $0.b == atomID }
        document.molecules = document.molecules.flatMap(splitDisconnected)
        document.removeDanglingArrows()
        return document
    }

    public static func deleteBond(_ document: Document, bond bondID: BondID) -> Document {
        cut(document, bonds: [bondID])
    }

    /// Splits every molecule into connected components and drops arrows whose
    /// endpoints no longer exist. Drawing code uses this after erasing.
    public static func normalize(_ document: Document) -> Document {
        var document = document
        document.molecules = document.molecules.flatMap(splitDisconnected)
        document.removeDanglingArrows()
        return document
    }

    public static func cut(_ document: Document, bonds bondIDs: [BondID]) -> Document {
        let targets = Set(bondIDs)
        guard !targets.isEmpty else { return document }
        var document = document
        for index in document.molecules.indices {
            document.molecules[index].bonds.removeAll { targets.contains($0.id) }
        }
        document.molecules = document.molecules.flatMap(splitDisconnected)
        document.removeDanglingArrows()
        return document
    }

    public static func moveAtom(_ document: Document, atom atomID: AtomID, to world: Point2D) -> Document {
        guard let moleculeIndex = document.molecules.firstIndex(where: { $0.atom(atomID) != nil }),
              let atomIndex = document.molecules[moleculeIndex].atomIndex(atomID) else { return document }
        var document = document
        document.molecules[moleculeIndex].atoms[atomIndex].localPosition =
            world - document.molecules[moleculeIndex].origin
        return document
    }

    public static func moveMolecule(_ document: Document, molecule moleculeID: MoleculeID, by delta: Point2D) -> Document {
        guard let index = document.moleculeIndex(moleculeID) else { return document }
        var document = document
        document.molecules[index].origin += delta
        return document
    }

    public static func createReactionStep(
        _ document: Document,
        from source: MoleculeID,
        reagentTop: String = "",
        reagentBottom: String = ""
    ) -> (document: Document, arrow: ReactionID?) {
        guard let sourceMolecule = document.molecule(source) else { return (document, nil) }
        var document = document
        var product = clone(sourceMolecule)
        product.origin = sourceMolecule.origin
            + Point2D(x: sourceMolecule.boundingBox.width + 160, y: 0)
        let arrow = ReactionArrow(
            source: source,
            product: product.id,
            reagentTop: reagentTop,
            reagentBottom: reagentBottom
        )
        document.molecules.append(product)
        document.arrows.append(arrow)
        document = SchemeAutoLayout.layout(document).document
        return (document, arrow.id)
    }

    public static func updateReagents(
        _ document: Document,
        arrow arrowID: ReactionID,
        top: String,
        bottom: String
    ) -> Document {
        guard let index = document.arrows.firstIndex(where: { $0.id == arrowID }) else { return document }
        var document = document
        document.arrows[index].reagentTop = top
        document.arrows[index].reagentBottom = bottom
        return SchemeAutoLayout.layout(document).document
    }

    public static func clone(_ molecule: Molecule) -> Molecule {
        var idMap: [AtomID: AtomID] = [:]
        let atoms = molecule.atoms.map { atom -> Atom in
            let copy = Atom(
                lineage: atom.lineage,
                tokens: atom.tokens,
                localPosition: atom.localPosition,
                charge: atom.charge
            )
            idMap[atom.id] = copy.id
            return copy
        }
        let bonds = molecule.bonds.compactMap { bond -> Bond? in
            guard let a = idMap[bond.a], let b = idMap[bond.b] else { return nil }
            return Bond(
                a: a,
                b: b,
                order: bond.order,
                stereo: bond.stereo,
                lineage: bond.lineage
            )
        }
        return Molecule(lineage: LineageID(), atoms: atoms, bonds: bonds, origin: molecule.origin)
    }

    private static func applyAlternatingBonds(
        molecule: inout Molecule,
        bondIDs: [BondID],
        startingDouble: Bool
    ) {
        for (index, bondID) in bondIDs.enumerated() {
            guard let position = molecule.bonds.firstIndex(where: { $0.id == bondID }) else { continue }
            let isDouble = startingDouble && index % 2 == 0
            molecule.bonds[position].order = isDouble ? .double : .single
        }
    }

    private static func appendAtom(
        to molecule: inout Molecule,
        world: Point2D
    ) -> AtomID {
        let atom = Atom(localPosition: molecule.localPoint(fromWorld: world))
        molecule.atoms.append(atom)
        return atom.id
    }

    /// Folds `otherIndex` into `targetIndex`, rebasing local coordinates so the
    /// merged molecule keeps every atom at its current world position.
    private static func merge(_ document: inout Document, molecule otherIndex: Int, into targetIndex: Int) -> Int {
        guard otherIndex != targetIndex else { return targetIndex }
        let targetOrigin = document.molecules[targetIndex].origin
        var other = document.molecules[otherIndex]
        let shift = other.origin - targetOrigin
        for index in other.atoms.indices {
            other.atoms[index].localPosition += shift
        }
        document.molecules[targetIndex].atoms.append(contentsOf: other.atoms)
        document.molecules[targetIndex].bonds.append(contentsOf: other.bonds)
        document.molecules.remove(at: otherIndex)
        return otherIndex < targetIndex ? targetIndex - 1 : targetIndex
    }

    private static func atomHit(
        in document: Document,
        near point: Point2D,
        within radius: Double
    ) -> (moleculeIndex: Int, atomID: AtomID, point: Point2D)? {
        for (index, molecule) in document.molecules.enumerated() {
            if let atom = molecule.atomNear(point, within: radius) {
                return (index, atom.id, molecule.worldPosition(of: atom))
            }
        }
        return nil
    }

    private static func atomHit(
        in molecule: Molecule,
        near point: Point2D,
        within radius: Double
    ) -> (atomID: AtomID, point: Point2D)? {
        guard let atom = molecule.atomNear(point, within: radius) else { return nil }
        return (atom.id, molecule.worldPosition(of: atom))
    }

    private static func splitDisconnected(_ molecule: Molecule) -> [Molecule] {
        guard !molecule.atoms.isEmpty else { return [] }
        var visited = Set<AtomID>()
        var components: [[AtomID]] = []

        for atom in molecule.atoms where !visited.contains(atom.id) {
            var component: [AtomID] = []
            var queue = [atom.id]
            visited.insert(atom.id)
            while let current = queue.popLast() {
                component.append(current)
                for neighbor in molecule.neighbors(of: current) where !visited.contains(neighbor) {
                    visited.insert(neighbor)
                    queue.append(neighbor)
                }
            }
            components.append(component)
        }

        guard components.count > 1 else { return [molecule] }

        return components.enumerated().map { index, component in
            let ids = Set(component)
            let atoms = molecule.atoms.filter { ids.contains($0.id) }
            let bonds = molecule.bonds.filter { ids.contains($0.a) && ids.contains($0.b) }
            return Molecule(
                id: index == 0 ? molecule.id : MoleculeID(),
                lineage: index == 0 ? molecule.lineage : LineageID(),
                atoms: atoms,
                bonds: bonds,
                origin: molecule.origin,
                name: index == 0 ? molecule.name : nil
            )
        }
    }
}

private extension Document {
    func replacing(_ molecule: Molecule) -> Document {
        var document = self
        document.replace(molecule)
        return document
    }

    mutating func removeDanglingArrows() {
        let ids = Set(molecules.map(\.id))
        arrows.removeAll { !ids.contains($0.source) || !ids.contains($0.product) }
    }
}
