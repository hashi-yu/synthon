import Foundation

public enum RadialContext: Hashable, Codable, Sendable {
    case atom(AtomID)
    case bond(BondID)
    case empty

    public var atomID: AtomID? {
        if case .atom(let id) = self { return id }
        return nil
    }

    public var bondID: BondID? {
        if case .bond(let id) = self { return id }
        return nil
    }
}

public enum RadialAction: Hashable, Codable, Sendable {
    case setAtom(AtomKind)
    case deleteAtom
    case setBondOrder(BondOrder)
    case setBondStereo(BondStereo)
    case fuseRing(Int)
    case fuseBenzene
    case benzene
    case ring(Int)
    case cutBond
    case reactionArrow
    case clear
}

public struct RadialSlice: Hashable, Codable, Sendable {
    public let direction: RadialDirection
    public let label: String
    public let action: RadialAction

    public init(direction: RadialDirection, label: String, action: RadialAction) {
        self.direction = direction
        self.label = label
        self.action = action
    }
}

public struct RadialFlickMenu: Hashable, Codable, Sendable {
    public let context: RadialContext
    public let deadzoneRadius: Double
    public let slices: [RadialSlice]

    public init(context: RadialContext, deadzoneRadius: Double = 24) {
        self.context = context
        self.deadzoneRadius = deadzoneRadius
        self.slices = RadialFlickMenu.table(for: context)
    }

    public func slice(for cursor: Point2D, anchor: Point2D) -> RadialSlice? {
        guard let direction = RadialDirection.nearest(
            to: cursor - anchor,
            deadzone: deadzoneRadius
        ) else { return nil }
        return slices.first { $0.direction == direction }
    }

    public static func table(for context: RadialContext) -> [RadialSlice] {
        switch context {
        case .atom:
            return [
                RadialSlice(direction: .nw, label: "CO2Et", action: .setAtom(.group(.CO2Et))),
                RadialSlice(direction: .n, label: "O", action: .setAtom(.element(.O))),
                RadialSlice(direction: .ne, label: "N", action: .setAtom(.element(.N))),
                RadialSlice(direction: .e, label: "Ph", action: .setAtom(.group(.Ph))),
                RadialSlice(direction: .se, label: "NBoc", action: .setAtom(.group(.NBoc))),
                RadialSlice(direction: .s, label: "Delete", action: .deleteAtom),
                RadialSlice(direction: .sw, label: "OTBS", action: .setAtom(.group(.OTBS))),
                RadialSlice(direction: .w, label: "Cl", action: .setAtom(.element(.Cl)))
            ]
        case .bond:
            return [
                RadialSlice(direction: .nw, label: "Fuse 5", action: .fuseRing(5)),
                RadialSlice(direction: .n, label: "Double", action: .setBondOrder(.double)),
                RadialSlice(direction: .ne, label: "Triple", action: .setBondOrder(.triple)),
                RadialSlice(direction: .e, label: "Fuse 6", action: .fuseRing(6)),
                RadialSlice(direction: .se, label: "Fuse Benzene", action: .fuseBenzene),
                RadialSlice(direction: .s, label: "Cut", action: .cutBond),
                RadialSlice(direction: .sw, label: "Dash", action: .setBondStereo(.dash)),
                RadialSlice(direction: .w, label: "Wedge", action: .setBondStereo(.wedge))
            ]
        case .empty:
            return [
                RadialSlice(direction: .nw, label: "Clear Selection", action: .clear),
                RadialSlice(direction: .n, label: "Benzene", action: .benzene),
                RadialSlice(direction: .ne, label: "6-ring", action: .ring(6)),
                RadialSlice(direction: .e, label: "Reaction Arrow", action: .reactionArrow),
                RadialSlice(direction: .se, label: "5-ring", action: .ring(5)),
                RadialSlice(direction: .s, label: "3-ring", action: .ring(3)),
                RadialSlice(direction: .sw, label: "4-ring", action: .ring(4)),
                RadialSlice(direction: .w, label: "7-ring", action: .ring(7))
            ]
        }
    }
}

public struct RadialFlickSession: Hashable, Sendable {
    public let anchor: Point2D
    public let context: RadialContext
    public let menu: RadialFlickMenu
    public var hovered: RadialSlice?

    public init(anchor: Point2D, context: RadialContext, deadzoneRadius: Double = 24) {
        self.anchor = anchor
        self.context = context
        self.menu = RadialFlickMenu(context: context, deadzoneRadius: deadzoneRadius)
        self.hovered = nil
    }

    public mutating func update(cursor: Point2D) {
        hovered = menu.slice(for: cursor, anchor: anchor)
    }

    public var action: RadialAction? { hovered?.action }
}
