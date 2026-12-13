# Claude Usage panel widget (KDE Plasma 6)

Shows how much of your Claude plan is left in the panel: **S** = 5-hour session, **W** = weekly.

- **Bar mark**: where you'd be if you used it evenly until the reset. Bar short of the mark = using it
  faster than the clock.
- **Colour** is the forecast, not the raw number: orange = on course to (nearly) hit the limit, or 15% or
  less left; red = 25% or less left and running out well before the reset, or 5% or less left.
- **Dimmed** numbers are more than 15 minutes old; the tooltip says why.
- **Hover** for reset times, the forecast ("runs out Sat 2 PM, 3 h before the reset") and the data's age.
- **Click** to switch between % left and % used.

## Where the numbers come from

`package/contents/code/usage.py` uses the newest of:

1. Claude Code's own saved copy (`cachedUsageUtilization` in `~/.claude.json`), fresh while it runs.
2. A live check of Anthropic's usage endpoint (the one `/usage` calls), only when (1) is more than
   5 minutes old and at most every 5 minutes. It reads Claude Code's login token from
   `~/.claude/.credentials.json` and sends it only to `api.anthropic.com`. It backs off when Anthropic
   says to slow down, never renews the login (that could sign Claude Code out) and never stores the token.
   The last answer (numbers only) is kept in `~/.cache/claude-usage-widget/state.json`.

Limits: Claude Code's login lasts about 8 hours after it last ran; after that live checks pause until you
open Claude Code once. Both sources are internal to Claude Code and could change in an update.

Test a live check now: `python3 claude-usage/package/contents/code/usage.py --check-now`

## Install, update, remove

Install and update with `./install.sh claude-usage` (see the top-level README). After an update, restart the
shell, because Plasma keeps the old QML until it restarts:

```sh
systemctl --user restart plasma-plasmashell
kpackagetool6 -t Plasma/Applet -r local.claude.usage   # remove
```

Add it to a panel: right-click the panel, Add or Manage Widgets, search "Claude Usage".

Plasma 6.6 only builds a widget's panel view when the widget also has a popup view (`fullRepresentation`),
which is why `main.qml` has one even though clicking toggles left/used.
