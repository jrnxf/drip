# Click: tmux

A click on an agent's card focuses the terminal and selects the tmux window and pane that sent it.

For: tmux users. Needs [jq](https://jqlang.org).

Tested: not yet on a Mac. Whoever tries it first: write the tmux version (`tmux -V`) here.

## How it works

`--on-click` runs a command on a click and gives it the card's JSON on stdin
([the payload](../../docs/contract.md)). `DRIP_FORWARD_ENV` names the variables in `env`. The command
reads `TMUX_PANE` (such as `%3`, the id of the pane the agent runs in), checks that it is `%` and a
number, and tells tmux to switch to that pane's session, window and pane. The click itself brings the
terminal forward: drip activates the app it was run from.

## Install

1. In the shell the agent starts from: `export DRIP_FORWARD_ENV=TMUX_PANE`
2. Add this to each `drip hook` command in the agent's settings. Pick a [recipe](../README.md) first.

```sh
drip hook claude --on-click 'p=$(jq -r ".env.TMUX_PANE // empty"); case $p in %?*) ;; *) exit 0 ;; esac; case ${p#%} in *[!0-9]*) exit 0 ;; esac; tmux switch-client -t "$p"; tmux select-window -t "$p"; tmux select-pane -t "$p"'
```

## Change it

- The command talks to tmux's default socket. For another one, add `-L name` or `-S path` after each
  `tmux`.
- `switch-client` fails when no client is attached, and the next two commands still run.
- Replace the command to do something else. It must read the card's JSON on stdin and treat every
  `env` value as data.
