#if os(WASI)
import FoundationEssentials
#else
import Foundation
#endif

/// A plain card from a tool on another machine that is no coding agent, as `drip-remote-hook card`
/// queues it: a line with `drip` (the format, 1), `time`, `machine` and `card`, the tool's JSON
/// object, and nothing else. drip reads `title`, `kind`, `detail`, `open`, `id` and `stay` from
/// `card`, by the names of `drip`'s own arguments, checks each one and cuts the title and the detail
/// to their limits, and ignores the rest. Nothing in it runs a command on this Mac: the kind only
/// picks a preset this Mac has, the card's button only opens an http or https URL, and a click
/// brings forward the app `drip follow` names.
public struct RemoteCard: Equatable, Sendable {
    /// Seconds since 1970, on the remote clock until `drip follow` moves it onto this Mac's.
    public var time: Double
    public var machine: String
    public var title: String
    /// The preset that gives the card its look, as `drip <kind>` takes one; nil for the default. A
    /// kind that is no preset on this Mac shows with the default look too.
    public var kind: String?
    /// The gray text under the title; nil for none.
    public var detail: String?
    /// The http or https URL the card's Open button opens; nil for no button.
    public var open: String?
    /// The sender's own name for the card: a newer card with the same id from the same machine
    /// replaces it. Nil for a card that replaces none.
    public var id: String?
    /// Whether the card stays until it is clicked or replaced, as `--stay` keeps one.
    public var stay: Bool

    /// The most of a card's JSON the hook queues, in bytes.
    public static let inputLimit = 64 * 1024
    /// The most characters of the title and the detail a card keeps: more than its lines show.
    public static let titleLimit = 200
    public static let detailLimit = 1000
    /// The most characters of a kind drip keeps, to say in its log: no preset's name is as long.
    public static let kindLimit = 64
    /// The longest URL, in characters. A longer one is refused, not cut: a cut URL opens another page.
    public static let openLimit = 2048
    /// The longest id drip keeps as it is, in characters. A longer one becomes its hash.
    public static let idLimit = 64
    /// The keys of a card's line, in the order the hook writes them. The hook pastes the tool's
    /// JSON in as the last value, unchecked: a line with any other key, or a key twice, has JSON
    /// that broke out of `card` to set the line's own keys, and is refused.
    static let lineKeys = ["drip", "time", "machine", "card"]
    /// The label of the button that opens `open`.
    public static let buttonLabel = "Open"

    public init(
        time: Double, machine: String, title: String, kind: String? = nil, detail: String? = nil, open: String? = nil,
        id: String? = nil, stay: Bool = false
    ) {
        self.time = time
        self.machine = machine
        self.title = title
        self.kind = kind
        self.detail = detail
        self.open = open
        self.id = id
        self.stay = stay
    }

    /// Reads a line of the queue whose JSON is `object`. Throws a `UsageError` for a line with other
    /// keys than `lineKeys`, a card with no title, a kind, detail, open or id that is not a string, a
    /// stay that is not true or false, or a URL that is not http or https or is longer than `openLimit`.
    init(object: JSONValue) throws {
        guard object.members?.map(\.key) == Self.lineKeys else {
            throw UsageError("a card line with keys other than \(Self.lineKeys.joined(separator: ", ")), each once")
        }
        let time = try RemoteEvent.time(of: object)
        guard let machine = object["machine"]?.string, RemoteEvent.isMachineName(machine) else {
            throw UsageError("no machine name")
        }
        guard let fields = object["card"], fields.members != nil else {
            throw UsageError("no card")
        }
        guard let title = CardText.line(fields["title"]?.string, limit: Self.titleLimit) else {
            throw UsageError("a card with no title")
        }
        // A number id would otherwise be dropped in silence, and each update would stack a new card.
        for key in ["kind", "detail", "open", "id"] {
            if let value = fields[key], value != .null, value.string == nil {
                throw UsageError("a card's \(key) that is not a string")
            }
        }
        // "yes" or 1 would otherwise be dropped in silence, and the card would not stay.
        var stay = false
        if let value = fields["stay"], value != .null {
            guard case let .bool(flag) = value else {
                throw UsageError("a card's stay that is not true or false")
            }
            stay = flag
        }
        var open: String?
        if let text = fields["open"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            guard text.count <= Self.openLimit else {
                throw UsageError("a card's open longer than \(Self.openLimit) characters")
            }
            guard Self.isWebURL(text) else {
                throw UsageError("a card's open that is not an http or https URL")
            }
            open = text
        }
        self.init(
            time: time, machine: machine, title: title,
            kind: CardText.line(fields["kind"]?.string, limit: Self.kindLimit),
            detail: CardText.line(fields["detail"]?.string, limit: Self.detailLimit), open: open,
            id: fields["id"]?.string.flatMap(Self.id(_:)), stay: stay)
    }

    /// The id a card keeps for the sender's `text`: `text` itself when it is up to `idLimit`
    /// characters of letters, digits and `. _ : / # -`, and does not start with `h-`. Any other id
    /// becomes `h-` and the FNV-1a 64-bit hash of all of it in hex, so two ids never merge into one,
    /// and a kept id never looks like a hash. Never `@`, which comes before the machine. Nil for an
    /// empty id.
    static func id(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let kept = text.count <= idLimit && !text.hasPrefix("h-")
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._:/#-".contains($0)) }
        if kept { return text }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return "h-" + String(repeating: "0", count: 16 - hex.count) + hex
    }

    /// Whether `text` is an http or https URL with a host, of printable ASCII only, that both
    /// `URLComponents` and `URL` read, so the button opens a web page in the browser and never a
    /// file, a script or another app.
    static func isWebURL(_ text: String) -> Bool {
        guard text.allSatisfy({ $0.isASCII && ($0.asciiValue ?? 0) > 0x20 && $0.asciiValue != 0x7F }) else { return false }
        guard let parts = URLComponents(string: text), URL(string: text) != nil,
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty
        else { return false }
        return true
    }

    /// Seconds between the card and `now`; none for a card from a remote clock ahead of this one.
    public func age(now: Double) -> Double {
        max(0, now - time)
    }

    /// The environment the card's settings read: `drip follow`'s own, for the config, the state and
    /// the `DRIP_*` settings, without the variables of a session on this Mac.
    public func environment(over local: [String: String]) -> [String: String] {
        local.filter { !RemoteEvent.localSessionVariables.contains($0.key) }
    }

    /// The id of the card it shows: `card:<id>@<machine>`, so it never replaces a card of an agent
    /// or of another machine. Nil for a card that replaces none.
    public var cardID: String? {
        id.map { AgentHook.Origin(machine: machine).qualified("card:\($0)") }
    }

    /// The card it shows, by `resolver`'s settings, as `drip` shows a card of this kind, title and
    /// detail: the title after the machine's name, an Open button for the URL, and `cardID`. A kind
    /// that is no preset of `resolver`'s shows with the default look, as a card with no kind does:
    /// the tool that sent it cannot see this Mac's config, and a card is worth more than its look.
    /// A click brings `activate` forward and runs nothing.
    public func card(resolver: CardResolver, activate: String?) throws -> Card {
        var resolver = resolver
        resolver.environment.sender = activate
        resolver.environment.pane = nil
        resolver.environment.forwarded = [:]
        let flags = CardFlags(
            detail: detail, stay: stay, open: open, button: open == nil ? nil : Self.buttonLabel,
            id: cardID)
        let preset = kind.flatMap { resolver.presets[$0] == nil ? nil : $0 }
        return try resolver.resolve(kind: preset, title: "\(machine): \(title)", flags: flags)
    }
}

extension FollowReader {
    /// A line of the queue, without the `=` before it: a card when it has `card`, else an agent's
    /// event, or why it is neither. A line with `card` is never an agent's event, even with `agent`:
    /// only a card's JSON could have put `agent` there.
    static func entry(_ text: String) -> Line {
        do {
            let object = try RemoteEvent.object(line: text)
            if object["card"] != nil {
                return .card(try RemoteCard(object: object))
            }
            return .event(.success(try RemoteEvent(object: object)))
        } catch let error as UsageError {
            return .event(.failure(error))
        } catch {
            return .event(.failure(UsageError("\(error)")))
        }
    }
}
