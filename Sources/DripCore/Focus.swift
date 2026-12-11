/// What an agent's card does while the terminal the agent runs in is in front: you are likely
/// watching it already.
public enum WhenFocused: String, CaseIterable, Sendable, Codable {
    /// A card that counts down comes without a sound and with a short countdown. A card that waits
    /// for you shows as any other.
    case quiet
    /// As any other card.
    case show
    /// No card at all, not even one that waits for you, but only when drip knows the agent's own
    /// tmux pane, or the terminal its `--showing` command names, is the one in front and you used
    /// the keyboard or mouse within `away_after`; when it only knows the terminal app is, as `quiet`.
    case skip

    public static let `default` = WhenFocused.quiet

    /// How long a quiet card counts down.
    public static let quietSeconds = 1.5

    /// How recently you must have used the keyboard or mouse for drip to take it that you are at the
    /// screen, watching the terminal in front, unless `away_after` says otherwise. A minute is long
    /// enough to read what an agent wrote without touching anything, and short enough that a terminal
    /// left in front while you are away still raises its cards.
    public static let defaultAwayAfter = 60.0

    /// How long a waiting card skipped because you were watching is given, before drip looks again:
    /// if the agent still waits and you are no longer watching, the card shows then. Long enough
    /// for an answer typed in the terminal to take the card away first, short enough that an agent
    /// left waiting after you looked away is not forgotten.
    public static let resurfaceDelay = 30.0

    /// Where the agent's terminal is, as drip can tell.
    public struct Front: Equatable, Sendable {
        /// Whether the app a click on the card brings forward is the frontmost app.
        public var app: Bool
        /// Whether the agent's own tmux pane is the one showing, in an attached client, or the
        /// `--showing` command says its terminal shows; nil when drip cannot tell, as outside tmux
        /// with no such command.
        public var pane: Bool?
        /// Seconds since the keyboard or mouse was last used; nil when drip cannot tell, which counts
        /// as just now.
        public var idle: Double?
        /// The bundle identifier of the frontmost app, for the debug log, `none` when macOS reports no app in front; nil when drip cannot tell.
        public var frontmost: String?
        /// The agent's terminal when one of its windows is the topmost ordinary window on a display,
        /// even though another app is still the active one; `none` when it is not; nil when drip cannot tell.
        public var topmostVisible: String?

        public init(
            app: Bool, pane: Bool? = nil, idle: Double? = nil, frontmost: String? = nil, topmostVisible: String? = nil
        ) {
            self.app = app
            self.pane = pane
            self.idle = idle
            self.frontmost = frontmost
            self.topmostVisible = topmostVisible
        }

        /// Whether you are likely at the screen, having used the keyboard or mouse within `awayAfter`
        /// seconds: a terminal in front of an empty room is not watched.
        func present(awayAfter: Double) -> Bool {
            (idle ?? 0) < awayAfter
        }

        /// Whether the agent's terminal is in front: its pane showing in the app in front, or, when
        /// drip cannot tell the pane, the app in front.
        public var inFront: Bool {
            if let pane { return pane && app }
            return app
        }

        /// Whether you are likely watching the agent's terminal: at the screen, with it in front.
        public func watching(awayAfter: Double) -> Bool {
            present(awayAfter: awayAfter) && inFront
        }
    }

    /// `card` as it shows while the terminal is where `front` says, or nil when it does not show.
    /// Several sessions often share one terminal app, so a card is only ever skipped on the pane's
    /// word, not the app's, and a card that waits for you is only ever skipped, never quieted: it is
    /// on you either way.
    public func apply(to card: Card, front: Front, awayAfter: Double = WhenFocused.defaultAwayAfter) -> Card? {
        guard self != .show, front.watching(awayAfter: awayAfter) else { return card }
        if self == .skip, front.pane == true { return nil }
        guard !card.waits else { return card }
        var card = card
        card.sound = .none
        card.seconds = min(card.seconds, Self.quietSeconds)
        return card
    }
}

extension CardResolver {
    /// `DRIP_WHEN_FOCUSED`, then the config's `when_focused`, then quiet.
    public var whenFocused: WhenFocused {
        environment.whenFocused ?? config.whenFocused ?? .default
    }

    /// `DRIP_AWAY_AFTER`, then the config's `away_after`, then a minute.
    public var awayAfter: Double {
        environment.awayAfter ?? config.awayAfter ?? WhenFocused.defaultAwayAfter
    }
}

/// Whether you went to the agent's terminal while its permission card waits, for an agent that holds
/// its own prompt until the hook returns: the card then goes, so the prompt shows. Only a terminal
/// that comes to the front counts, not one in front already, which you may have left there and come
/// back to: the card is what you came back to.
public struct TerminalArrival: Sendable {
    private var wasInFront: Bool?

    public init() {}

    /// Whether the terminal came to the front since the last look, from where it is now.
    public mutating func arrived(_ front: WhenFocused.Front) -> Bool {
        defer { wasInFront = front.inFront }
        return wasInFront == false && front.inFront
    }
}

/// `drip watching`: whether you are watching a terminal, by the detection a card makes before it
/// shows, for a recipe to keep itself quiet by.
public enum Watching {
    public enum Answer: Equatable, Sendable {
        /// The terminal is in front, its pane showing when one was given, and you are at the screen.
        case watching
        case notWatching
        /// drip has no terminal app to look at.
        case unknown

        /// 0 for watching, 1 for not or cannot tell, which a script takes for not, so its card shows.
        public var status: Int32 {
            switch self {
            case .watching: return ExitStatus.shown
            case .notWatching: return ExitStatus.notWatching
            case .unknown: return ExitStatus.cannotTell
            }
        }
    }

    /// The answer for a card that stands for the terminal: its `activate` the app, its `pane` the tmux
    /// pane. `front` and `paneShowing` look at the screen and ask tmux, the pane only when it matters:
    /// the app in front and you at it.
    public static func answer(
        for card: Card, awayAfter: Double, front: (Card) -> WhenFocused.Front, paneShowing: (Card) -> Bool?
    ) -> Answer {
        guard card.activate != nil else { return .unknown }
        var found = front(card)
        if found.pane == nil, found.app, found.present(awayAfter: awayAfter) {
            found.pane = paneShowing(card)
        }
        return found.watching(awayAfter: awayAfter) ? .watching : .notWatching
    }
}
