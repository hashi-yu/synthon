import Foundation

// MARK: - Input

public struct EditorModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let option = EditorModifiers(rawValue: 1 << 0)
    public static let command = EditorModifiers(rawValue: 1 << 1)
    public static let control = EditorModifiers(rawValue: 1 << 2)
    public static let shift = EditorModifiers(rawValue: 1 << 3)
}

public enum EditorButton: Hashable, Sendable {
    case left, right, middle
}

public enum EditorKey: Hashable, Sendable {
    case letter(Character)
    case digit(Int)
    case space
    case minus
    case equals
    case hash
    case returnKey
    case escape
    case backspace
    case forwardDelete
    case tab(shift: Bool)
    case arrowLeft
    case arrowRight
    case arrowUp
    case arrowDown
}

/// Translates a native key event into the keys the editor understands.
/// Letters map by key code so a Japanese input source does not change them;
/// `=` and `#` decode from the produced character first, which is how JIS
/// keyboards deliver Shift+minus and Shift+3.
public enum EditorKeyDecoder {
    public static func key(keyCode: UInt16, characters: String, shift: Bool) -> EditorKey? {
        if characters == "=" { return .equals }
        if characters == "#" { return .hash }

        switch keyCode {
        case 36, 76: return .returnKey
        case 53: return .escape
        case 48: return .tab(shift: shift)
        case 51: return .backspace
        case 117: return .forwardDelete
        case 123: return .arrowLeft
        case 124: return .arrowRight
        case 125: return .arrowDown
        case 126: return .arrowUp
        case 49: return .space
        case 27:
            // JIS puts `=` on Shift+minus. An input method may report no
            // character at all, so fall back to the key code.
            if shift, characters.isEmpty || characters == "-" { return .equals }
            return characters.isEmpty || characters == "-" ? .minus : nil
        case 24:
            // ANSI `=` is caught above. Other layouts put `^` or `~` here,
            // and those are not a bond symbol.
            return characters.isEmpty ? .equals : nil
        case 20:
            return shift ? .hash : .digit(3)
        case 18: return .digit(1)
        case 19: return .digit(2)
        case 21: return .digit(4)
        case 22: return .digit(6)
        case 23: return .digit(5)
        case 25: return .digit(9)
        case 26: return .digit(7)
        case 28: return .digit(8)
        case 29: return .digit(0)
        case 82: return .digit(0)
        case 83: return .digit(1)
        case 84: return .digit(2)
        case 85: return .digit(3)
        case 86: return .digit(4)
        case 87: return .digit(5)
        case 88: return .digit(6)
        case 89: return .digit(7)
        case 91: return .digit(8)
        case 92: return .digit(9)
        default:
            return letters[keyCode].map(EditorKey.letter)
        }
    }

    /// ANSI letter key codes.
    private static let letters: [UInt16: Character] = [
        0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h",
        34: "i", 38: "j", 40: "k", 37: "l", 46: "m", 45: "n", 31: "o",
        35: "p", 12: "q", 15: "r", 1: "s", 17: "t", 32: "u", 9: "v",
        13: "w", 7: "x", 16: "y", 6: "z"
    ]
}

public enum EditorEvent: Hashable, Sendable {
    case pointerDown(point: Point2D, button: EditorButton, modifiers: EditorModifiers)
    case pointerMove(point: Point2D, modifiers: EditorModifiers)
    case pointerUp(point: Point2D, button: EditorButton, modifiers: EditorModifiers)
    case key(EditorKey, modifiers: EditorModifiers)
    case undo
    case redo
    case clear
}

// MARK: - Hit testing

public enum StampKind: String, Hashable, Sendable {
    case vertex, fused, free
}

public struct RingVertex: Hashable, Sendable {
    public var point: Point2D
    public var atom: AtomID?

    public init(point: Point2D, atom: AtomID? = nil) {
        self.point = point
        self.atom = atom
    }
}

public struct RingPlan: Hashable, Sendable {
    public var vertices: [RingVertex]
    public var aromatic: Bool
    /// Set when the plan places one bond instead of a ring.
    public var order: BondOrder?

    public init(vertices: [RingVertex], aromatic: Bool, order: BondOrder? = nil) {
        self.vertices = vertices
        self.aromatic = aromatic
        self.order = order
    }

    public var size: Int { vertices.count }
}

/// What a click on empty canvas places. One value instead of separate ring
/// size and aromatic flags.
public enum Placement: Hashable, Sendable {
    case bond(BondOrder)
    case ring(size: Int, aromatic: Bool)

    public var isBond: Bool {
        if case .bond = self { return true }
        return false
    }

    public var name: String {
        switch self {
        case .bond(.single): return "single bond"
        case .bond(.double): return "double bond"
        case .bond(.triple): return "triple bond"
        case .ring(6, true): return "benzene"
        case .ring(let size, _): return "\(size)-ring"
        }
    }
}

public enum EditorHit: Hashable, Sendable {
    case none
    case atom(AtomID)
    case bond(BondID)
    case ring([AtomID])
    case stamp(RingPlan, StampKind)
    case reactionHandle(MoleculeID)
    case reactionArrow(ReactionID)

    public var atomID: AtomID? {
        if case .atom(let id) = self { return id }
        return nil
    }

    public var bondID: BondID? {
        if case .bond(let id) = self { return id }
        return nil
    }

    public var ring: [AtomID]? {
        if case .ring(let ids) = self { return ids }
        return nil
    }

    public var kindName: String {
        switch self {
        case .none: return "none"
        case .atom: return "atom"
        case .bond: return "bond"
        case .ring: return "ring"
        case .stamp(_, let how): return "stamp:" + how.rawValue
        case .reactionHandle: return "reactionHandle"
        case .reactionArrow: return "reactionArrow"
        }
    }
}

// MARK: - Modes

public struct PressState: Sendable {
    public var start: Point2D
    public var hit: EditorHit
    public var moved: Bool

    public init(start: Point2D, hit: EditorHit, moved: Bool = false) {
        self.start = start
        self.hit = hit
        self.moved = moved
    }
}

public enum PenPhase: Hashable, Sendable {
    case drag, latch
}

public struct PenStep: Hashable, Sendable {
    public var atom: AtomID?
    public var bond: BondID?

    public init(atom: AtomID? = nil, bond: BondID? = nil) {
        self.atom = atom
        self.bond = bond
    }
}

public struct PenState: Sendable {
    public var phase: PenPhase
    public var nodes: [AtomID]
    public var steps: [PenStep]
    public var created: Set<AtomID>
    public var down: Point2D
    public var moved: Double
    public var snapshot: Document

    public init(
        phase: PenPhase,
        nodes: [AtomID],
        steps: [PenStep] = [],
        created: Set<AtomID> = [],
        down: Point2D,
        moved: Double = 0,
        snapshot: Document
    ) {
        self.phase = phase
        self.nodes = nodes
        self.steps = steps
        self.created = created
        self.down = down
        self.moved = moved
        self.snapshot = snapshot
    }

    public var newBondCount: Int {
        steps.reduce(0) { $0 + ($1.bond == nil ? 0 : 1) }
    }
}

public struct TypingSegment: Hashable, Sendable {
    public var order: BondOrder
    public var turn: Int
    public var stereo: BondStereo

    public init(order: BondOrder, turn: Int = 0, stereo: BondStereo = .none) {
        self.order = order
        self.turn = turn
        self.stereo = stereo
    }
}

public struct TypingState: Sendable {
    public var atom: AtomID
    public var text: String
    public var segments: [TypingSegment]
    public var attachment: Int

    public init(
        atom: AtomID,
        text: String = "",
        segments: [TypingSegment] = [],
        attachment: Int = 0
    ) {
        self.atom = atom
        self.text = text
        self.segments = segments
        self.attachment = attachment
    }
}

public struct NamingState: Sendable {
    public var text: String

    public init(text: String = "") {
        self.text = text
    }
}

/// A bond adjustment in progress. Everything in `atoms` is reachable from the
/// grabbed end without crossing `bond`; `base` holds its world position when the
/// adjustment started.
public struct TuneState: Sendable {
    public var bond: BondID
    public var pivot: AtomID
    public var grabbed: AtomID
    public var atoms: Set<AtomID>
    public var base: [AtomID: Point2D]
    public var start: Point2D
    public var snapshot: Document
    public var moved: Bool

    public init(
        bond: BondID,
        pivot: AtomID,
        grabbed: AtomID,
        atoms: Set<AtomID>,
        base: [AtomID: Point2D],
        start: Point2D,
        snapshot: Document,
        moved: Bool = false
    ) {
        self.bond = bond
        self.pivot = pivot
        self.grabbed = grabbed
        self.atoms = atoms
        self.base = base
        self.start = start
        self.snapshot = snapshot
        self.moved = moved
    }
}

/// The bond a run of arrow-key nudges targets, so the run stays one undo step
/// even after the bond moves out from under the pointer.
public struct NudgeState: Hashable, Sendable {
    public var bond: BondID
    public var grabbed: AtomID
    public var pivot: AtomID
    public var at: Point2D

    public init(bond: BondID, grabbed: AtomID, pivot: AtomID, at: Point2D) {
        self.bond = bond
        self.grabbed = grabbed
        self.pivot = pivot
        self.at = at
    }
}

public struct GrabState: Sendable {
    public var atoms: Set<AtomID>
    public var copy: Bool
    public var start: Point2D
    public var last: Point2D
    public var snapshot: Document
    public var moved: Bool

    public init(
        atoms: Set<AtomID>,
        copy: Bool,
        start: Point2D,
        last: Point2D,
        snapshot: Document,
        moved: Bool = false
    ) {
        self.atoms = atoms
        self.copy = copy
        self.start = start
        self.last = last
        self.snapshot = snapshot
        self.moved = moved
    }
}

public enum EditorMode: Sendable {
    case idle
    case pressing(PressState)
    case pen(PenState)
    case typing(TypingState)
    case naming(NamingState)
    case grabbing(GrabState)
    case tuning(TuneState)
}

public struct EditorState: Sendable {
    public var document: Document
    public var undoStack: [Document]
    public var redoStack: [Document]
    public var placement: Placement
    public var pointer: Point2D
    public var hover: EditorHit
    public var hotAtom: AtomID?
    public var mode: EditorMode
    public var nudge: NudgeState?
    public var note: String

    public init(
        document: Document = Document(),
        undoStack: [Document] = [],
        redoStack: [Document] = [],
        placement: Placement = .bond(.single),
        pointer: Point2D = Point2D(x: -999, y: -999),
        hover: EditorHit = .none,
        hotAtom: AtomID? = nil,
        mode: EditorMode = .idle,
        nudge: NudgeState? = nil,
        note: String = ""
    ) {
        self.document = document
        self.undoStack = undoStack
        self.redoStack = redoStack
        self.placement = placement
        self.pointer = pointer
        self.hover = hover
        self.hotAtom = hotAtom
        self.mode = mode
        self.nudge = nudge
        self.note = note
    }
}

// MARK: - Skeleton cores

public struct CoreAtom: Hashable, Sendable {
    public var id: Int
    public var point: Point2D
    public var tokens: [String]?

    public init(id: Int, point: Point2D, tokens: [String]? = nil) {
        self.id = id
        self.point = point
        self.tokens = tokens
    }
}

public struct CoreBond: Hashable, Sendable {
    public var a: Int
    public var b: Int
    public var order: BondOrder

    public init(a: Int, b: Int, order: BondOrder = .single) {
        self.a = a
        self.b = b
        self.order = order
    }
}

public struct CoreAttachment: Hashable, Sendable {
    public var atom: Int
    public var outward: Double

    public init(atom: Int, outward: Double) {
        self.atom = atom
        self.outward = outward
    }
}

public struct CoreSkeleton: Hashable, Sendable {
    public var atoms: [CoreAtom]
    public var bonds: [CoreBond]
    public var attachments: [CoreAttachment]

    public init(atoms: [CoreAtom], bonds: [CoreBond], attachments: [CoreAttachment]) {
        self.atoms = atoms
        self.bonds = bonds
        self.attachments = attachments
    }

    public func atom(_ id: Int) -> CoreAtom? {
        atoms.first { $0.id == id }
    }
}

// MARK: - Preview

public struct PreviewPoint: Hashable, Sendable {
    public var point: Point2D
    public var order: BondOrder
    public var stereo: BondStereo

    public init(point: Point2D, order: BondOrder, stereo: BondStereo = .none) {
        self.point = point
        self.order = order
        self.stereo = stereo
    }
}

public struct PenPreview: Hashable, Sendable {
    public var tip: Point2D
    public var previous: Point2D?
    public var candidates: [Point2D]
    public var createdCount: Int

    public init(tip: Point2D, previous: Point2D?, candidates: [Point2D], createdCount: Int) {
        self.tip = tip
        self.previous = previous
        self.candidates = candidates
        self.createdCount = createdCount
    }
}

public enum TypedPreview: Sendable {
    case replace(atom: AtomID, label: [String]?, layout: LabelLayout?, bad: Bool)
    case sprout(
        atom: AtomID,
        points: [PreviewPoint],
        alternatives: [Point2D],
        label: [String]?,
        labelLayout: LabelLayout?,
        room: RoomPreview?
    )
    case skeleton(
        atom: AtomID,
        core: CoreSkeleton,
        pick: Int,
        wherePoints: [Int: Point2D],
        points: [PreviewPoint],
        alternatives: [Point2D],
        attachmentCount: Int
    )
}

/// The rigid move that turns an existing substituent aside while the typed
/// preview grows a new bond. `document` carries the moved positions for drawing
/// and for the one undo step the commit records.
public struct RoomPreview: Hashable, Sendable {
    public var pivot: AtomID
    public var substituent: AtomID
    public var pivotPoint: Point2D
    public var substituentPoint: Point2D
    public var newPoint: Point2D
    public var angle: Double
    public var newAngle: Double
    public var document: Document

    public init(
        pivot: AtomID,
        substituent: AtomID,
        pivotPoint: Point2D,
        substituentPoint: Point2D,
        newPoint: Point2D,
        angle: Double,
        newAngle: Double,
        document: Document
    ) {
        self.pivot = pivot
        self.substituent = substituent
        self.pivotPoint = pivotPoint
        self.substituentPoint = substituentPoint
        self.newPoint = newPoint
        self.angle = angle
        self.newAngle = newAngle
        self.document = document
    }
}

public struct NamingPreview: Hashable, Sendable {
    public var text: String
    public var core: CoreSkeleton?
    public var knownPrefix: Bool

    public init(text: String, core: CoreSkeleton?, knownPrefix: Bool) {
        self.text = text
        self.core = core
        self.knownPrefix = knownPrefix
    }
}

public struct HoverPreview: Hashable, Sendable {
    public var atom: AtomID?
    public var bond: BondID?
    public var ring: [AtomID]?
    public var plan: RingPlan?
    public var stamp: StampKind?

    public init(
        atom: AtomID? = nil,
        bond: BondID? = nil,
        ring: [AtomID]? = nil,
        plan: RingPlan? = nil,
        stamp: StampKind? = nil
    ) {
        self.atom = atom
        self.bond = bond
        self.ring = ring
        self.plan = plan
        self.stamp = stamp
    }
}

/// The locked state of a bond being adjusted, drawn beside its grabbed end.
public struct TunePreview: Hashable, Sendable {
    public var pivot: Point2D
    public var grabbed: Point2D
    public var length: Double
    public var onAngle: Bool
    public var onLength: Bool
    /// The smallest angle in degrees to another bond at the pivot.
    public var bondAngle: Double?

    public init(
        pivot: Point2D,
        grabbed: Point2D,
        length: Double,
        onAngle: Bool,
        onLength: Bool,
        bondAngle: Double?
    ) {
        self.pivot = pivot
        self.grabbed = grabbed
        self.length = length
        self.onAngle = onAngle
        self.onLength = onLength
        self.bondAngle = bondAngle
    }
}

public struct EditorPreview: Sendable {
    public var hover: HoverPreview
    public var ringPlan: RingPlan?
    public var pen: PenPreview?
    public var typed: TypedPreview?
    public var room: RoomPreview?
    public var naming: NamingPreview?
    public var tune: TunePreview?
    public var hint: String

    public init(
        hover: HoverPreview = HoverPreview(),
        ringPlan: RingPlan? = nil,
        pen: PenPreview? = nil,
        typed: TypedPreview? = nil,
        room: RoomPreview? = nil,
        naming: NamingPreview? = nil,
        tune: TunePreview? = nil,
        hint: String = ""
    ) {
        self.hover = hover
        self.ringPlan = ringPlan
        self.pen = pen
        self.typed = typed
        self.room = room
        self.naming = naming
        self.tune = tune
        self.hint = hint
    }
}
