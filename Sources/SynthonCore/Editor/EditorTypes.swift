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
    case comma
    case period
}

public enum EditorEvent: Hashable, Sendable {
    case pointerDown(point: Point2D, button: EditorButton, modifiers: EditorModifiers)
    case pointerMove(point: Point2D, modifiers: EditorModifiers)
    case pointerUp(point: Point2D, button: EditorButton, modifiers: EditorModifiers)
    case key(EditorKey, modifiers: EditorModifiers)
    /// Modifier keys went down or up with the pointer still.
    case modifiers(EditorModifiers)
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

public struct PenStep: Hashable, Sendable {
    public var atom: AtomID?
    public var bond: BondID?

    public init(atom: AtomID? = nil, bond: BondID? = nil) {
        self.atom = atom
        self.bond = bond
    }
}

/// A drag in progress. There is no click-move-click state: a press that never
/// moves becomes a caret on release.
public struct PenState: Sendable {
    public var nodes: [AtomID]
    public var steps: [PenStep]
    public var created: Set<AtomID>
    public var down: Point2D
    public var moved: Double
    public var snapshot: Document
    /// The press the drag grew from. A cancel goes back to it, so the held
    /// button still acts as that press.
    public var press: PressState

    public init(
        nodes: [AtomID],
        steps: [PenStep] = [],
        created: Set<AtomID> = [],
        down: Point2D,
        moved: Double = 0,
        snapshot: Document,
        press: PressState
    ) {
        self.nodes = nodes
        self.steps = steps
        self.created = created
        self.down = down
        self.moved = moved
        self.snapshot = snapshot
        self.press = press
    }

    public var newBondCount: Int {
        steps.reduce(0) { $0 + ($1.bond == nil ? 0 : 1) }
    }
}

/// One new bond in a typed run. `from` is the index of the segment the bond
/// grows from, or -1 for the run's start atom.
public struct TypingSegment: Hashable, Sendable {
    public var order: BondOrder
    public var turn: Int
    public var text: String
    public var from: Int

    public init(order: BondOrder, turn: Int = 0, text: String = "", from: Int = -1) {
        self.order = order
        self.turn = turn
        self.text = text
        self.from = from
    }
}

public enum SkeletonForm: String, Hashable, Sendable {
    case text
    case structure
}

/// A snapshot for stepping back one key inside a run.
public struct TypingSnapshot: Hashable, Sendable {
    public var text: String
    public var segments: [TypingSegment]
    public var cur: Int?
    public var form: SkeletonForm?
    public var attachment: Int

    public init(text: String, segments: [TypingSegment], cur: Int?, form: SkeletonForm?, attachment: Int) {
        self.text = text
        self.segments = segments
        self.cur = cur
        self.form = form
        self.attachment = attachment
    }
}

/// The typed run is a tree. `atom` starts it, `text` is that atom's new label,
/// each segment is one new bond whose far atom carries `text`, `cur` is the
/// caret inside the run (-1 is the start atom), and `history` holds snapshots.
public struct TypingState: Sendable {
    public var atom: AtomID
    public var text: String
    public var segments: [TypingSegment]
    public var cur: Int?
    public var history: [TypingSnapshot]
    public var form: SkeletonForm?
    public var attachment: Int

    public init(
        atom: AtomID,
        text: String = "",
        segments: [TypingSegment] = [],
        cur: Int? = nil,
        history: [TypingSnapshot] = [],
        form: SkeletonForm? = nil,
        attachment: Int = 0
    ) {
        self.atom = atom
        self.text = text
        self.segments = segments
        self.cur = cur
        self.history = history
        self.form = form
        self.attachment = attachment
    }

    /// The segment the caret is on, or nil for the start atom.
    public var caretIndex: Int { cur ?? segments.count - 1 }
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
    /// The visual turn sign for this run, fixed when it starts.
    public var direction: Double

    public init(bond: BondID, grabbed: AtomID, pivot: AtomID, at: Point2D, direction: Double = 1) {
        self.bond = bond
        self.grabbed = grabbed
        self.pivot = pivot
        self.at = at
        self.direction = direction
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
}

/// A pointer gesture that stays live until release, independent of typed input.
/// A molecule move, a molecule copy and a bond adjustment live here, so typing
/// while one is held does not end it.
public enum HeldGesture: Sendable {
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
    /// The document caret: at most one atom id.
    public var caret: AtomID?
    /// Whether Shift is held, which reveals the reaction-arrow handle.
    public var shiftHeld: Bool
    /// The typed input: idle, pressing, a pen, a typed run or a skeleton name.
    public var mode: EditorMode
    /// The held move, copy or bond adjustment, if any. It runs alongside `mode`.
    public var gesture: HeldGesture?
    public var nudge: NudgeState?
    public var note: String

    /// The reaction handle obeys Shift only when no input or gesture owns the
    /// pointer: a typed run, a skeleton name, a pen, a move, a copy or a bond
    /// adjustment hides it, and the hit test uses this same value.
    public var reactionHandleVisible: Bool {
        guard shiftHeld else { return false }
        switch mode {
        case .typing, .naming, .pen, .grabbing, .tuning:
            return false
        case .idle, .pressing:
            return true
        }
    }

    public init(
        document: Document = Document(),
        undoStack: [Document] = [],
        redoStack: [Document] = [],
        placement: Placement = .bond(.single),
        pointer: Point2D = Point2D(x: -999, y: -999),
        hover: EditorHit = .none,
        caret: AtomID? = nil,
        shiftHeld: Bool = false,
        mode: EditorMode = .idle,
        gesture: HeldGesture? = nil,
        nudge: NudgeState? = nil,
        note: String = ""
    ) {
        self.document = document
        self.undoStack = undoStack
        self.redoStack = redoStack
        self.placement = placement
        self.pointer = pointer
        self.hover = hover
        self.caret = caret
        self.shiftHeld = shiftHeld
        self.mode = mode
        self.gesture = gesture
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
    /// Locant number by core atom id, where the skeleton has a locant table.
    public var locants: [Int: Int]
    public var name: String?

    public init(
        atoms: [CoreAtom],
        bonds: [CoreBond],
        attachments: [CoreAttachment],
        locants: [Int: Int] = [:],
        name: String? = nil
    ) {
        self.atoms = atoms
        self.bonds = bonds
        self.attachments = attachments
        self.locants = locants
        self.name = name
    }

    public func atom(_ id: Int) -> CoreAtom? {
        atoms.first { $0.id == id }
    }

    public func locant(for atom: Int) -> Int? {
        locants[atom]
    }
}

// MARK: - Preview

public struct PreviewPoint: Hashable, Sendable {
    public var point: Point2D
    public var order: BondOrder
    public var stereo: BondStereo
    /// Index of the segment this bond grows from, or -1 for the run's start atom.
    public var parent: Int
    /// The direction of the bond that reaches this atom.
    public var angle: Double
    /// The label this atom commits with.
    public var tokens: [String]?
    /// Tokens drawn while the caret is on an atom whose text has no label yet.
    public var echo: [String]?
    /// Ready-to-draw label groups for this preview atom.
    public var layout: LabelLayout?

    public init(
        point: Point2D,
        order: BondOrder,
        stereo: BondStereo = .none,
        parent: Int = -1,
        angle: Double = 0,
        tokens: [String]? = nil,
        echo: [String]? = nil,
        layout: LabelLayout? = nil
    ) {
        self.point = point
        self.order = order
        self.stereo = stereo
        self.parent = parent
        self.angle = angle
        self.tokens = tokens
        self.echo = echo
        self.layout = layout
    }
}

/// The start atom's label while a run has both bonds and typed text.
public struct TypingHead: Hashable, Sendable {
    public var tokens: [String]?
    public var layout: LabelLayout?

    public init(tokens: [String]?, layout: LabelLayout?) {
        self.tokens = tokens
        self.layout = layout
    }
}

/// The run's own caret, drawn by the typed preview.
public struct RunCaret: Hashable, Sendable {
    public var point: Point2D
    public var radius: Double

    public init(point: Point2D, radius: Double) {
        self.point = point
        self.radius = radius
    }
}

/// The dot on a run's start atom.
public struct StartDot: Hashable, Sendable {
    public var atom: AtomID
    /// Where the dot is drawn: on the atom, or 13 pt below a label.
    public var point: Point2D

    public init(atom: AtomID, point: Point2D) {
        self.atom = atom
        self.point = point
    }
}

/// Every mark drawn over the document. Drawing and the tests read this one
/// value so a missing or doubled mark fails a check.
public struct EditorOverlay: Sendable {
    public var caret: AtomID?
    public var startDot: StartDot?
    public var runCaret: RunCaret?
    public var railCandidates: [Point2D]
    public var railGuide: Point2D?
    public var railTip: Point2D?
    /// The carbon count beside the rail tip, such as "C5", from three atoms.
    public var railCarbonText: String?

    public init(
        caret: AtomID? = nil,
        startDot: StartDot? = nil,
        runCaret: RunCaret? = nil,
        railCandidates: [Point2D] = [],
        railGuide: Point2D? = nil,
        railTip: Point2D? = nil,
        railCarbonText: String? = nil
    ) {
        self.caret = caret
        self.startDot = startDot
        self.runCaret = runCaret
        self.railCandidates = railCandidates
        self.railGuide = railGuide
        self.railTip = railTip
        self.railCarbonText = railCarbonText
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
        room: RoomPreview?,
        head: TypingHead?,
        caret: RunCaret?
    )
    case skeleton(
        atom: AtomID,
        core: CoreSkeleton,
        pick: Int,
        wherePoints: [Int: Point2D],
        points: [PreviewPoint],
        alternatives: [Point2D],
        attachmentCount: Int,
        head: TypingHead?,
        caret: RunCaret?,
        position: Int?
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
    /// The document caret ring, drawn only when no run has a start dot.
    public var documentCaret: AtomID?
    /// The dot on a run's start atom.
    public var startDot: StartDot?
    public var hint: String

    public init(
        hover: HoverPreview = HoverPreview(),
        ringPlan: RingPlan? = nil,
        pen: PenPreview? = nil,
        typed: TypedPreview? = nil,
        room: RoomPreview? = nil,
        naming: NamingPreview? = nil,
        tune: TunePreview? = nil,
        documentCaret: AtomID? = nil,
        startDot: StartDot? = nil,
        hint: String = ""
    ) {
        self.hover = hover
        self.ringPlan = ringPlan
        self.pen = pen
        self.typed = typed
        self.room = room
        self.naming = naming
        self.tune = tune
        self.documentCaret = documentCaret
        self.startDot = startDot
        self.hint = hint
    }

    /// The label drawn at an atom: the typed replacement, or the start label a
    /// run shows, otherwise the document's own label in the drawn document.
    public func label(of atom: AtomID, in document: Document) -> LabelLayout? {
        switch typed {
        case .replace(let target, _, let layout, _) where target == atom:
            return layout
        case .sprout(let target, _, _, _, _, let head?, _) where target == atom:
            return head.layout
        case .skeleton(let target, _, _, _, _, _, _, let head?, _, _) where target == atom:
            return head.layout
        default:
            return (room?.document ?? document).molecule(containing: atom)?.labelLayout(for: atom)
        }
    }
}
