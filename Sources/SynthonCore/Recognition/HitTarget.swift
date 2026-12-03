import Foundation

public enum HitTarget: Hashable, Codable, Sendable {
    case atom(AtomID)
    case bond(BondID)
    case reactionHandle(MoleculeID)
    case reactionArrow(ReactionID)
    case empty

    public var atomID: AtomID? {
        if case .atom(let id) = self { return id }
        return nil
    }

    public var bondID: BondID? {
        if case .bond(let id) = self { return id }
        return nil
    }

    public var isAtom: Bool { atomID != nil }
    public var isBond: Bool { bondID != nil }
    public var isEmpty: Bool {
        if case .empty = self { return true }
        return false
    }
}
