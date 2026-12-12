# fish: a card for slow commands

A card when a command in your shell ran 10 seconds or more, only when you are not watching that terminal.

For: fish users who start long jobs and look away. No `drip run` in front of the command.

Tested with: **not yet tested on a Mac.** Written for fish 3.x (it uses `fish_postexec` and
`$CMD_DURATION`). Before you rely on it, run `fish --version` and try `sleep 11` in a terminal you
are not watching. If you do, put the fish and drip versions here.

## How it works

The block is a fish function for `~/.config/fish/conf.d/drip.fish`. fish runs it after each
command, and gives it the command line and the time it took in `$CMD_DURATION`. The function
compares that time with a threshold in the shell itself, so a fast command never starts drip. Only
a slow one does, through `drip __finished`, which shows the card unless you are watching that
terminal. The card is the one `drip run` shows: the command, its status and its time.

The block leaves out commands that take over the terminal or wait for you in it, such as editors,
pagers, `ssh`, REPLs and the coding agents. It is silent where drip is missing, and where
`DRIP_HOOK=off`.

## Install

Save this as `~/.config/fish/conf.d/drip.fish` (fish reads every file in `conf.d`), then run
`exec fish`:

```fish
# >>> drip: a card when a slow command finishes >>>
# From the drip recipe fish-slow-commands. Delete this file to remove it.
# A command that runs 10 seconds or more shows a card when it ends, unless you are
# watching this terminal. No drip runs for a faster command.
#   DRIP_SLOW_AFTER   seconds a command must run for a card; 0 turns the cards off, and
#                     anything but a number leaves them off
#   DRIP_SLOW_IGNORE  more commands to leave out, space-separated, besides the editors, pagers,
#                     ssh and REPLs named below
# Silent where drip is missing, and where DRIP_HOOK=off.
set -g __drip_ignore vim vi nvim view nano pico micro emacs hx kak less more most man info bat \
    tail watch ssh mosh telnet sftp ftp nc screen tmux zellij herdr top htop btop glances nvtop \
    python python3 node deno bun irb pry ipython lua ghci psql mysql sqlite3 redis-cli mongosh \
    gdb lldb claude codex gemini aider opencode fzf nnn lf ranger yazi mc tig lazygit k9s fg bg \
    su zsh bash fish sh drip

# Whether the command line starts a command in the ignore list, past any assignments,
# sudo and the like.
function __drip_ignored
    for word in (string split -n ' ' -- $argv[1])
        switch $word
            case '*=*' '-*' sudo command builtin exec env nohup time
                continue
        end
        set -l name (path basename -- $word)
        contains -- $name $__drip_ignore (string split -n ' ' -- $DRIP_SLOW_IGNORE)
        return
    end
    return 1
end

function __drip_postexec --on-event fish_postexec
    set -l code $status
    set -l command $argv[1]
    set -l after 10
    set -q DRIP_SLOW_AFTER; and set after $DRIP_SLOW_AFTER
    string match -qr '^[0-9]+(\.[0-9]+)?$' -- $after; or return
    set -l limit (math -- "$after * 1000")
    test $limit -gt 0; and test $CMD_DURATION -ge $limit; or return
    test "$DRIP_HOOK" != off; or return
    command -q drip; or return
    __drip_ignored $command; and return
    command drip __finished --status $code --seconds (math -- "$CMD_DURATION / 1000") -- $command >/dev/null 2>&1 &
    disown
end
# <<< drip <<<
```

## Change it

- **The threshold.** Set `DRIP_SLOW_AFTER` in your environment to the number of seconds a command
  must run for a card. `set -gx DRIP_SLOW_AFTER 30` in `~/.config/fish/config.fish` is one way.
  `0` turns the cards off, and so does a value that is not a number.
- **Commands to leave out.** Set `DRIP_SLOW_IGNORE` to more command names, separated by spaces, such
  as `set -gx DRIP_SLOW_IGNORE "make watch"`. Or edit the `__drip_ignore` list in the block.
- **No cards from one shell.** Run `DRIP_HOOK=off fish`.
- **Watching.** `when_focused` and `away_after` in the [config](../../docs/config.md) decide when
  you count as watching.
