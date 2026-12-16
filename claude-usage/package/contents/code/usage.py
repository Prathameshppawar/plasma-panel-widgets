#!/usr/bin/env python3
"""Print Claude plan usage as one line of JSON for the panel widget.

Two sources; the newest wins:
1. Claude Code's own saved copy: `cachedUsageUtilization` in ~/.claude.json. Fresh while it runs.
2. A live check of Anthropic's usage endpoint, the one Claude Code's /usage calls. It runs only when
   source 1 is more than 5 minutes old, and at most once every 5 minutes. It reads Claude Code's
   login token from ~/.claude/.credentials.json and sends it only to api.anthropic.com. It never
   renews the login (that could sign Claude Code out) and never writes the token anywhere.

The last live answer (numbers only) is kept in ~/.cache/claude-usage-widget/state.json, together with
a small record of how much of the weekly figure was used on weekends (see track_weekend).
Everything read here is internal to Claude Code, so every field is treated as optional.

All pace arithmetic lives here, not in the QML: the weekly pace counts only weekday time (Mon to Fri,
local time zone), the 5-hour session counts plain clock time.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import date, datetime, timedelta

USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
MIN_AGE_MS = 5 * 60 * 1000  # don't ask Anthropic when the newest numbers are younger than this
RETRY_MS = 5 * 60 * 1000  # wait between live checks, whatever their outcome
SLOW_DOWN_MS = 15 * 60 * 1000  # minimum wait after Anthropic answers 429
MAX_WAIT_MS = 60 * 60 * 1000
SESSION_MS = 5 * 3600 * 1000
WEEK_MS = 7 * 86400 * 1000
SAME_RESET_MS = 10 * 60 * 1000  # reset times this close are the same window (the API's are slightly off)
MIN_ELAPSED = 0.1  # no forecast in the first tenth of the window, where it is noise


def now_ms():
    return int(time.time() * 1000)


def claude_dir():
    return os.path.expanduser(os.environ.get("CLAUDE_CONFIG_DIR") or "~/.claude")


def config_path():
    if os.environ.get("CLAUDE_CONFIG_DIR"):
        return os.path.join(claude_dir(), ".claude.json")
    return os.path.expanduser("~/.claude.json")


def state_path():
    cache = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    return os.path.join(cache, "claude-usage-widget", "state.json")


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def write_state(state):
    path = state_path()
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(state, f)
    os.replace(tmp, path)


def claude_code_copy():
    """(fetchedAtMs, usage) from Claude Code's saved copy, or None."""
    cached = (read_json(config_path()) or {}).get("cachedUsageUtilization")
    if isinstance(cached, dict) and isinstance(cached.get("utilization"), dict):
        return cached.get("fetchedAtMs") or 0, cached["utilization"]
    return None


def login():
    """(accessToken, expiresAtMs) from Claude Code's credentials, or (None, None)."""
    oauth = (read_json(os.path.join(claude_dir(), ".credentials.json")) or {}).get("claudeAiOauth") or {}
    return oauth.get("accessToken"), oauth.get("expiresAt")


def check_live(state, now):
    """Ask Anthropic once and record the outcome in state. Returns the login expiry for the tooltip."""
    token, expires_at = login()
    if not token:
        state["liveError"] = "no-login"
        return expires_at
    if expires_at and expires_at <= now + 60_000:
        # Claude Code renews this the next time it runs; until then there is nothing to ask with.
        state["liveError"] = "login-expired"
        return expires_at

    state["nextAttemptMs"] = now + RETRY_MS
    request = urllib.request.Request(
        USAGE_URL,
        headers={
            "Authorization": "Bearer " + token,
            "anthropic-beta": "oauth-2025-04-20",
            "Accept": "application/json",
            "User-Agent": "claude-usage-plasma-widget/1.2",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            body = json.load(response)
    except urllib.error.HTTPError as e:
        if e.code == 429:
            try:
                retry_ms = int(e.headers.get("Retry-After", "0")) * 1000
            except ValueError:
                retry_ms = 0
            state["nextAttemptMs"] = now + min(MAX_WAIT_MS, max(SLOW_DOWN_MS, retry_ms))
            state["liveError"] = "slow-down"
        elif e.code in (401, 403):
            state["nextAttemptMs"] = now + SLOW_DOWN_MS
            state["liveError"] = "login-expired"
        else:
            state["liveError"] = "failed"
        return expires_at
    except (OSError, ValueError):
        state["liveError"] = "offline"
        return expires_at

    if not isinstance(body, dict) or not ("five_hour" in body or "seven_day" in body):
        state["liveError"] = "unexpected"
        return expires_at
    state.update({"fetchedAtMs": now, "usage": body, "liveError": None})
    return expires_at


def epoch_ms(iso):
    if not iso:
        return None
    try:
        return int(datetime.fromisoformat(iso).timestamp() * 1000)
    except (TypeError, ValueError):
        return None


def window(raw):
    if not isinstance(raw, dict) or raw.get("utilization") is None:
        return None
    return {"used": float(raw["utilization"]), "resetsAtMs": epoch_ms(raw.get("resets_at"))}


def scoped_limits(limits):
    """Extra weekly limits for one model or surface, e.g. 'Fable'."""
    result = []
    for limit in limits or []:
        if not isinstance(limit, dict) or limit.get("kind") != "weekly_scoped":
            continue
        scope = limit.get("scope") or {}
        name = (scope.get("model") or {}).get("display_name") or (scope.get("surface") or {}).get("display_name")
        if name and limit.get("percent") is not None:
            result.append({"name": name, "used": float(limit["percent"]), "resetsAtMs": epoch_ms(limit.get("resets_at"))})
    return result


# --- Time that counts -------------------------------------------------------------------------------
# The weekly window's pace counts weekday time only: an idle weekend is not "elapsed". Days are walked
# as local calendar days, so a 23 or 25 hour day (daylight saving) is counted as it really was.


def local_date(ms):
    return datetime.fromtimestamp(ms / 1000).date()


def midnight_ms(day):
    return round(datetime(day.year, day.month, day.day).timestamp() * 1000)


def is_weekday(day):
    return day.weekday() < 5


def active_ms(a, b, weekdays):
    """Milliseconds between a and b that count: weekday time, or all of it when weekdays is false."""
    if b <= a:
        return 0
    if not weekdays:
        return b - a
    total = 0
    day = local_date(a)
    while midnight_ms(day) < b:
        if is_weekday(day):
            total += max(0, min(b, midnight_ms(day + timedelta(days=1))) - max(a, midnight_ms(day)))
        day += timedelta(days=1)
    return total


def add_active_ms(t, ms, weekdays):
    """The moment when ms more counting time has passed after t, skipping weekends."""
    if not weekdays:
        return t + ms
    day = local_date(t)
    while True:
        if is_weekday(day):
            begin = max(t, midnight_ms(day))
            room = midnight_ms(day + timedelta(days=1)) - begin
            if ms <= room:
                return begin + ms
            ms -= max(0, room)
        day += timedelta(days=1)


def ends_at_ms(reset, weekdays):
    """The last moment of counting time before the reset (a Saturday reset: Saturday 00:00)."""
    if not weekdays:
        return reset
    t = reset
    while True:
        day = local_date(t - 1)
        if is_weekday(day):
            return t
        t = midnight_ms(day)


def pace(used, resets_at, length_ms, weekdays, weekend_used, now):
    """(evenUsed, forecast) for one window, or (None, None) once it has reset or when unknown.

    evenUsed: percent used if usage were spread evenly over the counting time, starting from what was
    already used at weekends (weekend_used). forecast: where the average weekday pace leads.
    """
    if used is None or resets_at is None or resets_at <= now:
        return None, None
    start = resets_at - length_ms
    total = active_ms(start, resets_at, weekdays)
    if total <= 0:
        return None, None
    w = min(max(weekend_used, 0), 100) if weekdays else 0
    elapsed = active_ms(start, min(now, resets_at), weekdays)
    even = w + (100 - w) * elapsed / total
    if elapsed / total < MIN_ELAPSED:
        return even, None
    rate = max(0, used - w) / elapsed  # percent per counting millisecond
    projected = used + rate * (total - elapsed)
    runs_out = None
    if used >= 100:
        runs_out = now
    elif projected > 100:
        runs_out = add_active_ms(now, (100 - used) / rate, weekdays)
    return even, {
        "projected": projected,
        "runsOutAtMs": runs_out,
        "earlyMs": 0 if runs_out is None else active_ms(runs_out, resets_at, weekdays),
        "activeMs": total,
        "endsAtMs": ends_at_ms(resets_at, weekdays),
    }


def number(value):
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) else None


def track_weekend(state, weekly, fetched_at):
    """Percent of the weekly figure that was used on weekends; keeps its record in state["weekly"].

    The reading alone can't say when the use happened, so each new reading's increase is split by how
    much of the time since the previous reading was weekend. With no record at all (first run, mid
    window) the past is unknown: start at 0 and don't split. Returns (weekend_used, changed).
    """
    used, reset, fetched_at = number(weekly.get("used")), number(weekly.get("resetsAtMs")), number(fetched_at)
    if used is None or reset is None or fetched_at is None:
        return 0, False
    old = state.get("weekly") if isinstance(state.get("weekly"), dict) else {}
    old_reset, at, before, weekend = (number(old.get(k)) for k in ("resetsAtMs", "atMs", "used", "weekendUsed"))
    if old_reset is None or at is None or before is None:
        record = {"resetsAtMs": reset, "atMs": fetched_at, "used": used, "weekendUsed": 0}
    else:
        new_window = abs(reset - old_reset) > SAME_RESET_MS
        if new_window:  # everything since it began counts, split the same way
            at, before, weekend = reset - WEEK_MS, 0, 0
        weekend = min(max(weekend or 0, 0), before)
        if fetched_at <= at:
            return (0 if new_window else weekend), False  # nothing newer than the record
        if used >= before:
            weekend_share = 1 - active_ms(at, fetched_at, True) / (fetched_at - at)
            weekend += (used - before) * weekend_share
        # A figure that went down: take it as it is and keep the weekend part within it.
        weekend = min(weekend, used)
        record = {"resetsAtMs": reset, "atMs": fetched_at, "used": used, "weekendUsed": weekend}
    changed = state.get("weekly") != record
    state["weekly"] = record
    return record["weekendUsed"], changed


def main(check_now=False):
    now = now_ms()
    state = read_json(state_path())
    state = state if isinstance(state, dict) else {}
    sources = [s for s in (claude_code_copy(), (state.get("fetchedAtMs"), state.get("usage"))) if s and s[0] and isinstance(s[1], dict)]
    newest = max(sources, key=lambda s: s[0], default=None)

    login_expires_at = None
    due = (newest is None or now - newest[0] > MIN_AGE_MS) and now >= state.get("nextAttemptMs", 0)
    if due or check_now:
        login_expires_at = check_live(state, now)
        write_state(state)
        if state.get("fetchedAtMs") == now:
            newest = (now, state["usage"])

    if newest is None:
        return {"ok": False, "error": "No usage yet: open Claude Code once", "liveError": state.get("liveError")}

    fetched_at, usage = newest
    session, weekly = window(usage.get("five_hour")), window(usage.get("seven_day"))
    weekend_used = 0
    if weekly:
        weekend_used, changed = track_weekend(state, weekly, fetched_at)
        if changed:
            write_state(state)
    for win, length, weekdays in ((session, SESSION_MS, False), (weekly, WEEK_MS, True)):
        if win:
            win["evenUsed"], win["forecast"] = pace(win["used"], win["resetsAtMs"], length, weekdays, weekend_used if weekdays else 0, now)
    live_error = state.get("liveError") if now - fetched_at > MIN_AGE_MS else None
    if live_error == "login-expired" and login_expires_at is None:
        login_expires_at = login()[1]
    return {
        "ok": True,
        "fetchedAtMs": fetched_at,
        "session": session,
        "weekly": weekly,
        "scoped": scoped_limits(usage.get("limits")),
        "liveError": live_error,  # why the numbers are old, when they are
        "loginExpiresAtMs": login_expires_at if live_error == "login-expired" else None,
    }


if __name__ == "__main__":
    # --check-now asks Anthropic straight away (for testing); the widget never passes it.
    print(json.dumps(main(check_now="--check-now" in sys.argv), separators=(",", ":")))
