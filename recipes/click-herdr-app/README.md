# Click: Herdr app

No card while you look at the agent's tab in the [Herdr app](https://herdr.dev), and a click on a
card shows the agent's terminal.

For: Herdr app users, with agents on this Mac. Needs [jq](https://jqlang.org).

## How it works

The Herdr app shows many terminals in spaces and tabs, so the app in front does not say which one
you look at. `drip hook --showing` runs a command before a card shows, with the card's JSON on
stdin ([the payload](../../docs/contract.md)). The command exits 0 when the agent's terminal shows,
1 when not, and anything else when it cannot tell. `when_focused` then works on that answer.

herdr-core sets `HC_TERMINAL_ID` in each terminal it runs. `DRIP_FORWARD_ENV` puts it in `env`.
`drip-herdr-app-showing` looks for that terminal in `herdr-app ls`. It shows when it is in the
active tab of the active space. `drip-herdr-app-focus` runs `herdr-app do agent.focus` on a click.
Both scripts drop a value that is not a terminal id.

## Install

1. Save this as `drip-herdr-app-showing` in a folder on your `PATH`, and make it executable
   (`chmod +x`):

```sh
#!/bin/sh
# Exits 0 when the Herdr app shows the agent's terminal, 1 when not, and 2 when it cannot tell.
t=$(jq -r '.env.HC_TERMINAL_ID // empty')
case $t in t*) ;; *) exit 2 ;; esac
case $t in *[!a-z0-9]*) exit 2 ;; esac
herdr-app ls 2>/dev/null | jq -e --arg t "$t" '
  [.spaces[] | .active as $space | .tabs[]
    | select(any(.terminals[]; .terminal == $t)) | ($space and .active)]
  | if length == 0 then error("not in the window") else any end' >/dev/null 2>&1
case $? in 0) exit 0 ;; 1) exit 1 ;; *) exit 2 ;; esac
```

2. Save this as `drip-herdr-app-focus` in the same folder, and make it executable:

```sh
#!/bin/sh
# Shows the agent's terminal in the Herdr app: its space, its tab and its pane.
t=$(jq -r '.env.HC_TERMINAL_ID // empty')
case $t in t*) ;; *) exit 0 ;; esac
case $t in *[!a-z0-9]*) exit 0 ;; esac
herdr-app do agent.focus "{\"terminal\":\"$t\"}" >/dev/null
```

3. In the shell the agent starts from: `export DRIP_FORWARD_ENV=HC_TERMINAL_ID`
4. Add these options to each `drip hook` command in the agent's settings. Pick a
   [notify recipe](../README.md) first.

```sh
drip hook claude --activate dev.herdr.app --showing drip-herdr-app-showing --on-click drip-herdr-app-focus
```

5. For no card at all while you watch, set `when_focused = "skip"` in the [config](../../docs/config.md).
   The default, `quiet`, still shows a short card with no sound.

`--activate dev.herdr.app` tells drip that the Herdr app is the terminal to look at. A session in
herdr-core has no app of its own in its environment.

## Change it

Edit the scripts. The showing script must answer within 1 second, or drip takes it that it cannot
tell, and the card shows. Check each `env` value before you use it, and quote it.

An agent on another machine is not covered: drip asks no `--showing` command for a card that
`drip follow` shows.
