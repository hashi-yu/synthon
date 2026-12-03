import Foundation

public enum StrokePreview: Hashable, Sendable {
    case chain([Point2D])
    case loop([Point2D])
    case slash([BondID])
    case trace(BondID)
    case aromatize([AtomID])
    case none
}

public enum StrokePhase: Hashable, Sendable {
    case tracing(StrokePreview)
    case loopRadial(RingRadialSession)
}

public struct StrokeSession: Hashable, Sendable {
    public var start: Point2D
    public var points: [Point2D]
    public var phase: StrokePhase
    public var startedNearBond: BondID?
    public var hasDragged: Bool

    public init(
        start: Point2D,
        points: [Point2D] = [],
        phase: StrokePhase = .tracing(.none),
        startedNearBond: BondID? = nil,
        hasDragged: Bool = false
    ) {
        self.start = start
        self.points = points
        self.phase = phase
        self.startedNearBond = startedNearBond
        self.hasDragged = hasDragged
    }
}

public enum InteractionState: Hashable, Sendable {
    case idle
    case panning
    case movingMolecule(MoleculeID)
    case movingAtom(AtomID)
    case draggingReactionHandle(MoleculeID)
    case drawingStroke(StrokeSession)
    case radialFlick(RadialFlickSession)
}
