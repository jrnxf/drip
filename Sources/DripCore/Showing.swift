/// The command `drip hook --showing` names: drip runs it to learn whether the agent's terminal
/// shows now, for `when_focused`, where drip cannot tell by itself, as in a terminal app that
/// shows many sessions in tabs. It reads the card on stdin as one line of JSON, as `--on-click`
/// does, so it finds the agent's terminal in the variables `DRIP_FORWARD_ENV` names.
public enum ShowingCommand {
    /// How long the command may run: it runs before the card shows, so a slow one holds the card
    /// up, and one that takes longer cannot tell.
    public static let timeout = 1.0

    #if !os(WASI) // Spawns processes, which WebAssembly cannot.
    /// What the command's end says: exit 0 that the terminal shows, exit 1 that it does not, and
    /// anything else, a timeout too, that it cannot tell.
    public static func answer(_ result: Result<String, TimedCommand.Failure>) -> Bool? {
        switch result {
        case .success: return true
        case let .failure(failure): return failure.exitStatus == 1 ? false : nil
        }
    }

    /// How long the command may take to end after the timeout's SIGTERM, before SIGKILL: short, so
    /// the card waits about `timeout` seconds at most.
    public static let grace = 0.1

    /// Runs the command with `/bin/sh -c` and the card's payload on stdin, and reads its answer.
    public static func ask(_ showing: OnClick, for card: Card) -> Bool? {
        answer(TimedCommand.run(
            ["/bin/sh", "-c", showing.command], input: showing.payload(for: card), timeout: timeout, grace: grace))
    }
    #endif

    /// Whether the agent's terminal shows, from tmux's answer about its pane and the command's.
    /// Either one saying no is enough. The command runs only when tmux did not already say no, and
    /// when it cannot tell, tmux's answer stands.
    public static func combine(tmux: Bool?, command: (() -> Bool?)?) -> Bool? {
        if tmux == false { return false }
        guard let command else { return tmux }
        return command() ?? tmux
    }
}
