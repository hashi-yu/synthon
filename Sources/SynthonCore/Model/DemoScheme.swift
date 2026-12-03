import Foundation

public enum DemoScheme {
    public static let reagentTop = "Pd(PPh3)4"
    public static let reagentBottom = "K2CO3, 80 °C"

    public static func makeSuzukiDemo() -> Document {
        var document = DocumentEngine.addRing(
            Document(),
            at: .zero,
            size: 6,
            aromatic: true
        )
        guard let sourceIndex = document.molecules.indices.first,
              let anchor = document.molecules[sourceIndex].atoms.first else { return document }
        let sourceID = document.molecules[sourceIndex].id
        let anchorWorld = document.molecules[sourceIndex].worldPosition(of: anchor)
        let outward = (anchorWorld - document.molecules[sourceIndex].centroid()).normalized()

        document = DocumentEngine.addBond(
            document,
            from: anchorWorld,
            to: anchorWorld + outward * DocumentEngine.bondLength
        )
        guard let updatedSourceIndex = document.moleculeIndex(sourceID),
              let bromine = document.molecules[updatedSourceIndex].atoms.last else { return document }
        let anchorLineage = anchor.lineage
        let bromineLineage = bromine.lineage
        document = DocumentEngine.setAtomKind(document, atom: bromine.id, kind: .element(.Br))

        var product = DocumentEngine.clone(document.molecules[updatedSourceIndex])
        let removedAtoms = Set(product.atoms.filter { $0.lineage == bromineLineage }.map(\.id))
        product.atoms.removeAll { removedAtoms.contains($0.id) }
        product.bonds.removeAll { removedAtoms.contains($0.a) || removedAtoms.contains($0.b) }
        guard let productAnchor = product.atoms.first(where: { $0.lineage == anchorLineage }) else {
            return document
        }
        product.origin = document.molecules[updatedSourceIndex].origin
        document.molecules.append(product)
        document = DocumentEngine.addRing(
            document,
            at: .zero,
            size: 6,
            aromatic: true,
            attachment: .attached(atom: productAnchor.id, direction: outward)
        )
        document.arrows.append(ReactionArrow(
            source: sourceID,
            product: product.id,
            reagentTop: reagentTop,
            reagentBottom: reagentBottom
        ))
        return SchemeAutoLayout.layout(document).document
    }
}
