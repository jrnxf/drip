#if os(WASI)
import FoundationEssentials
#else
import Foundation
#endif

/// The eight named system colors `--color` accepts.
public enum SystemColor: String, CaseIterable, Sendable, Codable {
    case green, orange, red, blue, purple, pink, yellow, gray
}

/// A card's accent color: a system color that adapts to light and dark, or a fixed sRGB value.
public enum CardColor: Equatable, Sendable, Codable {
    case system(SystemColor)
    case rgb(red: UInt8, green: UInt8, blue: UInt8)

    /// Parses `#rrggbb` or one of the system color names. Case-insensitive.
    public init?(parsing text: String) {
        let lowered = text.lowercased()
        if let name = SystemColor(rawValue: lowered) {
            self = .system(name)
            return
        }
        guard lowered.hasPrefix("#"), lowered.count == 7,
              lowered.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(lowered.dropFirst(), radix: 16)
        else { return nil }
        self = .rgb(
            red: UInt8((value >> 16) & 0xFF),
            green: UInt8((value >> 8) & 0xFF),
            blue: UInt8(value & 0xFF)
        )
    }
}

/// An SF Symbol, an image file, an app's own icon, a bundled agent mark, or no icon at all.
public enum Icon: Equatable, Sendable, Codable {
    case none
    case symbol(String)
    /// A path to an image file, drawn as it is, never tinted.
    case image(String)
    /// The icon of the app with this bundle identifier, such as `com.openai.chat`.
    case app(String)
    /// A coding agent's mark that drip bundles, by its `AgentMark` name, such as `claude`.
    case mark(String)

    /// The prefix that names an app by its bundle identifier.
    public static let appPrefix = "app:"
    /// The file extensions taken as images without a slash in the path.
    static let imageExtensions = [".png", ".jpg", ".jpeg", ".gif", ".heic", ".tif", ".tiff", ".pdf", ".icns"]

    /// `none` means no icon; `app:` and a bundle identifier name an app; `mark:` and a name a
    /// bundled agent mark; a value containing a slash or ending in an image file extension is a path;
    /// anything else is an SF Symbol name.
    public init(parsing text: String) {
        let lowered = text.lowercased()
        if text == "none" {
            self = .none
        } else if text.hasPrefix(Self.appPrefix) {
            self = .app(String(text.dropFirst(Self.appPrefix.count)))
        } else if text.hasPrefix(AgentMark.prefix) {
            self = .mark(String(text.dropFirst(AgentMark.prefix.count)))
        } else if text.contains("/") || Self.imageExtensions.contains(where: lowered.hasSuffix) {
            self = .image(text)
        } else {
            self = .symbol(text)
        }
    }

    /// Why the icon cannot be used, or nil when it can: an `app:` icon needs a bundle identifier,
    /// and a `mark:` icon one of the bundled marks.
    public var problem: String? {
        switch self {
        case let .app(identifier) where !CardActivation.isBundleIdentifier(identifier):
            return "'\(Self.appPrefix)\(identifier)' does not name an app by its bundle identifier, such as app:com.apple.Terminal"
        case let .mark(name) where AgentMark.named(name) == nil:
            let names = AgentMark.all.map { AgentMark.prefix + $0.name }.joined(separator: ", ")
            return "'\(AgentMark.prefix)\(name)' is not a mark drip bundles: \(names)"
        default:
            return nil
        }
    }

    /// The icon with an image's path made absolute: `~` expanded, and a relative path taken from
    /// `directory`. The card may be drawn by another drip, started somewhere else, or replayed
    /// from the history later.
    public func resolved(from directory: String) -> Icon {
        guard case let .image(path) = self else { return self }
        let expanded = (path as NSString).expandingTildeInPath
        guard !expanded.hasPrefix("/") else { return .image(expanded) }
        return .image(((directory as NSString).appendingPathComponent(expanded) as NSString).standardizingPath)
    }
}

/// A system sound from /System/Library/Sounds, a sound file, or silence.
public enum Sound: Equatable, Sendable, Codable {
    case none
    case named(String)
    case file(String)

    /// `none` mutes; a value containing a slash or ending in a sound file extension is a path;
    /// anything else is a system sound name such as `Glass`.
    public init(parsing text: String) {
        let lowered = text.lowercased()
        if text == "none" {
            self = .none
        } else if text.contains("/") || [".aiff", ".aif", ".wav"].contains(where: lowered.hasSuffix) {
            self = .file(text)
        } else {
            self = .named(text)
        }
    }
}

/// How much a card moves. Reduce Motion in System Settings caps this at `subtle`.
public enum Motion: String, CaseIterable, Sendable, Codable {
    /// The drop out of the notch, on its springs.
    case full
    /// Fades only.
    case subtle
    /// Appears and disappears at once.
    case none

    /// This setting, capped at `subtle` when the system asks for reduced motion.
    public func capped(reduceMotion: Bool) -> Motion {
        reduceMotion && self == .full ? .subtle : self
    }
}

/// Scales fonts, icon and padding.
public enum CardSize: String, CaseIterable, Sendable, Codable {
    case compact, regular, large

    public var scale: Double {
        switch self {
        case .compact: return 0.85
        case .regular: return 1.0
        case .large: return 1.25
        }
    }
}

/// A named look, its icon, color and sound, and optionally a visible time.
public struct Preset: Equatable, Sendable {
    public var name: String
    public var icon: Icon
    public var color: CardColor
    public var sound: Sound
    public var seconds: Double?
    /// The SF Symbol of the state's mark alone, without its disc, which the ring at the notch shows
    /// when a card's icon is not the preset's own. Nil for a custom preset.
    public var glyph: String?

    public init(
        name: String, icon: Icon, color: CardColor, sound: Sound, seconds: Double? = nil, glyph: String? = nil
    ) {
        self.name = name
        self.icon = icon
        self.color = color
        self.sound = sound
        self.seconds = seconds
        self.glyph = glyph
    }

    public static let ok = Preset(
        name: "ok", icon: .symbol("checkmark.circle.fill"), color: .system(.green), sound: .named("Submarine"),
        glyph: "checkmark")
    public static let warn = Preset(
        name: "warn", icon: .symbol("exclamationmark.circle.fill"), color: .system(.orange), sound: .named("Bottle"),
        glyph: "exclamationmark")
    public static let fail = Preset(
        name: "fail", icon: .symbol("xmark.circle.fill"), color: .system(.red), sound: .named("Sosumi"),
        glyph: "xmark")
    public static let info = Preset(
        name: "info", icon: .symbol("info.circle.fill"), color: .system(.blue), sound: .named("Blow"),
        glyph: "info")

    /// The built-in presets, in the order help text lists them.
    public static let builtIn: [Preset] = [.ok, .warn, .fail, .info]

    /// The preset used when no kind is given.
    public static let defaultName = "info"
}

/// Fixed numbers from the CLI spec.
public enum Defaults {
    public static let seconds = 4.5
    public static let secondsRange: ClosedRange<Double> = 0.5...60
    /// The longest a card that waits for you stays, should nothing click or replace it.
    public static let waitLimit: Double = 600
    /// The longest a permission card with Allow and Deny waits for a click: nine minutes, a minute
    /// short of the ten Claude Code and Codex give a hook, so drip always answers in time.
    public static let approveWait: Double = 540
    /// The most cards on screen at once.
    public static let stackMax = 3
    public static let stackMaxRange: ClosedRange<Int> = 1...6
    /// `stack_delay`, in seconds: the pause after a card is fully in before the next drops in.
    public static let stackDelayRange: ClosedRange<Double> = 0...5
    /// `history`: how many cards the history keeps; 0 keeps none.
    public static let historyRange: ClosedRange<Int> = 0...1000
    /// The most cards the history keeps unless `history` says otherwise.
    public static let history = 1000
    /// `away_after`, in seconds: 0 never takes you to be at the screen.
    public static let awayAfterRange: ClosedRange<Double> = 0...3600
    /// A number as a setting's message says it: 60, not 60.0.
    public static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
    public static let size = CardSize.regular
    public static let motion = Motion.full
    /// The longest `drip run` title, in characters: only the command is cut, so the outcome after
    /// it always shows inside the title's lines.
    public static let runTitleLimit = 80
    /// The most lines the title and the detail wrap to; the last one ends in an ellipsis when the
    /// text runs on.
    public static let titleLines = 2
    public static let detailLines = 3
    /// The longest button label, in characters.
    public static let buttonLimit = 24
    /// The longest `--id`, in characters.
    public static let idLimit = 200
}

/// A button on the card. A click opens `open` when it is set and dismisses the card; a drip that
/// waits for the card exits 0 when the button was clicked and 5 when it was not. A question can
/// also have a second button, `decline`, that answers no: a click on it exits 1.
public struct CardAction: Equatable, Sendable, Codable {
    public var label: String
    public var open: String?
    /// The label of the button that answers no, left of `label`'s; nil for none.
    public var decline: String?

    public init(label: String, open: String?, decline: String? = nil) {
        self.label = label
        self.open = open
        self.decline = decline
    }
}

/// The button a click on a card's buttons landed on.
public enum CardAnswer: Equatable, Sendable {
    /// The card's button, or a question's yes.
    case yes
    /// A question's no.
    case no
}

/// A fully resolved card, ready to render.
public struct Card: Equatable, Sendable, Codable {
    /// The preset name the card was built from.
    public var kind: String
    public var title: String
    public var detail: String?
    public var icon: Icon
    /// The preset's own icon, used when `icon` names a symbol that does not exist.
    public var fallbackIcon: Icon
    public var color: CardColor
    public var sound: Sound
    public var seconds: Double
    public var size: CardSize
    public var motion: Motion
    /// True when the card has its outline whatever the system says, as the config's `contrast` or
    /// `DRIP_CONTRAST` asks; nil leaves it to Increase Contrast. Never false, so a card without it
    /// encodes as it did before, and an older card reads.
    public var contrast: Bool?
    /// A button on the card; nil for none.
    public var action: CardAction?
    /// Names what the card is about, such as an agent session: a newer card with the same id
    /// replaces this one while it waits, or takes its place on screen. Nil for none.
    public var id: String?
    /// The bundle identifier of the app a click on the card brings forward; nil for none.
    public var activate: String?
    /// The terminal pane drip was run in, which a click selects once `activate` is in front; nil
    /// when drip cannot tell, or when the card brings forward another app.
    public var pane: TerminalPane?
    /// The command a click on the card runs, after it brings `activate` forward; nil for none.
    public var onClick: OnClick?
    /// The command that says whether the agent's terminal shows now, from `drip hook --showing`,
    /// with the same payload as `onClick`; nil for none.
    public var showing: OnClick?
    /// Set for a card that waits for you rather than counting down `seconds`: it stays until it is
    /// clicked or replaced, and gives way to a card waiting for its turn, but never stays longer
    /// than this. Nil for a card that counts down.
    public var waitLimit: Double?

    public init(
        kind: String,
        title: String,
        detail: String? = nil,
        icon: Icon,
        fallbackIcon: Icon? = nil,
        color: CardColor,
        sound: Sound,
        seconds: Double = Defaults.seconds,
        size: CardSize = Defaults.size,
        motion: Motion = Defaults.motion
    ) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.icon = icon
        self.fallbackIcon = fallbackIcon ?? icon
        self.color = color
        self.sound = sound
        self.seconds = seconds
        self.size = size
        self.motion = motion
    }

    /// Whether the card asks a question: it has a button with nothing to open, and only drip's exit
    /// status reports the click.
    public var asksQuestion: Bool {
        action != nil && action?.open == nil
    }

    /// Whether the card went unanswered, so that drip exits 5: it asked a question, and its button was
    /// not clicked. A card with an `--open` button asks nothing, so it never goes unanswered.
    public func goesUnanswered(clicked: Bool) -> Bool {
        asksQuestion && !clicked
    }

    /// Whether the card waits for an answer to its question: it never gives way to another card,
    /// and stays until it is answered, replaced or its wait limit runs out.
    public var waitsForAnswer: Bool {
        asksQuestion && waits
    }

    /// Whether the ring's place at the notch shows the waiting mark, a white dot that sends out a
    /// soft ping, instead of a ring: a card that waits for you has no countdown to show. A card with
    /// a button shows the button there instead.
    public var showsWaitingMark: Bool {
        waits && action == nil
    }

    /// Whether the card takes clicks: on its button, anywhere to bring the sending app forward or run
    /// its `--on-click` command, or anywhere to take away a card that waits for you.
    public var isClickable: Bool {
        action != nil || opensOnClick || waits
    }

    /// Whether a click anywhere on the card does something: brings an app forward, or runs a command.
    public var opensOnClick: Bool {
        activate != nil || onClick != nil
    }

    /// Whether the card waits for you instead of counting down.
    public var waits: Bool {
        waitLimit != nil
    }

    /// How long the card stays when nothing holds, clicks or replaces it.
    public var duration: Double {
        waitLimit ?? seconds
    }

    /// The state's mark the ring at the notch shows when the icon is not the state's own, such as an
    /// agent's app icon: the icon then says who, and the ring what. Nil when the icon is the preset's
    /// or there is no icon, and for a custom preset.
    public var ringGlyph: String? {
        guard icon != fallbackIcon && icon != .none else { return nil }
        return Preset.builtIn.first { $0.name == kind }?.glyph
    }

    /// Whether the notch shows the card's icon: every card keeps its icon, a card that stays and a
    /// question too, unless it has none.
    public var showsIconAtNotch: Bool {
        icon != .none
    }

    /// Whether VoiceOver reads the card out before whatever it is reading: a failure, a question, or
    /// a card that stays for you.
    public var isUrgent: Bool {
        kind == Preset.fail.name || asksQuestion || waits
    }

    /// A card that uses every value of `preset`.
    public init(preset: Preset, title: String, detail: String? = nil) {
        self.init(
            kind: preset.name,
            title: title,
            detail: detail,
            icon: preset.icon,
            color: preset.color,
            sound: preset.sound,
            seconds: preset.seconds ?? Defaults.seconds
        )
    }
}
