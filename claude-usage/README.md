# Claude Usage panel widget (KDE Plasma 6)

Shows how much of your Claude plan is left in the panel: **S** = 5-hour session, **W** = weekly.

- **Bar mark**: where you'd be if you used it evenly until the reset. Bar short of the mark = using it
  faster than the clock.
- **Weekends are left out of the weekly pace.** Only weekday time (Mon 00:00 to Fri 24:00, your time zone)
  counts as elapsed, so an idle weekend doesn't make the pace look slower, and a reset on Saturday evening
  ends the pace at the end of Friday. Whatever was used during weekend time is the starting point of the
  mark, not part of the pace. The 5-hour session uses plain clock time.
- **Colour** is the forecast, not the raw number: orange = on course to (nearly) hit the limit, or 15% or
  less left; red = 25% or less left and running out well before the reset, or 5% or less left.
- **Dimmed** numbers are more than 15 minutes old; the tooltip says why.
- **Hover** for reset times, the forecast ("At this pace: about 70% used by the end of Friday", or "it runs
  out Thu 17 Dec, 6:00 PM, 1 d 6 h before the end of Friday") and the data's age.
- **Click** to switch between % left and % used.

## Where the numbers come from

`package/contents/code/usage.py` uses the newest of:

1. Claude Code's own saved copy (`cachedUsageUtilization` in `~/.claude.json`), fresh while it runs.
2. A live check of Anthropic's usage endpoint (the one `/usage` calls), only when (1) is more than
   5 minutes old and at most every 5 minutes. It reads Claude Code's login token from
   `~/.claude/.credentials.json` and sends it only to `api.anthropic.com`. It backs off when Anthropic
   says to slow down, never renews the login (that could sign Claude Code out) and never stores the token.
   The last answer (numbers only) is kept in `~/.cache/claude-usage-widget/state.json`.

All the pace arithmetic (even-pace mark, forecast, run-out time) is done in `usage.py`; the QML only shows it.
Plasma caches the QML but not the script, and the script can be tested. The state file also keeps a small
record of the weekly figure (when it was last read and how much of it was used at weekends). Each new
reading's increase is split by how much of the time since the last reading was weekend. Right after
installing, in the middle of a window, the past is unknown, so that starts at 0 and builds up from there.

Run the tests: `python3 -m unittest discover -s claude-usage/tests` (no network, fixed time zones).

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
