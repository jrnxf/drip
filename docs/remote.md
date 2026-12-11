# Agents on another machine

An agent on a Linux box you reach over ssh, with no screen and no drip there, raises its cards on
your Mac by the same rules as one on the Mac: `DRIP_HOOK`, `--min-turn`, `--needs-you-only`,
`when_focused` and the rest of the [config](config.md). Its hooks run `drip-remote-hook`, a small
POSIX sh script that appends each event to a queue file there, and `drip follow` on the Mac reads
that queue over ssh and shows each event's card as `drip hook` would. The Mac connects out to the
machine; nothing connects in.

Any other tool on the machine, such as a build script, raises a card the same way: see "Cards from
any tool" below.

1. On the Mac, save the hook on the machine, here `devbox`, in a folder on its `PATH`:

   ```sh
   drip follow --hook-script | ssh devbox 'mkdir -p ~/.local/bin && cat > ~/.local/bin/drip-remote-hook && chmod +x ~/.local/bin/drip-remote-hook'
   ```

2. Add the hooks that run it to the agent's settings on the machine. Take a [recipe](../recipes/README.md)'s
   snippet, such as [permission-cards](../recipes/permission-cards/), and write `drip-remote-hook claude`
   in place of `drip hook claude` in each command; likewise `codex` and `gemini`. `--min-turn` and
   `--needs-you-only` go through the queue, and `drip follow` applies them. `--approve` does not.

3. On the Mac, follow the machine, by any name `ssh` takes, a `Host` from `~/.ssh/config` too:

   ```sh
   drip follow devbox
   ```

   It needs to log in without a prompt, with a key or an agent: it runs ssh with `BatchMode=yes`.

4. To keep it running, have launchd start it at login. `drip follow devbox --launchd` prints the
   launchd agent, with the terminal you ran it from as the app a click brings forward, and the
   `PATH`, `DRIP_*` settings (all but `DRIP_HOOK`), `XDG_CONFIG_HOME` and `XDG_STATE_HOME` set
   where you run it, so remote cards follow the same settings, config and `drip pause` as the rest:

   ```sh
   drip follow devbox --launchd > ~/Library/LaunchAgents/co.jrnxf.drip.follow.devbox.plist
   launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/co.jrnxf.drip.follow.devbox.plist
   ```

   It logs to `~/Library/Logs/co.jrnxf.drip.follow.devbox.log`. `launchctl bootout
   gui/$(id -u)/co.jrnxf.drip.follow.devbox` stops it; delete the plist to keep it stopped.

**The queue.** Each event is one line of JSON in `$XDG_STATE_HOME/drip/remote.jsonl` on the machine,
or `~/.local/state/drip/remote.jsonl`, or `$DRIP_QUEUE` when set there: the hook's payload, the
agent, the machine's name (`$DRIP_MACHINE`, or `uname -n`, in letters, digits, `.`, `_` and `-`,
starting with a letter or digit), the time, the session's `DRIP_HOOK` and Claude Code's attendance
variables, and the variables the session's `DRIP_FORWARD_ENV` names, for a click command to read.
The hook keeps only names of letters, digits and `_`, at most 16 of them, and in their values only
letters, digits and `. _ : @ / % + , = -`, cut at 256 characters. The
hook takes a lock, with `flock` when the machine has it and else with a
`remote.jsonl.lockdir` directory, so lines from sessions at once never mix, and once the queue
passes 8 MB it moves it to `remote.jsonl.1`,
replacing the one before: the two never take much more than 16 MB. The file is readable only by
you. The hook prints nothing and always exits 0, so it never fails or holds up a turn, even when
it cannot write the queue. `drip follow --queue <path>` reads another path.

`drip follow` reads the queue from a non-interactive shell on the machine, which skips most of
your shell's startup files: set `DRIP_QUEUE` or `XDG_STATE_HOME`, if you set them at all, where
such a shell sees them too (`~/.zshenv` for zsh, or `~/.bashrc` above its interactive check for
bash), or pass `--queue`. When there is no queue at the path it reads, `drip follow` says so in
its log, and again once there is. Anything that shell prints, such as a welcome line, is ignored.

**Following.** `drip follow` checks the queue every second, reconnects when the connection drops,
after 1 second and then up to a minute between tries, and takes up after the last event it
handled: it keeps its place in `$XDG_STATE_HOME/drip/follow` on the Mac, so a new connection
replays nothing it showed. The first time, it starts at the end of the queue. An event older than
5 minutes when it arrives, as one queued while the Mac slept, shows no card rather than one in a
burst of others, but still takes away the card its session waits on, as after you answered on the
machine: `--max-age 30m` sets another limit. Age is by the machine's own clock: its reader tells
`drip follow` the time there when it connects and every 15 seconds, so a clock that runs behind or
ahead of the Mac's, as in a VM or WSL2, hides no stale events and none that are new, and `drip follow`
says so in its log when it is a minute or more off. It reads the config with each event, so an edit
applies to the next, and says each of its warnings once.

One `drip follow` per machine runs at a time, counted by the name you give it: `drip follow devbox`
and `drip follow me@devbox`, or an ssh alias for the same machine, are two machines to drip, and
run together show every card twice, each with its sound. Follow a machine by one name. A second
`drip follow` of the same name waits, and says so in its log, until the first ends and then
takes over, so a launchd agent started at login while another is running does not restart in a loop.

**Its cards.** A card from the machine names it, as in `api on devbox is done`, and its id is
`<agent>:<session>@<machine>`, so it never replaces a card of a session on the Mac. drip
cannot tell which pane shows on the machine, so it takes you not to be watching: its cards show,
with their sound, whatever `when_focused` says. The `DRIP_HOOK` and attendance of the session on
the machine decide whether it raises cards, not the variables `drip follow` runs with. Its
permission cards only tell, even with `--approve` in the snippet: the answer stays in the terminal on the machine,
and its hook there returns at once.

**Clicks.** A click brings forward the terminal you ran `drip follow` from, or the app
`--activate` names. `drip follow devbox --on-click CMD` also runs `CMD` on the Mac, with the card's
JSON on stdin: its `machine` names the machine, and its `env` holds what `DRIP_FORWARD_ENV` named in
the agent's session. Only `drip follow` sets the command. Nothing in the queue can: drip reads the
payload, the agent, the machine, the time and those variables from it, or a plain card's own
fields, and nothing else. Treat the
values in `env` as data. The [click-herdr recipe](../recipes/click-herdr/) has a command that focuses the agent's tab in
herdr on the machine. `drip follow`'s log says how each click went: the app brought forward, or
macOS refusing to, and a click command that failed.

**Cards from any tool.** A tool on the machine that is no coding agent, such as a task board or a
build script, raises a plain card on the Mac with `drip-remote-hook card`. It passes one JSON object
as the argument after `card`, or writes it to the hook's stdin when it passes no argument:

```sh
drip-remote-hook card '{"title":"Task needs you","detail":"Review the plan.","open":"https://example.com/t/1","id":"task-1","stay":true}'
printf '%s' '{"title":"Tests passed","kind":"ok"}' | drip-remote-hook card
```

The fields have the names of `drip`'s own [arguments](usage.md), and drip ignores any other field:

| Field | What it does |
| --- | --- |
| `title` | The bold text, after the machine's name: from a machine named `buildhost`, `buildhost: Task needs you`. Required. Cut at 200 characters. |
| `kind` | The card's look: `ok`, `warn`, `fail`, `info`, or a preset from the config on the Mac. A kind the Mac has no preset for shows as `info`, and `drip follow` says so in its log. |
| `detail` | The gray text under the title. Cut at 1000 characters. |
| `open` | A URL for an Open button. Only an `http` or `https` URL with a host, of at most 2048 characters of printable ASCII, and never a file, which `--open` takes on the Mac. Encode any other character, for example `%C3%BC` for `ü`. |
| `id` | Names what the card is about: a card replaces the last card of its id from the same machine, so a tool can update its own card. A card with no `id` is always a new card. |
| `stay` | `true` keeps the card on screen until you click it, a newer card of its id replaces it, or 10 minutes pass, as `--stay` does: for something that waits on you. |

`kind`, `detail`, `open` and `id` are strings, and `stay` is `true` or `false`. drip skips a card
with another type there, or with a URL it does not open, and says so in its log. The same config
and `drip pause` apply as to the rest.

**From a shell script.** Build the JSON with a tool that quotes the text, such as `jq`. A title
with a `"` in it breaks JSON written by hand:

```sh
jq -n --arg title "$message" '{title: $title, kind: "fail"}' | drip-remote-hook card
```

The hook does not read the JSON. It prints nothing and exits 0, as it does for an agent, also for
JSON that drip cannot read. It drops input over 64 KB, and input that does not start with `{`, such
as plain text. It reads stdin to its end, as `jq` does: a caller that keeps stdin open, such as a
server that starts the hook, passes the JSON as the argument. Only `drip follow`'s log on the Mac says why a card did not
show. With no argument and a terminal on stdin, the hook prints its usage and
reads nothing.

**A card is for now.** The age limit applies to a plain card as to an agent's event. A card older
than 5 minutes when it reaches the Mac, as one sent while the Mac slept, shows nothing and leaves
nothing in `drip history`: `drip follow --max-age` sets another limit. It still takes away the card
of its id. A tool that must reach you after the Mac wakes sends the card again, or uses another
channel as well.

**Its id.** An id of up to 64 letters, digits and `. _ : / # -` stays as it is, unless it starts
with `h-`. drip replaces any other id with `h-` and a hash of the whole id, so two different ids
never become one. Its card id is `card:<id>@<machine>`, so it never replaces an agent's card or a
card from another machine.

A click on the card brings forward the terminal or the `--activate` app, and does not run the
`--on-click` command.

drip follow reads only the keys the hook writes on a card's line, each once. The hook puts the
tool's JSON in the line as it is, so JSON that closes the object early, as a title pasted in
without quoting can, could add keys of its own, such as `machine` or `agent`. drip refuses such a
line and says so in its log. It is a guard against a mistake, not against the tool: whatever can
write the queue file can write any line in it.
