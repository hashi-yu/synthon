import Foundation

public struct Atom: Identifiable, Codable, Hashable, Sendable {
    public var id: AtomID
    public var lineage: LineageID
    /// A free token label such as `["O", "Me"]`, or `nil` for carbon with no
    /// printed label.
    public var tokens: [String]?
    public var localPosition: Point2D
    public var charge: Int

    public init(
        id: AtomID = AtomID(),
        lineage: LineageID = LineageID(),
        tokens: [String]? = nil,
        localPosition: Point2D,
        charge: Int = 0
    ) {
        self.id = id
        self.lineage = lineage
        self.tokens = tokens
        self.localPosition = localPosition
        self.charge = charge
    }
}
