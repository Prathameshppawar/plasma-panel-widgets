#!/usr/bin/env python3
"""Print Claude plan usage as one line of JSON for the panel widget.

Two sources; the newest wins:
1. Claude Code's own saved copy: `cachedUsageUtilization` in ~/.claude.json. Fresh while it runs.
2. A live check of Anthropic's usage endpoint, the one Claude Code's /usage calls. It runs only when
   source 1 is more than 5 minutes old, and at most once every 5 minutes. It reads Claude Code's
   login token from ~/.claude/.credentials.json and sends it only to api.anthropic.com. It never
   renews the login (that could sign Claude Code out) and never writes the token anywhere.

The last live answer (numbers only) is kept in ~/.cache/claude-usage-widget/state.json.
Everything read here is internal to Claude Code, so every field is treated as optional.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime

USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
MIN_AGE_MS = 5 * 60 * 1000  # don't ask Anthropic when the newest numbers are younger than this
RETRY_MS = 5 * 60 * 1000  # wait between live checks, whatever their outcome
SLOW_DOWN_MS = 15 * 60 * 1000  # minimum wait after Anthropic answers 429
MAX_WAIT_MS = 60 * 60 * 1000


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
            "User-Agent": "claude-usage-plasma-widget/1.1",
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


def main(check_now=False):
    now = now_ms()
    state = read_json(state_path()) or {}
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
    live_error = state.get("liveError") if now - fetched_at > MIN_AGE_MS else None
    if live_error == "login-expired" and login_expires_at is None:
        login_expires_at = login()[1]
    return {
        "ok": True,
        "fetchedAtMs": fetched_at,
        "session": window(usage.get("five_hour")),
        "weekly": window(usage.get("seven_day")),
        "scoped": scoped_limits(usage.get("limits")),
        "liveError": live_error,  # why the numbers are old, when they are
        "loginExpiresAtMs": login_expires_at if live_error == "login-expired" else None,
    }


if __name__ == "__main__":
    # --check-now asks Anthropic straight away (for testing); the widget never passes it.
    print(json.dumps(main(check_now="--check-now" in sys.argv), separators=(",", ":")))
