import Foundation

public struct ReactionDiff: Hashable, Sendable {
    public var added: Set<LineageID>
    public var removed: Set<LineageID>
    public var changed: Set<LineageID>

    public init(
        added: Set<LineageID> = [],
        removed: Set<LineageID> = [],
        changed: Set<LineageID> = []
    ) {
        self.added = added
        self.removed = removed
        self.changed = changed
    }

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }

    public var affected: Set<LineageID> { added.union(changed) }

    public static func compare(source: Molecule, product: Molecule) -> ReactionDiff {
        let sourceAtoms = Dictionary(uniqueKeysWithValues: source.atoms.map { ($0.lineage, $0) })
        let productAtoms = Dictionary(uniqueKeysWithValues: product.atoms.map { ($0.lineage, $0) })
        let sourceLineages = Set(sourceAtoms.keys)
        let productLineages = Set(productAtoms.keys)
        let common = sourceLineages.intersection(productLineages)

        let sourceEdges = incidentEdges(source)
        let productEdges = incidentEdges(product)

        var changed = Set<LineageID>()
        for lineage in common {
            guard let before = sourceAtoms[lineage], let after = productAtoms[lineage] else { continue }
            if before.kind != after.kind
                || before.charge != after.charge
                || sourceEdges[lineage] != productEdges[lineage] {
                changed.insert(lineage)
            }
        }

        return ReactionDiff(
            added: productLineages.subtracting(sourceLineages),
            removed: sourceLineages.subtracting(productLineages),
            changed: changed
        )
    }

    private static func incidentEdges(_ molecule: Molecule) -> [LineageID: Set<EdgeSignature>] {
        let lineages = Dictionary(uniqueKeysWithValues: molecule.atoms.map { ($0.id, $0.lineage) })
        var result: [LineageID: Set<EdgeSignature>] = [:]
        for atom in molecule.atoms { result[atom.lineage] = [] }
        for bond in molecule.bonds {
            guard let first = lineages[bond.a], let second = lineages[bond.b] else { continue }
            let signature = EdgeSignature(
                first: first,
                second: second,
                order: bond.order.rawValue,
                stereo: bond.stereo.rawValue
            )
            result[first, default: []].insert(signature)
            result[second, default: []].insert(signature)
        }
        return result
    }

    private struct EdgeSignature: Hashable {
        let low: LineageID
        let high: LineageID
        let order: Int
        let stereo: String

        init(first: LineageID, second: LineageID, order: Int, stereo: String) {
            if first.description < second.description {
                low = first
                high = second
            } else {
                low = second
                high = first
            }
            self.order = order
            self.stereo = stereo
        }
    }
}
