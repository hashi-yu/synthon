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
