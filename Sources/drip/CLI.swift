import DripCore
import Foundation

/// Shows and renders cards. The macOS implementation is in HUDWindow.swift and Render.swift.
protocol CardDisplay {
    /// Shows the cards one after another, after any other drip's, and returns once the last has
    /// gone, or as soon as a question is answered, with the exit status to report. `locked` says what happens while the screen is locked;
    /// `stack` is how the cards stack at the notch, as the resolver gave it, and nil shows them one at
    /// a time.
    /// `reportsResult` when drip prints how the card ended, as `drip --result` does: no other
    /// drip then takes the card over.
    func show(
        _ cards: [Card], locked: LockedScreen, stack: StackSettings?, reportsResult: Bool, console: Console
    ) -> Int32

    /// Hands the cards to a background drip and returns at once, or shows them here when it cannot.
    func showInBackground(_ request: BackgroundRequest, console: Console) -> Int32

    /// The button pressed on a question `show` showed, if any.
    var pressed: CardAnswer? { get }

    /// How the card `show` showed ended, once it has gone; nil when it never showed.
    var result: CardResult? { get }

    /// Checks the cards' sounds and icons, warning about and replacing any that cannot load.
    func prepare(_ cards: [Card], console: Console) -> [Card]

    /// Whether an app with the bundle identifier is installed.
    func isInstalled(_ bundleIdentifier: String) -> Bool

    /// Whether there is a GUI session to show cards in: not over ssh, for example.
    var hasGUISession: Bool { get }

    /// Where the terminal a click on `card` brings forward is: whether it is the frontmost app, and
    /// how long since you last used the keyboard or mouse.
    func front(of card: Card) -> WhenFocused.Front

    /// Whether the card's pane is the one its terminal shows; nil when drip cannot tell.
    func paneShowing(_ card: Card) -> Bool?

    /// Draws the card offscreen into a PNG file; `at` seconds into its entrance, or its exit when
    /// `leaving`.
    func render(
        _ card: Card, appearance: RenderCommand.Appearance, at time: Double?, leaving: Bool, to path: String,
        console: Console
    ) -> Int32
}

extension CardDisplay {
    /// Shows the cards, as `show(_:locked:stack:reportsResult:console:)` does, for a drip that
    /// prints nothing of how they ended.
    func show(_ cards: [Card], locked: LockedScreen, stack: StackSettings?, console: Console) -> Int32 {
        show(cards, locked: locked, stack: stack, reportsResult: false, console: console)
    }
}

/// The settings the resolver of one command gave, noted where the card is made and read where it
/// is delivered, so the settings that deliver the card come from the one config read that made it;
/// nil until a resolver has run.
final class ResolvedSettings {
    var settings: BackgroundSettings?
}

extension BackgroundRequest {
    /// The settings that show the cards: as the request says, or, for one without them, as
    /// `DRIP_*` and the config say now, read leniently and silently, as a drip that predates them
    /// read them. This is the only config read left where a card is shown.
    var settingsToShow: BackgroundSettings {
        settings(orRead: { BackgroundSettings(CardResolver.leniently(environment: ProcessInfo.processInfo.environment).resolver) })
    }
}

/// Writes messages to stderr.
struct Console {
    var quiet = false
    /// Set in the background drip that answers clicks, whose standard error is a log, if any.
    var background = false

    /// Prints a warning unless --quiet was given.
    func warn(_ message: String) {
        if !quiet { error("warning: \(message)") }
    }

    /// Warns about card options that were given but say nothing, or are on their way out.
    func warnAbout(_ options: CardOptions) {
        options.warnings.forEach(warn)
    }

    /// Says how a click on a card went: in the background drip, always; elsewhere only when it
    /// went wrong, as a warning.
    func click(_ message: String, failed: Bool = true) {
        if background {
            error(message)
        } else if failed {
            warn(message)
        }
    }

    func error(_ message: String) {
        FileHandle.standardError.write(Data("drip: \(CardText.printable(message))\n".utf8))
    }
}

/// The command-line entry point, independent of how cards are drawn.
struct DripCLI {
    var display: CardDisplay

    func run(_ arguments: [String]) -> Int32 {
        switch CommandLineParser.parse(arguments) {
        case let .exit(status, message):
            if status == 0 {
                print(message)
            } else {
                FileHandle.standardError.write(Data((CardText.printable(message) + "\n").utf8))
            }
            return status
        case let .invocation(.show(command)):
            return show(command)
        case let .invocation(.run(command)):
            return run(command)
        case let .invocation(.hook(command)):
            DebugLog.process = .hook
            return hook(command)
        case let .invocation(.watching(command)):
            return watching(command)
        case let .invocation(.finished(command)):
            return finished(command)
        case let .invocation(.follow(command)):
            DebugLog.process = .follow
            return follow(command)
        case let .invocation(.history(command)):
            return history(command)
        case let .invocation(.debug(command)):
            return debug(command)
        case let .invocation(.dismiss(command)):
            return dismiss(command)
        case let .invocation(.pause(command)):
            return pause(command.seconds)
        case .invocation(.resume):
            return resume()
        case let .invocation(.doctor(command)):
            return doctor(command)
        case let .invocation(.render(command)):
            return render(command)
        case .invocation(.background):
            return background()
        }
    }

    private func show(_ command: ShowCommand) -> Int32 {
        let flags = command.flags
        let console = Console(quiet: flags.quiet)
        console.warnAbout(command.options)
        do {
            let resolver = try makeResolver(console)
            let card = try resolver.resolve(
                kind: command.kind, title: command.title, rest: command.rest, flags: flags,
                standardInput: StandardInput.read)
            let status = deliver(
                [card], wait: flags.wait, record: true, settings: BackgroundSettings(resolver),
                reportsResult: command.result, console: console)
            // Only a card that showed has an end to print; errors went to stderr.
            if command.result, status == ExitStatus.shown, let result = display.result {
                FileHandle.standardOutput.write(Data(result.line.utf8))
            }
            return status
        } catch {
            return report(error, console)
        }
    }

    /// The card for an agent's hook, or the waiting card it takes away. Any failure exits 1: an
    /// agent reads 2, and Gemini CLI any other code, as "block". Without a GUI session there is
    /// nothing to show, which is no failure: drip exits 0 and prints nothing, so an agent used over
    /// ssh shows no hook error after every turn.
    private func hook(_ command: HookCommand) -> Int32 {
        let flags = command.flags
        let console = Console(quiet: flags.quiet)
        let status: Int32
        let resolved = ResolvedSettings()
        do {
            // One byte past the limit tells a payload that was cut from one that fits.
            guard let payload = command.payload ?? StandardInput.read(limit: AgentHook.payloadLimit + 1) else {
                throw UsageError("no hook payload: pass it as an argument or on stdin")
            }
            guard let card = try AgentHook.card(
                agent: command.agent, payload: payload, flags: flags, policy: command.policy,
                in: surroundings(console, resurfacing: command.agent, resolved: resolved))
            else {
                return ExitStatus.shown
            }
            // An agent's hook keeps its output clean, terminal or not.
            status = card.asksQuestion
                ? ask(card, agent: command.agent, settings: resolved.settings, console: console)
                : deliver(
                    [card], wait: flags.wait, record: true, settings: resolved.settings, remind: false, console: console)
        } catch {
            status = report(error, console, subcommand: HookCommand.configuration.commandName)
        }
        return status == ExitStatus.shown || status == ExitStatus.noGUISession ? ExitStatus.shown : ExitStatus.hookFailed
    }

    /// Shows a permission card with Allow and Deny and waits for it, printing the agent's answer on a
    /// click. A card that goes unclicked prints nothing, which leaves the answer to the terminal.
    private func ask(_ card: Card, agent: AgentHook.Agent, settings: BackgroundSettings?, console: Console) -> Int32 {
        #if canImport(AppKit)
        let watch = ApprovalWatch(card: card, agent: agent, display: display)
        watch.start()
        defer { withExtendedLifetime(watch) {} }
        #endif
        let status = deliver([card], wait: true, record: true, settings: settings, remind: false, console: console)
        guard let approval = AgentHook.Approval(pressed: display.pressed, status: status) else {
            return status == ExitStatus.notClicked ? ExitStatus.shown : status
        }
        FileHandle.standardOutput.write(Data(approval.output.utf8))
        return ExitStatus.shown
    }

    /// The card for a slow shell command that ended, if you are not watching its terminal. Exits 0 when
    /// there is none, and without a GUI session, since the shell hook runs it unseen.
    private func finished(_ command: FinishedCommand) -> Int32 {
        let console = Console(quiet: command.quiet)
        let resolved = ResolvedSettings()
        do {
            guard let card = try ShellHook.card(
                command: command.command, status: command.status, seconds: command.seconds,
                in: surroundings(console, resolved: resolved))
            else { return ExitStatus.shown }
            let status = deliver(
                [card], wait: false, record: true, settings: resolved.settings, remind: false, console: console)
            return status == ExitStatus.noGUISession ? ExitStatus.shown : status
        } catch {
            return report(error, console, subcommand: FinishedCommand.configuration.commandName)
        }
    }

    /// Shows the cards of agents on another machine until stopped, or prints the launchd agent that
    /// runs it, or the hook script for the other machine.
    private func follow(_ command: FollowCommand) -> Int32 {
        if command.hookScript {
            print(RemoteHook.script, terminator: "")
            return ExitStatus.shown
        }
        let console = Console()
        let environment = ProcessInfo.processInfo.environment
        let target = command.target ?? ""
        let activate = CardActivation.target(flag: command.activate, sender: CardActivation.sender(in: environment))
        if activate == nil, command.activate == nil {
            console.warn("drip cannot tell which terminal you use: a click on a card brings nothing forward until you pass --activate")
        }
        if command.launchd {
            print(FollowAgent.plist(
                command: [Self.executable(environment: environment)] + Array(CommandLine.arguments.dropFirst())
                    .filter { $0 != "--launchd" } + (command.activate == nil ? activate.map { ["--activate", $0] } ?? [] : []),
                target: target, environment: environment), terminator: "")
            return ExitStatus.shown
        }
        let settings = RemoteFollower.Settings(
            target: target, queue: command.queue, maxAge: command.maxAge,
            ssh: [environment["DRIP_SSH"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/bin/ssh"],
            positionPath: FollowPosition.path(target: target, environment: environment))
        // The config is read with each event, but its warnings are said once.
        let config = ConfigWarnedOnce(read: { ConfigLoader.loadLeniently(environment: $0) }, warn: console.warn)
        var local = surroundings(console)
        local.loadConfig = { config.load(environment: $0) }
        local.resolver = { try self.makeResolver(console, file: $0, environment: $1, warn: false) }
        let follower = RemoteFollower(settings: settings, handle: { event, stale in
            var surroundings = event.surroundings(
                local, activate: activate, onClick: command.onClick, stale: stale)
            // Each event notes its own resolver.
            let resolved = ResolvedSettings()
            let resolve = surroundings.resolver
            surroundings.resolver = { file, environment in
                let resolver = try resolve(file, environment)
                resolved.settings = BackgroundSettings(resolver)
                return resolver
            }
            let looked = surroundings
            // This drip stays up, so it looks again itself.
            surroundings.resurface = { card, noted in
                DispatchQueue.global().asyncAfter(deadline: .now() + WhenFocused.resurfaceDelay) {
                    do {
                        guard let shown = try AgentHook.resurfaced(card, agent: event.agent, noted: noted, in: looked)
                        else { return }
                        _ = self.deliver(
                            [shown], wait: false, record: true, settings: resolved.settings, remind: false,
                            console: console)
                    } catch {
                        console.error("\(target): a \(event.agent.rawValue) event from \(event.machine): \(error)")
                    }
                }
            }
            do {
                guard let card = try AgentHook.card(
                    agent: event.agent, payload: event.payload, policy: event.policy, in: surroundings)
                else {
                    return
                }
                _ = self.deliver(
                    [card], wait: false, record: true, settings: resolved.settings, remind: false, console: console)
            } catch {
                console.error("\(target): a \(event.agent.rawValue) event from \(event.machine): \(error)")
            }
        }, log: { console.error($0) })
        // A plain card from a tool on the machine shows as `drip` would show it, by the same config
        // and `drip pause`. Its click runs no --on-click command, which is about an agent's session.
        follower.handleCard = { remote, stale in
            var surroundings = local
            let resolved = ResolvedSettings()
            surroundings.resolver = { file, environment in
                let resolver = try local.resolver(file, environment)
                resolved.settings = BackgroundSettings(resolver)
                return resolver
            }
            do {
                guard let card = try remote.card(stale: stale, activate: activate, in: surroundings) else { return }
                // The tool there cannot see this Mac's presets, so the log here says when one is missing.
                if let kind = remote.kind, card.kind != kind {
                    console.error("\(target): a card from \(remote.machine): no preset '\(kind)' here, shown as \(card.kind)")
                }
                _ = self.deliver(
                    [card], wait: false, record: true, settings: resolved.settings, remind: false, console: console)
            } catch {
                console.error("\(target): a card from \(remote.machine): \(error)")
            }
        }
        console.error("following \(target)")
        do {
            try follower.run()
        } catch {
            console.error("\(error)")
            return ExitStatus.failed
        }
        return ExitStatus.shown
    }

    /// The drip a launchd agent runs: this one, by the name `PATH` finds it under when it does, as
    /// Homebrew's link, which stays put when Homebrew upgrades drip.
    private static func executable(environment: [String: String]) -> String {
        let this = (Bundle.main.executablePath ?? CommandLine.arguments[0]) as NSString
        let resolved = this.resolvingSymlinksInPath
        let directories = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return directories.map { ($0 as NSString).appendingPathComponent("drip") }
            .first { $0.hasPrefix("/") && ($0 as NSString).resolvingSymlinksInPath == resolved } ?? resolved
    }

    /// Prints the debug log, or empties it.
    private func debug(_ command: DebugCommand) -> Int32 {
        let environment = ProcessInfo.processInfo.environment
        if command.clear {
            do {
                try DebugLog.clear(environment: environment)
                return ExitStatus.shown
            } catch {
                Console().error("cannot empty the debug log: \(error)")
                return ExitStatus.failed
            }
        }
        let text = DebugLog.contents(environment: environment)
        if text.isEmpty {
            let on = DebugLog.isEnabled(environment: environment)
            Console().error(on ? "the debug log is empty so far" : "the debug log is off: set debug = true in the config or DRIP_DEBUG=1")
        } else {
            print(text, terminator: "")
        }
        return ExitStatus.shown
    }

    /// Asks every drip showing cards to take them away, those with `--id` only when it is given.
    private func dismiss(_ command: DismissCommand) -> Int32 {
        do {
            try DismissRequests(environment: ProcessInfo.processInfo.environment).request(id: command.id)
            return ExitStatus.shown
        } catch {
            Console().error("cannot dismiss: \(error)")
            return ExitStatus.failed
        }
    }

    /// Whether you are watching a terminal, by exit status: 0 yes, 1 no or cannot tell, saying why it
    /// cannot on stderr. Only a usage error, in its arguments or a `DRIP_*` variable, exits 2.
    private func watching(_ command: WatchingCommand) -> Int32 {
        let console = Console()
        let environment = ProcessInfo.processInfo.environment
        // The settings first, so that a bad DRIP_* variable is a usage error on every host.
        let resolver: CardResolver
        do {
            resolver = try makeResolver(console)
        } catch {
            let status = report(error, console, subcommand: WatchingCommand.configuration.commandName)
            return status == ExitStatus.usage ? status : Watching.Answer.unknown.status
        }
        guard display.hasGUISession else {
            console.error("cannot tell whether you are watching: there is no GUI session")
            return Watching.Answer.unknown.status
        }
        var pane = TerminalPane(environment: environment)
        if let id = command.pane {
            guard let socket = pane?.tmuxSocket else {
                console.error("cannot tell which tmux pane --pane means: drip is not run inside tmux")
                return Watching.Answer.unknown.status
            }
            pane = TerminalPane(tmuxSocket: socket, tmuxPane: id)
        } else if environment["TMUX_PANE"] == nil {
            pane = nil
        }
        var card = Card(preset: .info, title: "watching")
        card.pane = pane
        card.activate = command.app ?? CardActivation.sender(in: environment)
        // The terminal that shows the pane now is the app to look at, not the one tmux started in.
        card = display.prepare([card], console: Console(quiet: true)).first ?? card
        let answer = Watching.answer(
            for: card, awayAfter: resolver.awayAfter, front: display.front(of:), paneShowing: display.paneShowing)
        if answer == .unknown {
            console.error("cannot tell which terminal to look at: give --app, or run drip in a terminal")
        }
        return answer.status
    }

    /// Everything that can fail is checked here, before the cards are handed off. `settings` are
    /// what the caller's resolver gave: how many cards the history keeps and how the cards stack, so
    /// the drip that shows them never reads the config again. `record` is false for cards shown
    /// again from the history, which keeps them already. `remind` says whether to print that drip is
    /// paused: a drip that waits for its card says so as it starts to wait instead. `reportsResult`
    /// when drip prints how the card ended, which needs `wait`.
    private func deliver(
        _ cards: [Card], wait: Bool, record: Bool, settings: BackgroundSettings?, remind: Bool = true,
        reportsResult: Bool = false, console: Console
    ) -> Int32 {
        let request = BackgroundRequest(cards: display.prepare(cards, console: console), record: record, settings: settings)
        switch Delivery.choose(for: request.cards, wait: wait) {
        case .background:
            if remind { remindIfPaused(console) }
            return display.showInBackground(request, console: console)
        case .wait:
            let settings = request.settingsToShow
            return display.show(
                request.cards, locked: .wait(record: request.record, history: settings.history), stack: settings.stack,
                reportsResult: reportsResult, console: console)
        }
    }

    /// The background drip a foreground one started: shows the cards from standard input, saying how
    /// each click went only on a standard error that is a log, as `drip follow`'s.
    private func background() -> Int32 {
        #if canImport(AppKit)
        // A permission card's drip starts this one to hand its stack on to. An agent that takes its
        // answer from the terminal sends SIGTERM to every process under the hook, this one too, and
        // what the hook hands on then must still show: until the request comes, only the pipe
        // closing ends it.
        signal(SIGTERM, SIG_IGN)
        let request = BackgroundDrip.readRequest()
        signal(SIGTERM, SIG_DFL)
        let console = Console(quiet: true, background: true)
        // Only another drip runs this one, so a request it cannot read is drip's own failure, not a
        // usage error.
        guard let request else {
            console.error("__background: no request it can read on stdin")
            return ExitStatus.failed
        }
        if let resurface = request.resurface {
            return resurfaceSkipped(request, resurface, console: console)
        }
        if let handOff = request.handOff { return HUDDisplay().resume(handOff, console: console) }
        let settings = request.settingsToShow
        return display.show(
            request.cards, locked: .pool(record: request.record, history: settings.history), stack: settings.stack,
            console: console)
        #else
        return ExitStatus.noGUISession
        #endif
    }

    #if canImport(AppKit)
    /// Waits, then shows the waiting card a hook skipped because you were watching, if its agent still
    /// waits and you are no longer watching.
    private func resurfaceSkipped(
        _ request: BackgroundRequest, _ resurface: BackgroundRequest.Resurface, console: Console
    ) -> Int32 {
        guard let card = request.cards.first, let agent = AgentHook.Agent(rawValue: resurface.agent) else {
            console.error("__background: the request to show a card again has no card, or no agent drip knows")
            return ExitStatus.failed
        }
        Thread.sleep(forTimeInterval: resurface.delay)
        // The second look reads the settings the hook's drip resolved, not the config file.
        let settings = request.settingsToShow
        do {
            guard let shown = try AgentHook.resurfaced(
                card, agent: agent, noted: resurface.noted, in: surroundings(console).reading(settings))
            else { return ExitStatus.shown }
            let locked = LockedScreen.wait(record: true, history: settings.history)
            return display.show(
                display.prepare([shown], console: console), locked: locked, stack: settings.stack, console: console)
        } catch {
            return report(error, console)
        }
    }
    #endif

    /// Runs the command first, whatever happens to the card after, and exits with its code. A bad
    /// `DRIP_*` variable still gets reported, and the card goes on without it.
    private func run(_ command: RunCommand) -> Int32 {
        let flags = command.flags
        let console = Console(quiet: flags.quiet)
        console.warnAbout(command.options)
        let resolver = lenientResolver(console)

        let clock = ContinuousClock()
        let start = clock.now
        let outcome = CommandRunner.run(command.command)
        let elapsed = (clock.now - start).components
        if let error = outcome.error {
            console.error(error)
        }
        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        do {
            let card = try resolver.resolveRun(
                command: command.command, status: outcome.status, seconds: seconds, flags: flags)
            _ = deliver([card], wait: flags.wait, record: true, settings: BackgroundSettings(resolver), console: console)
        } catch {
            _ = report(error, console)
        }
        // The card is on its way; Ctrl-C now stops the script that ran drip, as it would the command.
        CommandRunner.endLikeTheCommand(outcome)
        return outcome.status
    }

    /// Lists the cards in the history, newest first, or prints them as JSON or shows them again,
    /// oldest first.
    private func history(_ command: HistoryCommand) -> Int32 {
        let console = Console()
        let environment = ProcessInfo.processInfo.environment
        if command.clear {
            do {
                try CardHistory(environment: environment).clear()
                return ExitStatus.shown
            } catch {
                console.error("cannot clear the history: \(error)")
                return ExitStatus.failed
            }
        }
        // The last cards, however they are printed or shown, unless -n or --all says how many.
        let count = command.all ? nil : command.number ?? HistoryListing.defaultCount
        let entries = HistoryListing.newest(
            HistoryListing.select(CardHistory(environment: environment).entries(), missed: command.missed), count: count)
        if command.replay {
            guard !entries.isEmpty else { return ExitStatus.shown }
            // The cards stack again as the config says now. The history keeps them already, and a
            // config or variable drip cannot read is said where a card is made, not here.
            let settings = BackgroundSettings(CardResolver.leniently(environment: environment).resolver)
            return deliver(
                entries.map(HistoryListing.replay), wait: false, record: false, settings: settings, console: console)
        }
        do {
            if command.json {
                for entry in entries { print(try HistoryListing.publicJSON(entry)) }
            } else if !entries.isEmpty {
                let color = isatty(STDOUT_FILENO) != 0 && (environment["NO_COLOR"] ?? "").isEmpty
                print(HistoryListing.render(entries, color: color))
            }
        } catch {
            return report(error, console)
        }
        remindIfPaused(console)
        return ExitStatus.shown
    }

    /// Pauses drip for `seconds` from now, in place of any pause that is running.
    private func pause(_ seconds: Double) -> Int32 {
        let pause = DripPause(environment: ProcessInfo.processInfo.environment)
        let now = Date()
        do {
            let end = now.addingTimeInterval(seconds)
            try pause.pause(until: end)
            print(DripPause.status(end: end, now: now) + ". drip resume ends it now.")
            return ExitStatus.shown
        } catch {
            Console().error("\(error)")
            return ExitStatus.failed
        }
    }

    /// Ends the pause now; the cards it held show once the holder notices, within a second.
    private func resume() -> Int32 {
        do {
            let paused = try DripPause(environment: ProcessInfo.processInfo.environment).resume()
            print(paused ? "drip is no longer paused." : "drip is not paused.")
            return ExitStatus.shown
        } catch {
            Console().error("\(error)")
            return ExitStatus.failed
        }
    }

    /// Says what stops cards now, and checks the config file, changing nothing. The GUI session and
    /// the screen lock are read as the cards read them. Without AppKit drip shows no cards at all, so
    /// none of the three stops them.
    private func doctor(_ command: DoctorCommand) -> Int32 {
        #if canImport(AppKit)
        let screenLocked = ScreenLock.isLocked
        let showsCards = true
        let increaseContrast = CardPresenters.increaseContrast
        #else
        let screenLocked = false
        let showsCards = false
        let increaseContrast = false
        #endif
        let report = DoctorReport(
            environment: ProcessInfo.processInfo.environment, hasGUISession: display.hasGUISession,
            screenLocked: screenLocked, showsCards: showsCards, increaseContrast: increaseContrast)
        print(command.json ? report.json : report.text())
        if let reasons = report.standardError {
            FileHandle.standardError.write(Data((reasons + "\n").utf8))
        }
        return report.status
    }

    /// While drip is paused, says so on stderr with the time left, so a pause is never forgotten.
    /// Only in a terminal: a pipe, a script's log and an agent's hook stay clean.
    private func remindIfPaused(_ console: Console) {
        guard !console.quiet, isatty(STDERR_FILENO) != 0,
              let end = DripPause(environment: ProcessInfo.processInfo.environment).end()
        else { return }
        FileHandle.standardError.write(Data((DripPause.reminder(end: end) + "\n").utf8))
    }

    private func render(_ command: RenderCommand) -> Int32 {
        let flags = command.flags
        let console = Console(quiet: flags.quiet)
        console.warnAbout(command.options)
        do {
            let card = try makeResolver(console).resolve(kind: command.kind, title: command.title, flags: flags)
            return display.render(card, appearance: command.appearance, at: command.at, leaving: command.leaving, to: command.out, console: console)
        } catch {
            return report(error, console)
        }
    }

    /// What an agent's hook reads around its event on this Mac.
    private func surroundings(
        _ console: Console, resurfacing agent: AgentHook.Agent? = nil, resolved: ResolvedSettings = ResolvedSettings()
    ) -> AgentHook.Surroundings {
        var surroundings = AgentHook.Surroundings(
            environment: ProcessInfo.processInfo.environment, hasGUISession: display.hasGUISession,
            isInstalled: display.isInstalled, front: display.front(of:), paneShowing: display.paneShowing,
            resurface: { card, noted in
                #if canImport(AppKit)
                guard let agent else { return }
                // A background drip waits for the card; this hook returns at once.
                _ = BackgroundDrip.start(BackgroundRequest(
                    cards: [card], record: true, settings: resolved.settings,
                    resurface: .init(agent: agent.rawValue, noted: noted)))
                #endif
            },
            away: {
                #if canImport(AppKit)
                return Away.isAway
                #else
                return false
                #endif
            },
            resolver: {
                let resolver = try makeResolver(console, file: $0, environment: $1)
                resolved.settings = BackgroundSettings(resolver)
                return resolver
            })
        #if canImport(AppKit)
        // Whether a permission card shows its whole command goes by the lines the island draws.
        surroundings.shownText = IslandLayers.shownText(for:)
        #endif
        return surroundings
    }

    /// Reads the config file and environment, printing the config file's warnings.
    private func makeResolver(
        _ console: Console, environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> CardResolver {
        try makeResolver(console, file: ConfigLoader.loadLeniently(environment: environment), environment: environment)
    }

    /// The settings from a config file already read and the environment, printing the file's warnings
    /// unless `warn` is false, for a caller that printed them when it read the file.
    private func makeResolver(
        _ console: Console, file: ConfigFile, environment: [String: String], warn: Bool = true
    ) throws -> CardResolver {
        if warn { file.warnings.forEach(console.warn) }
        let settings = try EnvironmentSettings(environment: environment)
        return CardResolver(config: file.config, environment: settings)
    }

    /// The settings for a command that shows its card whatever the environment says. It prints
    /// what `makeResolver` prints: the config file's warnings, then the usage error of a bad
    /// `DRIP_*` variable. The card still goes on with the variables drip can read.
    private func lenientResolver(_ console: Console) -> CardResolver {
        let (resolver, warnings, error) = CardResolver.leniently(environment: ProcessInfo.processInfo.environment)
        warnings.forEach(console.warn)
        if let error { _ = report(error, console) }
        return resolver
    }

    /// Prints an error and returns its exit status: 2 for a usage mistake, which also says where the
    /// help is, and 1 for anything else. A bad config is only a warning, said where it is read.
    private func report(_ error: Error, _ console: Console, subcommand: String? = nil) -> Int32 {
        if let error = error as? UsageError {
            FileHandle.standardError.write(Data((CardText.printable(
                CommandLineParser.usageMessage(error.message, subcommand: subcommand)) + "\n").utf8))
            return ExitStatus.usage
        }
        console.error("\(error)")
        return ExitStatus.failed
    }
}

#if !canImport(AppKit)
/// Used where AppKit is missing: every card fails as if there were no GUI session.
struct UnavailableDisplay: CardDisplay {
    func show(
        _ cards: [Card], locked: LockedScreen, stack: StackSettings?, reportsResult: Bool, console: Console
    ) -> Int32 {
        console.error("no GUI session: drip shows cards only on macOS")
        return ExitStatus.noGUISession
    }

    func showInBackground(_ request: BackgroundRequest, console: Console) -> Int32 {
        let settings = request.settingsToShow
        return show(
            request.cards, locked: .wait(record: request.record, history: settings.history), stack: settings.stack,
            console: console)
    }

    func prepare(_ cards: [Card], console: Console) -> [Card] {
        cards
    }

    func isInstalled(_ bundleIdentifier: String) -> Bool {
        false
    }

    var hasGUISession: Bool { false }

    var pressed: CardAnswer? { nil }

    var result: CardResult? { nil }

    func front(of card: Card) -> WhenFocused.Front {
        WhenFocused.Front(app: false)
    }

    func paneShowing(_ card: Card) -> Bool? {
        nil
    }

    func render(
        _ card: Card, appearance: RenderCommand.Appearance, at time: Double?, leaving: Bool, to path: String,
        console: Console
    ) -> Int32 {
        console.error("no GUI session: drip renders cards only on macOS")
        return ExitStatus.noGUISession
    }
}
#endif
