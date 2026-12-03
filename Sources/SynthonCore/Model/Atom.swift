import Foundation

public struct Atom: Identifiable, Codable, Hashable, Sendable {
    public var id: AtomID
    public var lineage: LineageID
    public var kind: AtomKind
    public var localPosition: Point2D
    public var charge: Int
    public var isExplicitLabel: Bool

    public init(
        id: AtomID = AtomID(),
        lineage: LineageID = LineageID(),
        kind: AtomKind = .element(.C),
        localPosition: Point2D,
        charge: Int = 0,
        isExplicitLabel: Bool = false
    ) {
        self.id = id
        self.lineage = lineage
        self.kind = kind
        self.localPosition = localPosition
        self.charge = charge
        self.isExplicitLabel = isExplicitLabel
    }
}
