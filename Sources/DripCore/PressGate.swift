/// When a card's buttons take a press. A question's do only once they have been still for `delay`: a
/// click meant for what was under the pointer before the card came, moved, or turned into another card
/// in place then never answers it, such as an Allow that took the place of the card you meant to
/// click. A link button decides nothing, so it takes a press from when it shows, moving or not.
public struct PressGate: Equatable, Sendable {
    /// How long a question's buttons stay still before a press on them counts.
    public static let delay = 0.4

    /// When the buttons last stopped moving or changing, or a press last did not count, in seconds
    /// on the clock of `CACurrentMediaTime` and of an event's timestamp.
    public private(set) var settled: Double

    /// When the buttons of the card on screen first showed, on the same clock.
    public private(set) var shown = -Double.infinity

    public init(settled: Double = -.infinity) {
        self.settled = settled
    }

    /// The buttons move or change until `time`, as when a card comes, springs to a new size or is
    /// replaced in place. A time before the last one changes nothing.
    public mutating func moves(until time: Double) {
        settled = max(settled, time)
    }

    /// The card's buttons show from `time`, as they fade in or replace another card's in place. A
    /// time before the last one changes nothing.
    public mutating func shows(at time: Double) {
        shown = max(shown, time)
    }

    /// Whether a press that began at `time` counts, on a question's buttons when `asking`, else on a
    /// link button. On a question's, a press that began on buttons still moving or just still was
    /// meant for something else. One that does not count holds the next back for `delay` from it too,
    /// so the second click of a double-click that starts too early does not count either. On a link
    /// button, only a press that began before it showed does not count, and it holds nothing back.
    /// Nil, a press whose start went unseen, never counts.
    public mutating func admits(pressAt time: Double?, asking: Bool) -> Bool {
        guard let time else { return false }
        guard asking else { return time >= shown }
        if time >= settled + Self.delay { return true }
        settled = max(settled, time)
        return false
    }
}
