import Foundation

public enum BondOrder: Int, Codable, Hashable, Sendable, CaseIterable {
    case single = 1
    case double = 2
    case triple = 3

    public var nextCycled: BondOrder {
        switch self {
        case .single: return .double
        case .double: return .triple
        case .triple: return .single
        }
    }

}

public enum BondStereo: String, Codable, Hashable, Sendable, CaseIterable {
    case none, wedge, dash
}

public struct Bond: Identifiable, Codable, Hashable, Sendable {
    public var id: BondID
    public var a: AtomID
    public var b: AtomID
    public var order: BondOrder
    public var stereo: BondStereo
    public var lineage: LineageID

    public init(
        id: BondID = BondID(),
        a: AtomID,
        b: AtomID,
        order: BondOrder = .single,
        stereo: BondStereo = .none,
        lineage: LineageID = LineageID()
    ) {
        self.id = id
        self.a = a
        self.b = b
        self.order = order
        self.stereo = stereo
        self.lineage = lineage
    }

    public func other(than atom: AtomID) -> AtomID? {
        if atom == a { return b }
        if atom == b { return a }
        return nil
    }

    public func connects(_ first: AtomID, _ second: AtomID) -> Bool {
        (a == first && b == second) || (a == second && b == first)
    }
}
