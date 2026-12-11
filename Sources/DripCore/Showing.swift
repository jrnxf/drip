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
