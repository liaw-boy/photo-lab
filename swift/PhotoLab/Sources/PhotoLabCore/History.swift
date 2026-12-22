/// Undo / redo of whole states. Changes made in one go, or to the same continuous value, count as one step.
public struct History<State> {
    private var past: [State] = []
    private var future: [State] = []
    private var last: (key: String?, time: Double)?
    private let limit: Int

    public init(limit: Int = 100) { self.limit = limit }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// `old` is the state before a change. Changes with the same `key` (one slider drag, typing in one field) less than
    /// `window` seconds apart are one step; nil is a step of its own. Writes within 50 ms are one action.
    public mutating func record(_ old: State, key: String?, window: Double = 1, at time: Double) {
        let gap = last.map { time - $0.time } ?? .infinity
        let same = gap < 0.05 || (key != nil && key == last?.key && gap < window)
        last = (key, time)
        future = []
        guard !same else { return }
        past.append(old)
        if past.count > limit { past.removeFirst() }
    }

    /// The state to go back to; `current` makes what redo returns to, given that state.
    public mutating func undo(_ current: (State) -> State) -> State? { Self.step(from: &past, to: &future, current, &last) }
    public mutating func redo(_ current: (State) -> State) -> State? { Self.step(from: &future, to: &past, current, &last) }

    private static func step(from: inout [State], to: inout [State], _ current: (State) -> State,
                             _ last: inout (key: String?, time: Double)?) -> State? {
        guard let s = from.popLast() else { return nil }
        to.append(current(s))
        last = nil
        return s
    }
}
