import Foundation

public struct History<State> {
    public private(set) var current: State
    private var undoStack: [State] = []
    private var redoStack: [State] = []

    public init(_ initial: State) {
        current = initial
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func commit(_ next: State) {
        undoStack.append(current)
        current = next
        redoStack.removeAll()
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(current)
        current = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(current)
        current = next
        return true
    }
}
