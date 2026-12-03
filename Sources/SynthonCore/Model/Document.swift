import Foundation

public struct ReactionArrow: Identifiable, Codable, Hashable, Sendable {
    public var id: ReactionID
    public var source: MoleculeID
    public var product: MoleculeID
    public var reagentTop: String
    public var reagentBottom: String

    public init(
        id: ReactionID = ReactionID(),
        source: MoleculeID,
        product: MoleculeID,
        reagentTop: String = "",
        reagentBottom: String = ""
    ) {
        self.id = id
        self.source = source
        self.product = product
        self.reagentTop = reagentTop
        self.reagentBottom = reagentBottom
    }
}

public struct Document: Codable, Hashable, Sendable {
    public var molecules: [Molecule]
    public var arrows: [ReactionArrow]

    public init(molecules: [Molecule] = [], arrows: [ReactionArrow] = []) {
        self.molecules = molecules
        self.arrows = arrows
    }

    public func molecule(_ id: MoleculeID) -> Molecule? {
        molecules.first { $0.id == id }
    }

    public func moleculeIndex(_ id: MoleculeID) -> Int? {
        molecules.firstIndex { $0.id == id }
    }

    public mutating func replace(_ molecule: Molecule) {
        guard let index = moleculeIndex(molecule.id) else { return }
        molecules[index] = molecule
    }

    public func molecule(containing atomID: AtomID) -> Molecule? {
        molecules.first { $0.atom(atomID) != nil }
    }

    public func molecule(containing bondID: BondID) -> Molecule? {
        molecules.first { $0.bond(bondID) != nil }
    }

    public func arrows(from moleculeID: MoleculeID) -> [ReactionArrow] {
        arrows.filter { $0.source == moleculeID }
    }

    public func arrow(into moleculeID: MoleculeID) -> ReactionArrow? {
        arrows.first { $0.product == moleculeID }
    }

    public var bounds: BoundingBox {
        molecules.map(\.boundingBox).reduce(BoundingBox(minX: 0, minY: 0, maxX: 0, maxY: 0), { $0.union($1) })
    }

    public func moleculeNear(_ point: Point2D, padding: Double = 24) -> Molecule? {
        molecules.first { $0.boundingBox.expanded(by: padding).contains(point) }
    }
}
