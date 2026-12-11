import DripCore
import Testing

/// `drip hook --showing`: the command that says whether the agent's terminal shows now.
struct ShowingTests {
    @Test func theHookFlagReachesTheCardWithTheForwardedVariables() throws {
        guard case let .invocation(.hook(command)) = CommandLineParser.parse(["hook", "claude", "--showing", "my-check"])
        else { Issue.record("not a hook"); return }
        let environment = try EnvironmentSettings(environment: ["DRIP_FORWARD_ENV": "HC_TERMINAL_ID", "HC_TERMINAL_ID": "t7"])
        let card = try CardResolver(environment: environment).resolve(kind: "ok", title: "done", flags: command.flags)
        #expect(card.showing == OnClick(command: "my-check", environment: ["HC_TERMINAL_ID": "t7"]))
        guard case let .exit(status, _) = CommandLineParser.parse(["hook", "claude", "--showing", " "]) else {
            Issue.record("an empty --showing parsed"); return
        }
        // A hook's mistakes exit 1: Claude Code reads 2 as "block".
        #expect(status == ExitStatus.hookFailed)
    }

    @Test func eitherAnswerSayingNoIsEnough() {
        var ran = 0
        let yes: () -> Bool? = { ran += 1; return true }
        // tmux already says no: the command never runs.
        #expect(ShowingCommand.combine(tmux: false, command: yes) == false)
        #expect(ran == 0)
        #expect(ShowingCommand.combine(tmux: nil, command: yes) == true)
        #expect(ShowingCommand.combine(tmux: true, command: { false }) == false)
        // The command cannot tell: tmux's answer stands.
        #expect(ShowingCommand.combine(tmux: true, command: { nil }) == true)
        #expect(ShowingCommand.combine(tmux: nil, command: { nil }) == nil)
        #expect(ShowingCommand.combine(tmux: nil, command: nil) == nil)
    }

    #if !os(WASI) // Spawns processes, which WebAssembly cannot.
    func ask(_ command: String, card: Card = Card(preset: .ok, title: "done")) -> Bool? {
        let showing = OnClick(command: command, environment: ["HC_TERMINAL_ID": "t7"])
        return ShowingCommand.answer(TimedCommand.run(
            ["/bin/sh", "-c", showing.command], input: showing.payload(for: card), timeout: ShowingCommand.timeout))
    }

    @Test func exitZeroShowsExitOneDoesNotAndAnythingElseCannotTell() {
        #expect(ask("exit 0") == true)
        #expect(ask("exit 1") == false)
        #expect(ask("exit 2") == nil)
        #expect(ask("kill -9 $$") == nil)
        #expect(ask("no-such-command-for-drip") == nil)
        // Slower than the timeout: no answer, and the card is not held up for long.
        #expect(ask("sleep 5") == nil)
    }

    @Test func theCommandReadsTheForwardedTerminalOnStdin() {
        #expect(ask(#"grep -q '"HC_TERMINAL_ID":"t7"'"#) == true)
        #expect(ask(#"grep -q '"HC_TERMINAL_ID":"t8"'"#) == false)
    }
    #endif
}
