/// Which app a click on a card brings forward.
///
/// macOS sets `__CFBundleIdentifier` in the environment of everything an app starts, so a drip run
/// from a terminal, or from an agent's hook inside one, knows the terminal it came from.
public enum CardActivation {
    /// The `--activate` value that turns it off.
    public static let none = "none"

    /// The environment variable macOS sets to the bundle identifier of the app that started drip.
    public static let senderVariable = "__CFBundleIdentifier"

    /// `--activate` when given (`none` for no app), else the app drip was run from.
    public static func target(flag: String?, sender: String?) -> String? {
        if let flag {
            return flag == none ? nil : flag
        }
        return sender
    }

    /// The Herdr app, which shows the terminals herdr-core runs. herdr-core is a service, so no app
    /// started the sessions in it, and macOS names none in their environment.
    public static let herdrApp = "dev.herdr.app"

    /// The app that started drip, when the environment names one with a valid bundle identifier;
    /// else the Herdr app, in a terminal of herdr-core, also when tmux runs in that terminal.
    public static func sender(in environment: [String: String]) -> String? {
        if let sender = environment[senderVariable], isBundleIdentifier(sender) { return sender }
        guard let terminal = environment[TerminalPane.herdrTerminalVariable],
              TerminalPane.isHerdrTerminal(terminal)
        else { return nil }
        return herdrApp
    }

    /// Whether `text` looks like a bundle identifier: letters, digits, hyphens and dots, such as
    /// `com.apple.Terminal`, without empty components.
    public static func isBundleIdentifier(_ text: String) -> Bool {
        let components = text.split(separator: ".", omittingEmptySubsequences: false)
        return text.count <= 255 && components.allSatisfy { component in
            !component.isEmpty && component.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    /// Whether `text` is a bundle identifier as someone types one for `--activate` or `--app`: it
    /// also has a dot, as `com.apple.Terminal` does, so an app's name or a mistyped word is an error
    /// instead of a click that brings nothing forward.
    public static func isTypedBundleIdentifier(_ text: String) -> Bool {
        isBundleIdentifier(text) && text.contains(".")
    }
}

/// The tmux pane or the Herdr app terminal drip runs in: a click on the card selects it once the
/// terminal is in front, so the click lands on the session, not just the app. Any other multiplexer
/// or terminal is a recipe for `--on-click`.
public struct TerminalPane: Equatable, Sendable, Codable {
    /// tmux's server socket, the first field of `TMUX`.
    public var tmuxSocket: String?
    /// tmux's pane id, such as `%3`, from `TMUX_PANE`.
    public var tmuxPane: String?
    /// herdr-core's address of the terminal, such as `t7`, from `HC_TERMINAL_ID`, as `herdr-app ls`
    /// lists it.
    public var herdrTerminal: String?

    public init(tmuxSocket: String? = nil, tmuxPane: String? = nil, herdrTerminal: String? = nil) {
        self.tmuxSocket = tmuxSocket
        self.tmuxPane = tmuxPane
        self.herdrTerminal = herdrTerminal
    }

    /// The variable herdr-core sets in each terminal it runs, to the terminal's address.
    public static let herdrTerminalVariable = "HC_TERMINAL_ID"

    /// The pane the environment names: tmux's, which is the inner one when tmux runs in a terminal
    /// of herdr-core, else herdr-core's terminal; nil when it names none.
    public init?(environment: [String: String]) {
        func value(_ name: String) -> String? {
            environment[name].flatMap { $0.isEmpty ? nil : $0 }
        }
        if let pane = value("TMUX_PANE"), Self.isPaneID(pane, prefix: "%"),
           let socket = value("TMUX")?.split(separator: ",", maxSplits: 1).first.map(String.init),
           socket.hasPrefix("/")
        {
            self.init(tmuxSocket: socket, tmuxPane: pane)
        } else if let terminal = value(Self.herdrTerminalVariable), Self.isHerdrTerminal(terminal) {
            self.init(herdrTerminal: terminal)
        } else {
            return nil
        }
    }

    /// A herdr-core terminal address: `t`, then lowercase letters and digits only, so it is never
    /// read as an option and needs no escaping in JSON.
    static func isHerdrTerminal(_ text: String) -> Bool {
        guard text.hasPrefix("t") else { return false }
        let rest = text.dropFirst()
        return !rest.isEmpty && rest.count <= 12 && rest.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) }
    }

    /// A pane id: the prefix, then digits only, so it is never read as an option or a command.
    static func isPaneID(_ text: String, prefix: String) -> Bool {
        guard text.hasPrefix(prefix) else { return false }
        let digits = text.dropFirst(prefix.count)
        return !digits.isEmpty && digits.count <= 12 && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The commands that bring this pane forward in its terminal, each as the program and its
    /// arguments: show the pane's window in the client attached to the pane's session, then the pane.
    /// In the Herdr app: show the terminal's space and tab, and focus it.
    public var selectCommands: [[String]] {
        if let terminal = herdrTerminal {
            return [["herdr-app", "do", "agent.focus", "{\"terminal\":\"\(terminal)\"}"]]
        }
        guard let pane = tmuxPane, let socket = tmuxSocket else { return [] }
        return [
            ["tmux", "-S", socket, "select-window", "-t", pane],
            ["tmux", "-S", socket, "select-pane", "-t", pane],
        ]
    }
}

extension TerminalPane {
    /// The command whose output `isShowing(herdrList:terminal:)` reads.
    public static let herdrListCommand = ["herdr-app", "ls"]

    /// Whether `herdr-app ls` output says the Herdr app's window shows `terminal`: it is in the
    /// active tab of the active space, in any pane of that tab. Nil when the output cannot be read
    /// or lists no such terminal, as when the window is closed.
    public static func isShowing(herdrList output: String, terminal: String) -> Bool? {
        guard let spaces = (try? JSONValue(parsing: output))?["spaces"]?.elements else { return nil }
        var showing: Bool?
        for space in spaces {
            for tab in space["tabs"]?.elements ?? [] {
                let holds = (tab["terminals"]?.elements ?? []).contains { $0["terminal"]?.string == terminal }
                guard holds else { continue }
                if space["active"] == .bool(true), tab["active"] == .bool(true) { return true }
                showing = false
            }
        }
        return showing
    }
}

extension TerminalPane {
    /// A tmux client, as `tmuxClientFormat` lists it.
    public struct TmuxClient: Equatable, Sendable {
        public var pid: Int32
        public var name: String
        public var session: String
        /// When it was last used, in seconds since 1970.
        public var activity: Int

        public init(pid: Int32, name: String, session: String, activity: Int) {
            self.pid = pid
            self.name = name
            self.session = session
            self.activity = activity
        }
    }

    /// The `list-clients -F` format `clients(fromTmuxList:)` reads.
    public static let tmuxClientFormat = "#{client_pid}\t#{client_name}\t#{client_session}\t#{client_activity}"

    /// The `display-message -p` format `isShowing(tmuxDisplay:)` reads.
    public static let tmuxShowingFormat = "#{pane_active} #{window_active} #{session_attached}"

    /// The clients in tmux's `list-clients -F tmuxClientFormat` output; lines it cannot read are left out.
    public static func clients(fromTmuxList output: String) -> [TmuxClient] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, let pid = Int32(fields[0]), !fields[1].isEmpty, let activity = Int(fields[3])
            else { return nil }
            return TmuxClient(pid: pid, name: fields[1], session: fields[2], activity: activity)
        }
    }

    /// The client that shows `session`: the one used last among those attached to it, else the one
    /// used last of all, which a click switches to the session. Nil without a client.
    public static func client(for session: String, among clients: [TmuxClient]) -> TmuxClient? {
        let newest = { (clients: [TmuxClient]) in clients.max { $0.activity < $1.activity } }
        return newest(clients.filter { $0.session == session }) ?? newest(clients)
    }

    /// Whether tmux's `display-message -p tmuxShowingFormat` output says the pane shows: the active
    /// pane of its session's active window, with a client attached. Nil when it cannot be read.
    public static func isShowing(tmuxDisplay output: String) -> Bool? {
        let fields = output.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        guard fields.count == 3 else { return nil }
        return fields[0] == 1 && fields[1] == 1 && fields[2] > 0
    }

    /// What drip logs when `command`, one of `selectCommands`, failed: the command, then the first
    /// line it wrote to stderr, or else why it stopped.
    public static func selectFailure(_ command: [String], stderr: String, reason: String) -> String {
        let said = stderr.split(whereSeparator: \.isNewline).first.map { String($0.prefix(300)) }
        return "cannot bring the agent's pane forward: \(command.joined(separator: " ")): \(said ?? reason)"
    }
}
