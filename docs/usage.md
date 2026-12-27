# Usage

The full reference. `drip --help` lists the same options, and `drip help <subcommand>` one subcommand's.

```
drip [<kind>] [<title>] [options]
drip run [options] [--] <command> [<args>...]
drip hook claude|codex|gemini [options] [<payload>]
drip watching [--pane <id>] [--app <bundle-id>]
drip follow <ssh-target> [options]
drip follow --hook-script
drip history [--missed] [-n <n> | --all] [--json | --replay]
drip history --clear
drip debug [--clear]
drip dismiss [--id <id>]
drip pause [<duration>]
drip resume
drip doctor [--json]
drip --version | --help
drip help <subcommand>
```

`drip --help` lists every option and subcommand, with examples; `drip help run`, or `drip run
--help`, shows one subcommand's. `drip show` names the first form, which drip runs when the first
word names no subcommand. A mistake prints `drip: ` and what is wrong, then where the help is, and
exits 2, or 1 for `drip hook`.

| Part | Behavior | Default |
| --- | --- | --- |
| `<kind>` | A preset, which sets only the card's look, its icon, color and sound: `ok`, `warn`, `fail`, `info`, or a custom preset from the config file. When the first argument is not a preset and no title follows it, it is the title; followed by a title, it is an unknown preset and exits 2, saying how to quote a title of several words. | `info` |
| `<title>` | The bold text, up to 2 lines. Required unless stdin provides it. | none |
| `-d`, `--detail <text>` | The gray text under the title, up to 3 lines. | none |
| `-s`, `--seconds <n>` | Time fully visible, excluding fades: 0.5 to 60. A card that stays or a question given a time counts it down instead of waiting. | 4.5 |
| `--sound <name>\|none` | A sound from /System/Library/Sounds, a path to an .aiff or .wav file, or `none`. Unknown names print a warning and play nothing. | the preset's |
| `--icon <symbol>\|<path>\|app:<id>\|mark:<name>\|none` | An SF Symbol name; a path to an image, such as a `.png`, `.pdf` or `.icns` file, drawn as it is; `app:` and an app's bundle identifier, such as `app:com.openai.chat`, for that app's own icon; or `mark:claude`, `mark:codex` or `mark:gemini` for an agent's mark that drip bundles. An icon that cannot load falls back to the preset's with a warning. See [Icons](#icons). | the preset's |
| `--color <hex>\|<name>` | `#rrggbb`, or `green`, `orange`, `red`, `blue`, `purple`, `pink`, `yellow` or `gray`. | the preset's |
| `--open <url>\|<path>` | Adds a button that opens a URL or a file, a relative path from the directory drip runs in; see [Buttons](#buttons). Empty, as `--open "$CI_URL"` without a URL, it adds no button and warns. | none |
| `--button <label>` | The `--open` button's label, up to 24 characters. Without `--open` it is a usage error. | `Open` |
| `--yes <label>` | Asks a question with a yes button of this label, up to 24 characters: drip waits for the card, then exits 0 if the button was clicked and 5 if no button was. The card waits for its answer, whatever its look, unless it is given a time. Not for `drip run` or `drip hook`, which exit 2 or 1 instead, as nothing reads their answer. See [Buttons](#buttons). | none |
| `--no <label>` | With `--yes`, a no button of this label to its left: drip exits 1 if it was clicked. | none |
| `--id <id>` | Names what the card is about, up to 200 characters; see [Replacing cards](#replacing-cards). | none |
| `--activate <bundle-id>\|none` | The app a click on the card brings forward, such as `com.apple.Terminal`; see [Clicks](#clicks). | the app drip was run from |
| `--on-click <command>` | A click on the card also runs `<command>`, with `/bin/sh -c`, and the card as one line of JSON on stdin; see [Clicks](#clicks). | none |
| `--showing <command>` | `drip hook` only. Runs `<command>` before an agent's card shows, with the card on stdin as `--on-click` gives it, to learn whether the agent's terminal shows: exit 0 when it shows, 1 when not. `when_focused` then works on that answer. drip asks only while the card's app is in front, so name that app with `--activate` when the agent's environment names none. A permission card that waits looks again each second, by tmux only. See [click-herdr-app](../recipes/click-herdr-app/README.md). | none |
| `--stay` | Keeps the card on screen until it is clicked, a newer card with the same `--id` replaces it, or 10 minutes pass, without holding the script: drip still returns at once. Works with any look; see Cards that wait below. | off |
| `--wait` | Wait until the card has gone before exiting. | off |
| `--result` | Waits as `--wait` does, then prints how the card ended on stdout: `activate`, `dismiss`, `timeout` or `replaced`. Not with `--yes`, and not for `drip run` or `drip hook`. See [How a card ended](#how-a-card-ended). | off |
| `--quiet` | Never print warnings. | off |

The size and the motion are settings rather than flags: `size` (`compact`, `regular` or `large`,
scaling fonts, icon and padding by 0.85, 1.0 or 1.25) and `motion` (`full` drops the card out of
the notch on its springs and takes it back in, `subtle` only fades, `none` neither; Reduce Motion in System Settings caps it at
`subtle`) in the [config](config.md), or `DRIP_SIZE` and `DRIP_MOTION`. Increase Contrast in System
Settings > Accessibility > Display draws a thin white outline inside every card, so its edge shows on
a dark menu bar or a black wallpaper. `contrast = true` in the config, or `DRIP_CONTRAST=1`, draws it
too.

| Preset | Icon | Color | Sound |
| --- | --- | --- | --- |
| `ok` | `checkmark.circle.fill` | green | Submarine |
| `warn` | `exclamationmark.circle.fill` | orange | Bottle |
| `fail` | `xmark.circle.fill` | red | Sosumi |
| `info` | `info.circle.fill` | blue | Blow |

The kind is the look; flags are the behavior. `--stay` keeps a card on screen, `--yes` and `--no`
wait for an answer, and `--open` adds a link button. Every card keeps its icon, a question too.

**Cards that wait.** `--stay` is for something waiting on you, such as an agent asking for
permission, on any look: `drip fail "deploy failed" --stay`. The card has no countdown: a white dot
stands where the ring would be, and every 2.4 seconds a soft halo grows out of it to about twice its
size and fades (with Reduce Motion, the dot alone). The card stays until you click it or a newer
card with the same `--id` replaces it, and drip returns at once, so the script goes on. It gives way
to other cards: when another card waits for its place and every card on screen waits too, the
oldest goes back into the overflow drop, keeping what is left of its wait, and comes
back once there is room. It never stays longer than 10 minutes. A question (`--yes`), of any
look, waits too and never gives way: it stays until it is answered, replaced or its 10 minutes are
up, other cards stack around it, and a card with no room in the stack, or another question, waits
its turn. `--seconds`, `DRIP_SECONDS` or the preset's `seconds` in the config give a card that stays
or a question a countdown instead.

**stdin.** When no title is given and stdin is not a terminal, drip reads stdin to the end, keeping
the first 64 KB, so the command writing it is never cut short: the first non-empty line is the title
and the remaining lines, joined with a space, are the detail, unless `--detail` is given. A writer
that never ends, such as `tail -f`, never shows a card. With a title on the command line, stdin is
left alone.

## Icons

`--icon` takes an SF Symbol, an image file, an app's own icon or an agent's mark. A picture is drawn
as it is, never tinted, at the size of the preset's icon; an app's icon loses the margin around its
rounded square, so its mark fills the same place. When the icon is not the preset's own, the
card shows the state in its ring instead, around the state's mark: a check for `ok`, a cross for
`fail`, and so on. The icon then says who, and the ring what. A card that stays shows its waiting
dot there instead, and a card with buttons shows the buttons in place of the ring. Every card keeps
its icon, a question with `--yes` and `--no` buttons too:

```sh
drip info "my-app needs you" -d "Codex wants to run npm install" --icon app:com.openai.codex --stay
drip ok "backup done" --icon ~/Pictures/nas.png
```

A relative image path is taken from the directory drip runs in, or, in the config file, from the
config file's directory. An app's icon comes from the app installed on your Mac.

**Agent marks.** For a coding agent with no app installed, drip bundles three marks, drawn as
vectors in their own colours, so they are sharp at every size, bare on the island's black. `mark:claude`,
Claude's spark from [Anthropic's press kit](https://www.anthropic.com/press-kit); `mark:codex`,
OpenAI's Blossom from [OpenAI's brand page](https://openai.com/brand/); and `mark:gemini`, Gemini's
spark in its colours from [LobeHub's icons](https://lobehub.com/icons/gemini) (MIT, see
[THIRD_PARTY.md](../THIRD_PARTY.md)), since Google publishes no vector of it outside its partner hub.
The marks are their owners' trademarks, used unaltered to name the agent a card is about. drip is
not affiliated with Anthropic, OpenAI or Google, and none of them endorses it.

**Text that starts with a dash.** `-d`, `--button`, `--yes`, `--no` and `--id` take their next argument whatever it
starts with, so `-d "$err"` works when the error reads `--- FAIL: TestFoo`, and `--id --wait` is an
id, not a missing value. A title that starts with
a dash goes after `--`: `drip fail -- "$line"`.

**Long text.** Whitespace runs collapse to one space, line breaks included. Terminal escape
sequences, such as the colors of piped output, other control characters and the bidi controls are
dropped. The title and the detail have no length limit, and the history keeps up to 16,384
characters of each, ending in an ellipsis when cut. The card is never wider than 640 points. Text
too wide for it wraps: the title to at most two lines and the detail to at most
three, breaking between words, between Japanese or Chinese characters, or inside a word too long
for a line. When text is still left over, the last line ends in an ellipsis. The card stays up for
`--seconds` however many lines it has.

**Returning at once.** drip checks everything first (flags, config, stdin, sounds and icons), so a
mistake still prints its message and exit status. Then it hands the card to a background drip and
exits. Cards from every drip queue up and show one after another, in the order they were sent.
`--wait` keeps drip running until its card has gone, still in its turn.

## Replacing cards

`--id` names what a card is about, such as a deploy or an agent session. A newer card with the same
id replaces an older one that is still waiting its turn, so a burst of updates shows only the
latest. When the older card is already on screen, the newer one takes its place there: the card
springs to its new size, the text that changed crossfades, a new state's colour settles over the
old one as its icon pops in, its sound plays, and its time starts again. When the ring carries the
state and the icon stays, such as an agent's, the icon stays still and the state pops in the ring. With reduced motion the
size changes at once and only the crossfade remains; with motion `none` it all changes at once. A card that asks a question (`--yes`)
never changes in place; the newer card then waits its turn. A question replaced before it showed
exits 5. A `--result` card never takes the place of an older card on screen either: it waits its
turn, so that its drip can say how its own card ended. An older card that has not shown yet it
replaces as any card does.

## How a card ended

`--result` waits until the card has gone, as `--wait` does, then prints one word on stdout:

| Word | How the card ended |
| --- | --- |
| `activate` | A click on the card, away from its ×, or on its `--open` button. |
| `dismiss` | Its ×, a secondary click, VoiceOver's Dismiss or `drip dismiss` took it away, on screen or before it showed. |
| `timeout` | Its time ran out: `--seconds`, or the 10 minutes a `--stay` card waits. A `--stay` card that gives way to a newer drip's card counts down its `--seconds`, then ends this way too. |
| `replaced` | A newer card with the same `--id` took its place, on screen or before it showed. |

```sh
case $(drip info "Deploy finished" --open "$CI_URL" --button View --stay --result) in
activate) echo "seen" ;;
dismiss) echo "put off" ;;
*) echo "missed" ;;
esac
```

The word comes only with exit 0. The exit codes stay as [Exit codes](#exit-codes) gives them, and
errors and warnings stay on stderr, so a failure, such as no GUI session (3), prints nothing on
stdout. `--wait` beside `--result` changes nothing. A `--yes` question answers through drip's exit
status instead, so `--yes` with `--result` is a usage error (2). `drip run` exits 2 and `drip hook`
exits 1 for `--result`: a hook's stdout belongs to its agent, and drip never prints there. When a
newer card with the same `--id` takes the card's place on screen, drip waits until that card has
gone too, then prints `replaced`.

## Clicks

A click on a card brings forward the app drip was run from, such as your terminal, and takes the
card away. macOS names that app in the `__CFBundleIdentifier` environment variable of everything it
starts, and drip uses it; `--activate` names another app by its bundle identifier, and
`--activate none` leaves a card without a button click-through; on a card with a button, a click off
the button only takes the card away. In tmux, a click also selects the pane drip ran in, in the
terminal that shows that tmux session now, which may not be the one that started tmux. Neither needs
a permission. A card you
can click holds while the pointer is on it, like a card with a button, for up to 5 seconds after
the pointer last moved, so a pointer left resting on it never keeps it there. A card that waits for
you is always clickable: a click takes it away, even with `--activate none`. The card itself never takes focus.
Only the cards themselves take the pointer: a click beside a card, at its height, or under it
reaches the window behind, as it would with no card showing.

**Your own click.** `--on-click CMD` makes a click also run `CMD` with `/bin/sh -c`, for any
terminal, multiplexer or window manager drip does not know. `drip`, `drip run`, `drip hook` and
`drip follow` take it. The command runs in the background, while the app comes forward, for up to
10 seconds. Its output goes nowhere. When it fails, drip prints the first line of its stderr, and
`drip debug` notes how it ended, never what it printed. It reads one line of JSON on stdin, version 1:

```json
{"app":"com.mitchellh.ghostty","env":{"WEZTERM_PANE":"7"},"id":"claude:s1","kind":"info","machine":"devbox","title":"my-app needs you","v":1}
```

| Field | What it holds |
| --- | --- |
| `v` | `1`. A new version comes only with a change that breaks a reader of this one. |
| `kind`, `title` | The card's kind and title, the title cut at 500 characters. |
| `id` | The card's `--id`, when it has one. |
| `app` | The bundle identifier the click brings forward, when there is one. |
| `machine` | For a card `drip follow` showed, the machine the agent runs on. |
| `env` | The variables `DRIP_FORWARD_ENV` names, read where the card came from. |

`DRIP_FORWARD_ENV` is a space-separated list of variable names, such as
`DRIP_FORWARD_ENV="HERDR_PANE_ID WEZTERM_PANE"`. drip reads them from the shell that runs it, or, for
an agent on another machine, from the agent's session there. It passes on at most 16, each a name of
letters, digits and `_` up to 64 long, with a value of up to 256 characters and no control
characters; the rest are left out. A value from another machine is data to check, never a command
to run. History never keeps the command, and `drip history --replay` never runs it.
The [click recipes](../recipes/README.md) have commands for herdr, WezTerm and Ghostty.

**Out of the way.** While the pointer is on a card you can click, a × takes its icon's place, and a
card that brings an app forward shows an arrow where its ring was. A click on the ×, or a
right-click, Control-click or Option-click anywhere on the card, takes it away and brings nothing
forward; a question goes unanswered, as if it timed out. `drip dismiss` takes every card on
screen, and every card still waiting its turn, away the same way; `drip dismiss --id deploy` only
those with that id. Bind it to a key in Shortcuts, Raycast or skhd
to clear the notch from the keyboard. VoiceOver offers each card's Open and Dismiss as its actions.

## Missed cards and history

A card that comes up while the screen is locked would play to nobody, so drip holds it until the
screen unlocks. Then the last five held cards play back as they came, newest first. When more
than five were held, the older ones follow as one card, `12 cards while you were away`, with their
titles newest first, or as they are when only one or two are left; `drip history` has them all.
Cards held while drip is paused (see [Pausing](#pausing)) play back the same way when the pause
ends. The summary takes the look and sound of the newest `fail` card among the cards it sums up,
else the newest card that stays, else the newest `warn` card, else the newest card, so a failure
still reads as one. The summary counts down, even when it takes the look of a card that stays. Of
held cards with the same `--id`, only the newest shows. A click on the summary brings forward the
app its cards came from, or nothing when they came from different apps. A drip that waits for its card, with `--wait` or a `--yes` question, warns that the
screen is locked, keeps waiting until the unlock and then shows its card on its own.

Every card is also kept in `$XDG_STATE_HOME/drip/history.jsonl`, or
`~/.local/state/drip/history.jsonl`, one JSON object per line, readable only by you. drip keeps
the last 1000 cards. Set `history` in the config, or `DRIP_HISTORY`, to a number from 0 to 1000 to
keep fewer. With 0, drip stops recording cards, but cards kept before stay: run `drip history --clear` to
delete them. A lower number trims the file when the next card is recorded. Cards held for a locked screen or a pause still play back.

```sh
drip history                  # the last 20 cards, newest first, as they showed
drip history -n 50            # the last 50
drip history --all            # every kept card
drip history --missed         # only those that came up while the screen was locked or drip was paused
drip history --all --json     # every card, oldest first, one JSON object per line, for scripts
drip history --missed --replay   # show the last 20 missed cards again
drip history --clear          # delete every kept card
```

The listing shows each card as it showed on screen, newest first: how long ago it came up, then a
bar in the color of its kind (green `ok`, yellow `warn`, red `fail`, blue `info`) on every line, the
title in bold and the lines of detail the card had room for, with a rule between cards. A card
that came up while the screen was locked or drip was paused has `missed` after its title.

```text
2m ago    ┃ drip is done
          ┃ Split the parser out of the CLI. The flags belong in one
          ┃ place, and the tests in another. How the help text reads…
────────────────────────────────────────────────────────────────
20m ago   ┃ deploy failed  missed
          ┃ api 1.4.2
```

The lines are the ones the card wrapped to, measured as the card was recorded, so a long agent
message lists as the few lines you saw, not as all of it. Entries recorded by an earlier drip, or
whose recorded lines drip cannot read, are wrapped from their text the same way, by the width of an average character instead of measured.
Color is for a terminal and off when `NO_COLOR` is set and not empty; the layout is the same without it. `--json`
and `--replay` take the same cards in full, oldest first: the last 20, unless `-n` or `--all` says how many. A `--json` line
writes each setting the way its flag takes it, and leaves out `detail`, `button`, `open`, `id` and
`activate` when the card had none:

```json
{"card":{"button":"View run","color":"red","detail":"api 1.4.2","icon":"xmark.circle.fill","id":"deploy","kind":"fail","motion":"full","open":"https://example.com/run/1","seconds":8,"size":"regular","sound":"Sosumi","title":"deploy failed"},"missed":true,"time":"2026-10-18T13:02:41Z"}
```

`--replay` shows the cards again, in order, with any button that opens something; a question's button is
dropped, since nothing waits for its answer anymore. Replayed cards are held while the screen is
locked or drip is paused like any other, and are not added to the history again.

## Pausing

`drip pause` holds every card for an hour, from every drip, as if the screen were locked: for a
meeting, a screen share or a call. Cards already on screen go too, within a second, and are held
with the others; a question stays, as its script waits on it. When the pause ends, the held cards
play back as missed cards do: the last five newest first, the older ones as one `N cards while you
were away` card, and `drip history --missed` lists them, all but those already shown before the
pause. A drip that waits for its card, with `--wait` or a `--yes` question, waits for the end of
the pause, and says so.

```sh
drip pause            # an hour from now
drip pause 30m        # seconds, minutes or hours: 90s, 30m, 1h30m, up to 24h
drip resume           # end the pause now, and show what it held
```

A pause always runs from now. To extend or shorten a running pause, run `drip pause` again: it sets
a new end from now, sooner or later, in place of the old one. `drip doctor` says how long is left.
A pause always ends on its own; there is no pause without an end.
It is kept as its end time in `$XDG_STATE_HOME/drip/pause`, or `~/.local/state/drip/pause`, so it
holds across drips and restarts, and no drip keeps running for it but the one holding the cards.
While drip is paused, every drip run in a terminal prints a reminder to stderr, such as `drip is
paused, 23m left (drip resume to unpause)`. A drip whose stderr is not a terminal, such as one in a
script's log, and `drip hook`, print nothing about it, and `--quiet` keeps it quiet too.

## Checking drip

`drip doctor` says what stops cards now, and checks the config file. It changes nothing, so it is
safe to run at any time.

```sh
drip doctor           # the report, for you
drip doctor --json    # the same, as one JSON object, for scripts
```

It prints drip's version, whether there is a GUI session, whether drip is paused and whether the
screen is locked, the config file and every problem and warning in it, the settings a card starts
from after the `DRIP_*` variables and the config file (a top-level `sound` names the presets the
config gives a sound of their own, which keep it, and `contrast = true (Increase Contrast)` says
the outline is on only because macOS Increase Contrast is on), and the state directory and whether drip can
write it. Without it drip keeps no history, pause or debug log, but cards still show. Its last lines
say `cards show now`, or one `stops cards:` line for each thing that keeps cards off the screen: a
`DRIP_*` variable drip cannot read (every card command exits 2), no GUI session (a card exits 3), a
pause (cards are held until it ends, but a question already on screen stays) or a locked screen
(cards wait for the unlock). stderr gets one line for each of these, and one for an invalid config
file. With `--json`, stdout is the JSON alone.

It exits 2 for a `DRIP_*` variable drip cannot read, as a card command does, whatever else it
finds. Else it exits 4 when the config file is invalid: a card command still shows its card and
uses the default for each bad key, but `drip doctor` lists every one. A file that is not TOML, is
over 1 MB or is not UTF-8 is invalid as a whole, and drip ignores all of it. An unknown key is only
a warning. Else it exits 1 when something stops cards now, and 0 when all is well. `--json` has the
same keys every time, listed in [the contract](contract.md). On Linux, where drip shows no cards,
it checks the config file and the variables only: there an agent's hooks run `drip-remote-hook`
(see [remote](remote.md)).

## Buttons

`--open` adds a button that opens a URL or a file, such as a CI run, a pull request or a log.
`--button` names it. Hovering over the card holds it, for up to 5 seconds after the pointer last
moved; moving away gives it another 1.5 seconds. The
button stands where the countdown ring would be. A click on the button opens the target and takes the card
away; a click anywhere else on the card brings the sending app forward (see [Clicks](#clicks)) and
takes the card away. The button takes a click as soon as it shows. Clicking the button never takes focus from the app you are in. A link button
asks nothing: with `--wait`, drip exits 0 once the card has gone, clicked or not.

`--yes` asks a question instead: the card has a button with that label and opens nothing, and drip
waits, then exits 0 if the button was clicked. `--no` adds a quieter button to its left that
answers no: drip exits 1 when it is clicked. drip exits as soon as a button is
clicked, while the card is still on its way out, so the command after it starts at once; a
background drip plays the card's exit, and any cards stacked with it, on from where they are.
With reduced motion, the card goes at once, with no exit, and drip exits with it. With either, drip exits 5 when
no button was clicked: the card timed out, a newer card with the same `--id` replaced it, or it was
clicked away from its buttons. A question waits for its answer for up to 10 minutes, whatever its
look; `--seconds` gives it a deadline instead. 0 and 1 read as yes and no, so the script decides what
happens:

```sh
drip warn "Deploy to prod?" -d "v1.4.0" --yes Deploy --no Cancel && ./deploy.sh
drip info "Merge drip #23?" -d "checks green, 1 approval" --yes Merge --seconds 10 && gh pr merge 23
```

The buttons stand where the ring would be, the yes button in the card's colour, darkened just
enough that white text on it reaches WCAG AA contrast (4.5:1), and the no button in white at 15 %. drip never takes focus, so the
keyboard answers nothing; VoiceOver offers each button as an action of the card, and reads a
question out before what it is reading. A card holds one link button or one question, never both:
`--yes` with `--open`, or `--button` without `--open`, exits 2. `drip run` and `drip hook` take no
`--yes` or `--no`, as nothing reads their answer.

**drip run** runs the command with drip's stdin, stdout and stderr, then shows `ok` with the title
`<command> finished` on exit 0, or `fail` with `<command> failed (exit N)` otherwise. The detail is
how long it took, such as `3m 12s`. drip's options come first, as for `time` or `nice`: the command
starts at the first argument that is not one of them, so `drip run -s 8 make test` runs `make test`.
`--` before the command also works, as in `drip run -- make test`.

## Recipes

Builds and tests, with how long they took:

```sh
drip run make test
drip run npm run build
```

A deploy that links to its run, and a backup:

```sh
drip run --open "https://github.com/me/app/actions" --button "View run" ./deploy.sh
drip run restic backup ~/Documents
```

A git hook, such as `.git/hooks/post-merge`, which drip never slows down:

```sh
#!/bin/sh
drip info "pulled $(git log -1 --format='%h %s')"
```

Coding agents have [a section of their own](coding-agents.md).

## At the notch

Every card is drawn as one black shape with the notch, with a countdown ring draining over
`--seconds` (with motion `full`; buttons, or a card's waiting dot, take its place). A drop forms under the notch, stretches on a neck, breaks free
and widens into a capsule just below the menu bar. It leaves the same way, pulled back up into the
notch. A card whose text wraps grows into a taller capsule with rounded corners. On a screen without
a notch the drop forms above the screen and oozes out of the middle of its top edge instead, and
goes back into it the same way.

**Several cards at once.** Cards that come in while one is showing stack below it, up to 3 at
a time (`stack_max` in the [config](config.md), or `DRIP_STACK_MAX`, 1 to 6); the rest wait their
turn in a small drop under the last card, which counts them. Each card drops in once the stack has
settled, about a second after the one before; `stack_delay` (or `DRIP_STACK_DELAY`, 0 to 5
seconds) sets the pause after a card is fully in instead, so 0 is the fastest it goes (about 0.75 s). A card that comes later drips into the
drop and the count goes up. A card that leaves gathers back into a round drop in place first, then
rises into the notch or the card above, as in the entrance reversed. As the drop starts to rise, it
all happens in one motion: the next card grows out of the drop into its place, the other cards move
up and the count goes down. The drop need not be at rest for that, and when several cards leave
together, as many cards grow out of it at once. A card leaves the moment its time runs out, whatever
the rest of the stack is doing: other cards may still drop in, move up or leave, and each drop stays
on the card it belongs to as that card moves. Cards whose time runs out at the same moment, within
two frames, leave together in one motion when they are next to each other. A new card drops out of
whatever is last in the stack, even a card on its way out: it follows that card's drop up and opens
in its own place. Once none waits, the drop goes back into the last card. With the pointer on the
drop, it widens to list the waiting cards' titles, newest first.
A click on the drop does nothing. Whether they stack is `stack` in the config, or `DRIP_STACK`. With `chain`, the default, each new
card drops out of the bottom of the last one and the oldest goes back into the notch first, the
others moving up behind it.
`off` shows one card at a time. drip once had a second way to stack, `push`: a config that still
names it stacks its cards as `chain` does, with a warning. While the pointer is on any card in the stack you can click, nothing moves: every countdown
stops, gaps stay open and new cards wait, though they still drip into the drop so its count stays
true. Once the pointer has rested for 5 seconds, the stack lets go, and moving it holds the stack
again. A click on a card you can click dismisses it; one `--activate none` leaves without a button
neither holds the stack nor is dismissed by a click. Clicks pass to the window below only while no
card in the stack takes clicks, as for a lone card. Only the cards of drips
that returned at once stack; a card that waits (`--wait`, or a question) waits its turn. A drip
that waits takes no other drip's cards into its stack, but a newer card with the same `--id` still
takes the place of its card on screen, and its `--stay` card gives way to a drip waiting its turn:
it counts down its `--seconds`, then goes. While a
question shows, cards that count down stack around it; a card that waits, or another question,
waits for its answer. drip exits as soon as the question is answered, so the command after it
runs at once, and the cards still in the stack play out without it.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | The card was shown, or handed off to be shown. A question was answered yes. |
| 1 | A question was answered no, or drip could not do its work, such as write its state directory. |
| 2 | Usage error: a mistake in the command line or a `DRIP_*` variable. |
| 3 | No GUI session, for example over ssh. |
| 4 | `drip doctor` only: the config file is invalid. A card command warns on stderr instead, and uses the defaults for the bad keys. |
| 5 | A `--yes` question went without a click on its buttons. A card with an `--open` button asks nothing, so it exits 0 with `--wait`, clicked or not. |

- `drip run` exits with the wrapped command's exit code instead, 127 when it is not found.
- `drip hook` exits 0 without a GUI session and 1 for any failure, never 2 or more.
- `drip watching` exits 0 when you are watching, 1 when you are not or drip cannot tell (it says why on stderr), and 2 for a usage error.
- `drip doctor` exits 2 for a bad `DRIP_*` variable, else 4 for an invalid config file, else 1 when something stops cards now (it says what), else 0.

Without `--wait`, 0 means the card was handed off to be shown. `drip run` exits as soon as the
command ends, once its card has gone with `--wait`, or once a `--yes` question is answered or goes
unanswered. When Ctrl-C ends the command, drip ends with the same signal, so the script that ran it
stops too. A usage error exits 2 before the command runs.

## Alert when a command finishes

Put `drip run` in front of any command: it runs it, times it, and shows a green card on exit 0, or
a red one with the exit code otherwise. drip then exits with the command's own status, so scripts
and `&&` chains work as before.

```sh
drip run make test
drip run --open "$CI_URL" --button "View run" ./deploy.sh
```

## Without typing `drip run`

The [zsh-slow-commands recipe](../recipes/zsh-slow-commands/README.md) is a block to paste into
`~/.zshrc` (`$ZDOTDIR/.zshrc` when that is set). It gives a card to any command that ran 10 seconds
or more, with nothing in front of it. The card is the one `drip run` makes: green with
`make test finished`, or red with `make test failed (exit 2)`, and the time as its detail. It shows
only when you are not watching that terminal, by the same rules as an agent's done card: drip's
[`when_focused` and `away_after`](config.md), and your tmux pane. Paste the block, then run `exec zsh`.

The block costs a prompt nothing noticeable: zsh times the command itself and starts drip only for a
slow one, so a fast command runs no drip at all. It does nothing where drip is not installed.

| Setting | What it does | Default |
|---|---|---|
| `DRIP_SLOW_AFTER` | Seconds a command must run for a card. `0` turns the cards off. | `10` |
| `DRIP_SLOW_IGNORE` | More commands to leave out, space-separated, besides the editors (`vim`, `nvim`, `emacs`), pagers (`less`, `man`), `ssh`, `tmux`, `top` and REPLs (`python`, `node`) drip leaves out already. | none |
| `DRIP_HOOK=off` | No cards from this shell. | unset |

Set them with `export` in `~/.zshrc`, or in a shell for as long as it lives. `sudo`, `env`, `time` and
variable assignments in front of a command are looked through, so `sudo vim` is left out as `vim`
is. A `DRIP_SLOW_AFTER` that is not a number leaves the cards off. fish is not supported yet.

The card's title is the command line as you typed it, and `drip history` keeps it, so any token on the
line, such as a `curl -H "Authorization: ..."` header, is in both. `drip run` does the same, but only
when you ask. Keep secrets out of command lines, or add the command to `DRIP_SLOW_IGNORE`.

[drip run](#buttons) has the details, and the site a guide: [Get an alert on Mac when a terminal
command finishes](https://drip.jrnxf.co/notify-when-command-finishes).

