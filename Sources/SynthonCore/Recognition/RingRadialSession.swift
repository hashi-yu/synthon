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

/// What a drawn loop should attach to when its selector is released.
public enum RingAttachmentTarget: Hashable, Codable, Sendable {
    case standalone
    case attached(atom: AtomID, direction: Point2D)
    case fused(bond: BondID)
}

public struct RingRadialSession: Hashable, Codable, Sendable {
    /// Cursor close point that anchors the radial UI.
    public var anchor: Point2D
    /// Geometric centre of the drawn loop, used to place a standalone ring.
    public var ringCenter: Point2D
    public var deadzoneRadius: Double
    public var selected: RingChoice
    public var wheelSize: Int?
    public var attachment: RingAttachmentTarget
    private var lastDirection: RadialDirection?

    public var attachmentBond: BondID? {
        if case .fused(let bond) = attachment { return bond }
        return nil
    }

    public init(
        anchor: Point2D,
        ringCenter: Point2D? = nil,
        deadzoneRadius: Double = 28,
        attachment: RingAttachmentTarget = .standalone
    ) {
        self.anchor = anchor
        self.ringCenter = ringCenter ?? anchor
        self.deadzoneRadius = deadzoneRadius
        self.selected = .benzene
        self.attachment = attachment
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

    /// Decides what the drawn loop attaches to. Bond interior wins over an atom
    /// endpoint so circling along a bond fuses it; starting on an atom attaches
    /// the ring to that atom; a closing chord that straddles a bond fuses it.
    public static func resolveAttachment(
        start: Point2D,
        end: Point2D,
        loopCenter: Point2D,
        in document: Document
    ) -> RingAttachmentTarget {
        if let bond = bondInterior(near: start, in: document, radius: 10) {
            return .fused(bond: bond)
        }
        if let atom = nearestAtom(to: start, in: document, within: 14) {
            var direction = (loopCenter - atom.position).normalized()
            if direction == .zero {
                direction = (start - atom.position).normalized()
            }
            if direction == .zero {
                direction = Point2D(x: 1, y: 0)
            }
            return .attached(atom: atom.id, direction: direction)
        }
        if let bond = straddledBond(start: start, end: end, in: document) {
            return .fused(bond: bond)
        }
        return .standalone
    }

    private static func bondInterior(
        near point: Point2D,
        in document: Document,
        radius: Double
    ) -> BondID? {
        for molecule in document.molecules {
            for bond in molecule.bonds {
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                guard Point2D.pointToSegmentDistance(point, a, b) <= radius else { continue }
                let vector = b - a
                guard vector.lengthSquared > 1e-9 else { continue }
                let u = (point - a).dot(vector) / vector.lengthSquared
                if u > 0.2 && u < 0.8 { return bond.id }
            }
        }
        return nil
    }

    private static func straddledBond(
        start: Point2D,
        end: Point2D,
        in document: Document
    ) -> BondID? {
        for molecule in document.molecules {
            for bond in molecule.bonds {
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { continue }
                guard let hit = Point2D.segmentIntersection(start, end, a, b) else { continue }
                let vector = b - a
                guard vector.lengthSquared > 1e-9 else { continue }
                let u = (hit - a).dot(vector) / vector.lengthSquared
                if u > 0.10 && u < 0.90 { return bond.id }
            }
        }
        return nil
    }

    private static func nearestAtom(
        to point: Point2D,
        in document: Document,
        within radius: Double
    ) -> (id: AtomID, position: Point2D)? {
        var best: (id: AtomID, position: Point2D)?
        var bestDistance = Double.greatestFiniteMagnitude
        for molecule in document.molecules {
            for atom in molecule.atoms {
                let world = molecule.worldPosition(of: atom)
                let distance = world.distance(to: point)
                if distance <= radius, distance < bestDistance {
                    best = (atom.id, world)
                    bestDistance = distance
                }
            }
        }
        return best
    }
}
