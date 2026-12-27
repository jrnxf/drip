#if canImport(AppKit)
import DripCore
import Foundation

/// Starts the background drip that shows cards after this one has returned.
enum BackgroundDrip {
    /// The hidden command the background drip runs.
    static let command = "__background"

    /// The longest a drip handing its stack on waits for the background drip to show it.
    static let handOffWait: Int32 = 400

    /// Starts `drip __background` with `request`, as `spawn` and `Spawned.send` do. Returns false
    /// when it cannot be started.
    static func start(_ request: BackgroundRequest) -> Bool {
        spawn(handingOff: request.handOff != nil)?.send(request) ?? false
    }

    /// Starts `drip __background` in its own session, waiting for a request on its standard input,
    /// with nothing else inherited but a standard error that is a file, so it outlives this process
    /// and never holds a caller's pipe open (`out=$(drip ...)` would otherwise wait for it). One `handingOff` a stack says on its
    /// standard output when it shows the cards. A drip that asks starts one while its question
    /// shows, so the answer hands its stack on at once. Nil when it cannot be started.
    static func spawn(handingOff: Bool) -> Spawned? {
        guard let executable = Bundle.main.executablePath else { return nil }
        var pipe: [Int32] = [0, 0]
        guard Darwin.pipe(&pipe) == 0 else { return nil }
        let (reading, writing) = (pipe[0], pipe[1])
        var shown: [Int32] = [-1, -1]
        if handingOff, Darwin.pipe(&shown) != 0 { shown = [-1, -1] }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, reading, 0)
        if shown[1] >= 0 {
            posix_spawn_file_actions_adddup2(&actions, shown[1], 1)
        } else {
            posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        }
        // A file, as the log of a launchd agent that runs `drip follow`, nobody waits on: what goes
        // wrong with a click, such as an --on-click command that fails, is said there.
        var standardError = stat()
        if fstat(2, &standardError) == 0, standardError.st_mode & S_IFMT == S_IFREG {
            posix_spawn_file_actions_addinherit_np(&actions, 2)
        } else {
            posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var unblocked = sigset_t()
        sigemptyset(&unblocked)
        posix_spawnattr_setsigmask(&attributes, &unblocked)
        // A permission card's drip ignores SIGTERM to answer it; the drip it starts does not.
        var defaults = sigset_t()
        sigemptyset(&defaults)
        sigaddset(&defaults, SIGTERM)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        // Its own session: Ctrl-C or closing the terminal doesn't take the card with it. Every
        // descriptor not set up above is closed in the child.
        posix_spawnattr_setflags(
            &attributes,
            Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT))
        setInteractive(&attributes)

        var arguments: [UnsafeMutablePointer<CChar>?] = [strdup(executable), strdup(command), nil]
        defer { arguments.forEach { free($0) } }
        var environment: [UnsafeMutablePointer<CChar>?] =
            ProcessInfo.processInfo.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { environment.forEach { free($0) } }

        var pid = pid_t()
        let spawned = posix_spawn(&pid, executable, &actions, &attributes, &arguments, &environment)
        close(reading)
        if shown[1] >= 0 { close(shown[1]) }
        guard spawned == 0 else {
            close(writing)
            if shown[0] >= 0 { close(shown[0]) }
            return nil
        }
        // `drip follow` lives on and spawns one of these per card; none may stay a zombie.
        ChildReaper.reap(pid)
        return Spawned(pid: pid, writing: writing, shown: shown[0] >= 0 ? shown[0] : nil)
    }

    /// Has the process spawned with `attributes` run as an interactive one. Without it, a drip run by a
    /// launchd job with `ProcessType` `Background` passes that job's throttling on: the timer that has
    /// the card's window take the pointer (`PointerGate`) then ticks about 6 to 11 times a second
    /// instead of 60, with gaps of up to a second, and a click meant for the card can go to the
    /// window behind it. A process cannot lift this from itself, and no public call sets it at spawn, so it is
    /// looked up by name: on a macOS without it, the card shows as it did before.
    private static func setInteractive(_ attributes: inout posix_spawnattr_t?) {
        typealias SetProcessType = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
        // RTLD_DEFAULT, which Swift does not import.
        let anywhere = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(anywhere, "posix_spawnattr_setprocesstype_np") else { return }
        // POSIX_SPAWN_PROC_TYPE_DAEMON_INTERACTIVE: what launchd gives a job whose ProcessType is
        // Interactive.
        _ = unsafeBitCast(symbol, to: SetProcessType.self)(&attributes, 0x400)
    }

    /// A background drip waiting for its request. One never sent a request exits when this
    /// process does.
    final class Spawned {
        private let pid: pid_t
        private var writing: Int32?
        private let shown: Int32?

        fileprivate init(pid: pid_t, writing: Int32, shown: Int32?) {
            self.pid = pid
            self.writing = writing
            self.shown = shown
        }

        deinit {
            if let writing { close(writing) }
            if let shown { close(shown) }
        }

        /// Queues the background drip's cards and hands it `request`. A request that hands a
        /// stack on takes this drip's place in the queue, and returns once the background drip
        /// shows the cards, or after `handOffWait` milliseconds, so this drip's stack can go
        /// without the cards blinking out. Returns false when the request did not get through,
        /// and only the first request gets through.
        func send(_ request: BackgroundRequest) -> Bool {
            guard let writing, let data = try? request.encoded() else { return false }
            self.writing = nil
            // A card that comes back later takes its turn then, not now, or it would hold up the queue.
            if request.resurface == nil {
                CardQueue.enqueue(
                    pid: pid, cards: request.cards, adoptable: true,
                    after: request.handOff != nil ? CardQueue.mine?.name : nil)
            }
            // A closed pipe must fail the write, not kill drip.
            signal(SIGPIPE, SIG_IGN)
            let written = data.withUnsafeBytes { buffer -> Bool in
                var offset = 0
                while offset < buffer.count {
                    let count = write(writing, buffer.baseAddress! + offset, buffer.count - offset)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { return false }
                    offset += count
                }
                return true
            }
            close(writing)
            if written, request.handOff != nil, let shown {
                // The background drip closing its end unsaid means it shows nothing.
                var waiting = pollfd(fd: shown, events: Int16(POLLIN), revents: 0)
                var byte: UInt8 = 0
                if poll(&waiting, 1, handOffWait) > 0, read(shown, &byte, 1) == 0 { return false }
            }
            return written
        }
    }

    /// Tells the drip that handed its stack on that the cards show here now.
    static func sayShown() {
        signal(SIGPIPE, SIG_IGN)
        var byte: UInt8 = 1
        _ = write(1, &byte, 1)
        let null = open("/dev/null", O_WRONLY)
        if null >= 0 {
            dup2(null, 1)
            close(null)
        }
    }

    /// Reads the request a foreground drip wrote to standard input.
    static func readRequest() -> BackgroundRequest? {
        try? BackgroundRequest.decode(FileHandle.standardInput.readDataToEndOfFile())
    }
}

/// Lines cards up across every drip of this user, so they show one after another, in the order
/// the drips were run, instead of on top of each other.
///
/// Each showing drip holds a ticket: a file named for when it was queued and its pid, holding its
/// cards. The oldest ticket whose process is still alive shows; a drip that dies leaves a ticket
/// that the others skip and clean up. `QueueDirectory` keeps the tickets, `CardReplacement` decides
/// which cards a newer card with the same id replaces, and `CardAdoption` which cards a drip showing
/// a stack at the notch takes over.
enum CardQueue {
    /// The longest a drip waits for its turn before showing its cards anyway.
    static let patience: TimeInterval = 120

    /// In the user's own temporary directory, whatever `TMPDIR` says, so drips started from a shell
    /// with its own `TMPDIR` (a Nix shell, say) still line up with every other drip. `DRIP_QUEUE_DIR`,
    /// an absolute path, gives drips a queue of their own instead, as `scripts/mac-e2e.sh` does so the
    /// drip it tests never adopts, or is adopted by, the cards of every other drip on the Mac.
    private static let directory: String = {
        if let own = ProcessInfo.processInfo.environment["DRIP_QUEUE_DIR"], own.hasPrefix("/") { return own }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let base = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0
            ? String(cString: buffer) : NSTemporaryDirectory()
        return (base as NSString).appendingPathComponent("drip-queue")
    }()

    private static let queue = QueueDirectory(path: directory, isAlive: isAlive)

    /// This process's ticket, once it has waited for its turn.
    private(set) static var mine: QueueTicket?

    /// When this drip's cards were queued, in seconds since 1970: now, when it holds no ticket.
    static var queuedAt: Double {
        mine.flatMap { QueueTicket.queuedAt($0.name) } ?? Date().timeIntervalSince1970
    }
    /// The cards this process queues, kept for when it queues again after giving up its turn.
    private static var cards: [Card] = []
    /// Whether this process prints how its card ended, as `drip --result` does, so no other drip
    /// takes the card over: see `QueueTicket.reportsResult`. Set with the cards, so a ticket never
    /// goes out without it.
    private static var reportsResult = false
    private static var leavesAtExit = false

    /// Queues the cards of the process `pid`, as `QueueDirectory.enqueue` describes.
    static func enqueue(pid: pid_t, cards: [Card], adoptable: Bool = false, after parent: String? = nil) {
        queue.enqueue(pid: pid, cards: cards, adoptable: adoptable, after: parent)
    }

    /// Waits until every drip queued earlier has shown its cards, or until a showing drip has
    /// adopted all of this one's, queuing `cards`, or the cards it queued before when nil, and
    /// whether this process `reportsResult` with them. Past
    /// `patience`, it waits on only while an earlier drip's question waits for its answer, which
    /// never gives way, and never longer than a question waits. The ticket goes when this process
    /// exits.
    static func waitForTurn(cards: [Card]? = nil, reportsResult: Bool = false) {
        let me = getpid()
        join(cards: cards, reportsResult: reportsResult)
        let start = Date()
        var deadline = start.addingTimeInterval(patience)
        let longest = deadline.addingTimeInterval(Defaults.waitLimit)
        while !queue.isFirst(me), !isFullyAdopted {
            if Date() >= deadline {
                guard Date() < longest, let mine,
                      CardTurns.awaitsAnswer(before: mine.name, queue: queue.load(), isAlive: isAlive)
                else { break }
                deadline = Date().addingTimeInterval(1)
            }
            usleep(50_000)
        }
    }

    /// Takes this process's ticket, queuing `cards`, or the cards it queued before when nil, and
    /// whether it `reportsResult` with them, unless it has one already, as a background drip a stack
    /// was handed on to does. The ticket goes when this process exits.
    static func join(cards: [Card]? = nil, reportsResult: Bool = false) {
        let me = getpid()
        if let cards {
            self.cards = cards
            self.reportsResult = reportsResult
        }
        if queue.ticket(of: me) == nil { queue.enqueue(pid: me, cards: self.cards, reportsResult: self.reportsResult) }
        mine = queue.ticket(of: me)
        if !leavesAtExit {
            leavesAtExit = true
            atexit { CardQueue.leave() }
        }
    }

    /// Whether a showing drip adopted every card of this process's ticket.
    static var isFullyAdopted: Bool {
        guard let mine else { return false }
        return queue.load().first(where: { $0.name == mine.name })?.isFullyAdopted ?? false
    }

    /// Whether a showing drip adopted the card at `index` of this process's ticket.
    static func isAdopted(index: Int) -> Bool {
        guard let mine else { return false }
        return queue.claims(of: mine.name).contains(CardAdoption.claimKey(index: index))
    }

    /// The newer cards a stack showing for this process's ticket can adopt, oldest first.
    static func adoptable() -> [(ticket: String, index: Int, card: Card)] {
        guard let mine else { return [] }
        return CardAdoption.candidates(after: mine.name, queue: queue.load(), isAlive: isAlive)
    }

    /// Marks the card at `index` of `ticket` as adopted, so its own drip skips it.
    static func adopt(index: Int, in ticket: String) {
        claim(CardAdoption.claimKey(index: index), in: ticket)
    }

    /// Whether a newer card with the same id has replaced `card`, so it should not be shown.
    static func isReplaced(_ card: Card) -> Bool {
        guard card.id != nil, let mine else { return false }
        let tickets = queue.load()
        let ticket = tickets.first(where: { $0.name == mine.name }) ?? mine
        return CardReplacement.isReplaced(card, in: ticket, queue: tickets, isAlive: isAlive)
    }

    /// The newest card queued after `source` that should take the place of `showing` on screen,
    /// and its ticket.
    static func replacement(for showing: Card, after source: String) -> (ticket: String, card: Card)? {
        guard showing.id != nil else { return nil }
        return CardReplacement.replacement(for: showing, after: source, queue: queue.load(), isAlive: isAlive)
    }

    /// For each of this drip's cards on screen, the newest card queued after this drip's own ticket
    /// that should take its place, and its ticket, from one read of the queue.
    static func replacements(for showing: [Card]) -> [(ticket: String, card: Card)?] {
        guard let mine, showing.contains(where: { $0.id != nil }) else { return showing.map { _ in nil } }
        let tickets = queue.load()
        return showing.map { CardReplacement.replacement(for: $0, after: mine.name, queue: tickets, isAlive: isAlive) }
    }

    /// Whether this drip's cards that wait for you give way: a newer drip waits for its turn with a
    /// card this drip does not take in. Cards with an id in `except` take the place of a card on
    /// screen instead. A drip that `adopts` takes in every adoptable card itself.
    static func othersWait(except ids: Set<String>, adopts: Bool) -> Bool {
        guard let mine else { return false }
        return CardTurns.othersWait(after: mine.name, queue: queue.load(), isAlive: isAlive, except: ids, adopts: adopts)
    }

    /// Marks the card with `id` in `ticket` as taken over, so its own drip skips it.
    static func claim(_ id: String, in ticket: String) {
        queue.claim(id, in: ticket)
    }

    /// Marks every older card with the id of `card`, which this drip took over from `ticket`, as
    /// replaced for good: `ticket`'s drip exits once it has nothing left to show.
    static func supersede(with card: Card, from ticket: String) {
        guard let id = card.id else { return }
        queue.supersede(id, by: ticket)
    }

    /// Whether the drip that queued `ticket` still runs: its pid is alive and, when the ticket says
    /// when it started, started then. A drip killed before it could remove its ticket leaves one
    /// whose pid another process may get, which would otherwise hold up every card for `patience`.
    /// Every ticket is this user's, so a pid that cannot be signaled is not a drip.
    private static func isAlive(_ ticket: QueueTicket) -> Bool {
        guard let start = ticket.start else { return kill(ticket.pid, 0) == 0 }
        return HeldCards.processStartTime(ticket.pid) == start
    }

    /// Gives up this process's turn, for a drip that waits for something else before showing.
    static func leave() {
        queue.leave(getpid())
    }
}
#endif
