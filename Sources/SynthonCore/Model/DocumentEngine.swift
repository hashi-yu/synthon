import Foundation

public enum RingAttachment: Hashable, Sendable {
    case standalone
    case attached(atom: AtomID, direction: Point2D)
    case fused(bond: BondID)
}

public enum DocumentEngine {
    public static let bondLength: Double = 36
    public static let prototypeBondLength: Double = 34
    /// Scale the prototype's structural distances to the 36-point bond length.
    public static var structuralScale: Double { bondLength / prototypeBondLength }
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
        clone(molecule, atoms: Set(molecule.atoms.map(\.id)))
    }

    /// Clones `atoms` and the bonds with both ends in it. A whole-molecule
    /// clone goes through the same construction in the molecule's atom order.
    public static func clone(_ molecule: Molecule, atoms selected: Set<AtomID>) -> Molecule {
        var idMap: [AtomID: AtomID] = [:]
        let atoms = molecule.atoms.filter { selected.contains($0.id) }.map { atom -> Atom in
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
