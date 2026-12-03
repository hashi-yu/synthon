import Foundation

public enum RadialDirection: Int, CaseIterable, Codable, Hashable, Sendable {
    case nw, n, ne, e, se, s, sw, w

    public var vector: Point2D {
        switch self {
        case .nw: return Point2D(x: -1, y: -1)
        case .n: return Point2D(x: 0, y: -1)
        case .ne: return Point2D(x: 1, y: -1)
        case .e: return Point2D(x: 1, y: 0)
        case .se: return Point2D(x: 1, y: 1)
        case .s: return Point2D(x: 0, y: 1)
        case .sw: return Point2D(x: -1, y: 1)
        case .w: return Point2D(x: -1, y: 0)
        }
    }

    public var ringSize: Int? {
        switch self {
        case .nw: return 3
        case .n: return 4
        case .ne: return 5
        case .e: return 6
        case .se: return 7
        case .s: return 8
        case .sw: return 9
        case .w: return nil
        }
    }

    public static func nearest(to vector: Point2D, deadzone: Double) -> RadialDirection? {
        guard vector.length > deadzone else { return nil }
        let step = Double.pi / 4
        let index = ((Int((vector.angle / step).rounded()) % 8) + 8) % 8
        let order: [RadialDirection] = [.e, .se, .s, .sw, .w, .nw, .n, .ne]
        return order[index]
    }
}

public enum RingChoice: Hashable, Codable, Sendable {
    case benzene
    case ring(Int)
    case cancel

    public var ringSize: Int? {
        switch self {
        case .benzene: return 6
        case .ring(let size): return size
        case .cancel: return nil
        }
    }

    public var isCancel: Bool {
        if case .cancel = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .benzene: return "Benzene"
        case .ring(let size): return "\(size)-ring"
        case .cancel: return "Cancel"
        }
    }
}

public struct RingRadialSession: Hashable, Codable, Sendable {
    /// Cursor close point that anchors the radial UI.
    public var anchor: Point2D
    /// Geometric centre of the drawn loop, used to place a standalone ring.
    public var ringCenter: Point2D
    public var deadzoneRadius: Double
    public var selected: RingChoice
    public var wheelSize: Int?
    public var attachmentBond: BondID?
    private var lastDirection: RadialDirection?

    public init(
        anchor: Point2D,
        ringCenter: Point2D? = nil,
        deadzoneRadius: Double = 28,
        attachmentBond: BondID? = nil
    ) {
        self.anchor = anchor
        self.ringCenter = ringCenter ?? anchor
        self.deadzoneRadius = deadzoneRadius
        self.selected = .benzene
        self.attachmentBond = attachmentBond
        self.lastDirection = nil
    }

    public func resolve(at cursor: Point2D) -> RingChoice {
        if let direction = RadialDirection.nearest(to: cursor - anchor, deadzone: deadzoneRadius) {
            if direction == .w { return .cancel }
            if let wheelSize { return .ring(wheelSize) }
            return .ring(direction.ringSize ?? 6)
        }
        if let wheelSize { return .ring(wheelSize) }
        return .benzene
    }

    public mutating func update(cursor: Point2D) {
        let direction = RadialDirection.nearest(to: cursor - anchor, deadzone: deadzoneRadius)
        if let direction, direction != lastDirection {
            wheelSize = nil
        }
        lastDirection = direction
        selected = resolve(at: cursor)
    }

    public mutating func adjustWheel(by delta: Int) {
        let base = selected.ringSize ?? 6
        wheelSize = min(16, max(3, base + delta))
        selected = .ring(wheelSize ?? base)
    }
}
