"""Tests for the pace arithmetic and the weekend tracking in usage.py. No network, no real files.

Run: python3 -m unittest discover -s claude-usage/tests
"""

import json
import os
import sys
import tempfile
import time
import unittest
from datetime import datetime
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "package" / "contents" / "code"))
import usage  # noqa: E402

H = 3600 * 1000
DAY = 24 * H


def at(y, m, d, hour=0, minute=0):
    """Local time (the zone the test set) as epoch milliseconds."""
    return round(datetime(y, m, d, hour, minute).timestamp() * 1000)


class InZone(unittest.TestCase):
    zone = "Asia/Kolkata"

    def setUp(self):
        old = os.environ.get("TZ")
        os.environ["TZ"] = self.zone
        time.tzset()

        def restore():
            if old is None:
                os.environ.pop("TZ", None)
            else:
                os.environ["TZ"] = old
            time.tzset()

        self.addCleanup(restore)


class PaceTest(InZone):
    def weekly(self, used, reset, now, w=0):
        return usage.pace(used, reset, usage.WEEK_MS, True, w, now)

    def test_owners_case(self):
        # Reset Sat 19 Dec 2026 16:30; the weekend before the window (Sat 12 16:30 to Mon) does not count.
        reset, now = at(2026, 12, 19, 16, 30), at(2026, 12, 16, 15, 14)
        even, f = self.weekly(37, reset, now)
        self.assertEqual(f["activeMs"], 120 * H)
        self.assertAlmostEqual(usage.active_ms(reset - usage.WEEK_MS, now, True) / H, 63.233, places=2)
        self.assertAlmostEqual(f["projected"], 70.2, places=1)
        self.assertAlmostEqual(even, 52.69, places=1)
        self.assertIsNone(f["runsOutAtMs"])
        self.assertEqual(f["earlyMs"], 0)
        self.assertEqual(f["endsAtMs"], at(2026, 12, 19))  # the end of Friday

    def test_wednesday_window_with_weekend_use(self):
        # Wed 16 Dec 12:00 to Wed 23 Dec 12:00: 120 h of weekdays. Now Tue 12:00, 96 h in; 10% was used at the weekend.
        reset, now = at(2026, 12, 23, 12), at(2026, 12, 22, 12)
        even, f = self.weekly(50, reset, now, w=10)
        self.assertEqual(f["activeMs"], 120 * H)
        self.assertAlmostEqual(even, 10 + 90 * 0.8)
        self.assertAlmostEqual(f["projected"], 50 + 40 / 96 * 24)  # only the 40 used on weekdays sets the pace
        self.assertEqual(f["endsAtMs"], reset)  # a weekday reset ends the window itself

    def test_weekend_use_does_not_raise_the_pace(self):
        reset, now = at(2026, 12, 23, 12), at(2026, 12, 22, 12)
        _, with_weekend = self.weekly(50, reset, now, w=10)
        _, without = self.weekly(50, reset, now, w=0)
        self.assertLess(with_weekend["projected"], without["projected"])

    def test_now_on_weekend_before_reset(self):
        reset, now = at(2026, 12, 19, 16, 30), at(2026, 12, 19, 12)
        even, f = self.weekly(80, reset, now)
        self.assertAlmostEqual(even, 100)
        self.assertAlmostEqual(f["projected"], 80)  # no weekday time is left
        self.assertIsNone(f["runsOutAtMs"])
        self.assertEqual(f["earlyMs"], 0)

    def test_weekend_in_the_middle_freezes_the_clock(self):
        reset = at(2026, 12, 23, 12)
        a = self.weekly(40, reset, at(2026, 12, 19, 0, 1))[0]
        b = self.weekly(40, reset, at(2026, 12, 20, 12))[0]
        self.assertAlmostEqual(a, b, places=3)

    def test_after_reset_there_is_nothing(self):
        reset = at(2026, 12, 19, 16, 30)
        self.assertEqual(self.weekly(90, reset, at(2026, 12, 20, 10)), (None, None))
        self.assertEqual(self.weekly(90, reset, reset), (None, None))

    def test_run_out_skips_the_weekend(self):
        # Wed 16 Dec 12:00 to Wed 23 Dec 12:00; Fri 18 Dec 18:00 is 54 h in, 60% used: 40% left at 60/54 per hour.
        reset, now = at(2026, 12, 23, 12), at(2026, 12, 18, 18)
        _, f = self.weekly(60, reset, now)
        self.assertAlmostEqual(f["projected"], 60 + 60 / 54 * 66)
        # 36 more weekday hours: 6 h left on Friday, 24 h on Monday, 6 h on Tuesday.
        self.assertAlmostEqual(f["runsOutAtMs"], at(2026, 12, 22, 6), delta=5)
        self.assertAlmostEqual(f["earlyMs"], 30 * H, delta=5)

    def test_run_out_before_a_saturday_reset(self):
        reset, now = at(2026, 12, 19, 16, 30), at(2026, 12, 17, 12)  # 84 h in
        _, f = self.weekly(90, reset, now)
        # 10% left at 90/84 per hour is 9.33 h: Thu 12:00 + 9.33 h.
        self.assertAlmostEqual(f["runsOutAtMs"], now + 9.333333 * H, delta=5000)
        self.assertAlmostEqual(f["earlyMs"], (120 - 84 - 9.333333) * H, delta=5000)

    def test_used_100(self):
        reset, now = at(2026, 12, 19, 16, 30), at(2026, 12, 17, 12)
        _, f = self.weekly(100, reset, now)
        self.assertEqual(f["runsOutAtMs"], now)
        self.assertEqual(f["earlyMs"], usage.active_ms(now, reset, True))

    def test_used_100_during_a_weekend(self):
        reset, now = at(2026, 12, 23, 12), at(2026, 12, 20, 12)
        _, f = self.weekly(100, reset, now, w=30)
        self.assertEqual(f["runsOutAtMs"], now)
        self.assertEqual(f["earlyMs"], 60 * H)  # Mon 24 + Tue 24 + Wed 12
        self.assertEqual(f["earlyMs"], usage.active_ms(now, reset, True))

    def test_no_forecast_in_the_first_tenth(self):
        reset = at(2026, 12, 23, 12)
        even, f = self.weekly(5, reset, at(2026, 12, 17, 0))  # 12 h of 120 is exactly a tenth
        self.assertIsNotNone(f)
        even, f = self.weekly(5, reset, at(2026, 12, 16, 23))
        self.assertIsNone(f)
        self.assertAlmostEqual(even, 11 / 120 * 100)

    def test_unknown_inputs(self):
        self.assertEqual(usage.pace(None, 1, 1, True, 0, 0), (None, None))
        self.assertEqual(usage.pace(10, None, 1, True, 0, 0), (None, None))

    def test_session_uses_plain_clock_time(self):
        reset = at(2026, 12, 19, 16, 30)  # a Saturday: weekends do not matter for the session
        now = reset - 2 * H  # 3 h of 5 in
        even, f = usage.pace(80, reset, usage.SESSION_MS, False, 99, now)
        self.assertAlmostEqual(even, 60)
        self.assertAlmostEqual(f["projected"], 80 + 80 / 3 * 2)
        self.assertEqual(f["activeMs"], usage.SESSION_MS)
        self.assertEqual(f["endsAtMs"], reset)
        self.assertAlmostEqual(f["runsOutAtMs"], now + 0.75 * H, delta=5)  # 20% more at 80% per 3 h
        self.assertAlmostEqual(f["earlyMs"], 1.25 * H, delta=5)

    def test_ends_at(self):
        self.assertEqual(usage.ends_at_ms(at(2026, 12, 19, 16, 30), True), at(2026, 12, 19))  # Saturday
        self.assertEqual(usage.ends_at_ms(at(2026, 12, 20, 9), True), at(2026, 12, 19))  # Sunday
        self.assertEqual(usage.ends_at_ms(at(2026, 12, 21), True), at(2026, 12, 19))  # Monday 00:00
        self.assertEqual(usage.ends_at_ms(at(2026, 12, 21, 8), True), at(2026, 12, 21, 8))
        self.assertEqual(usage.ends_at_ms(at(2026, 12, 19, 16, 30), False), at(2026, 12, 19, 16, 30))


class DaylightSavingTest(InZone):
    zone = "Africa/Cairo"  # Friday 24 Apr 2026 has only 23 hours here

    def test_short_weekday(self):
        self.assertEqual(usage.active_ms(at(2026, 4, 23), at(2026, 4, 25), True), 47 * H)
        self.assertEqual(usage.add_active_ms(at(2026, 4, 23), 47 * H, True), at(2026, 4, 25))
        self.assertEqual(usage.active_ms(at(2026, 4, 25), at(2026, 4, 27), True), 0)

    def test_window_across_the_change(self):
        reset, now = at(2026, 4, 29, 12), at(2026, 4, 27, 12)  # a Wednesday; the window starts 168 real hours earlier
        start = reset - usage.WEEK_MS  # Wed 22 Apr 11:00 local: the short Friday moved it an hour
        self.assertEqual(start, at(2026, 4, 22, 11))
        even, f = usage.pace(30, reset, usage.WEEK_MS, True, 0, now)
        self.assertEqual(f["activeMs"], 120 * H)  # 13 + 24 + 23 hours before the weekend, 24 + 24 + 12 after
        self.assertEqual(usage.active_ms(start, now, True), 72 * H)  # 60 before the weekend + Monday morning
        self.assertAlmostEqual(even, 60)


class TrackWeekendTest(InZone):
    reset = at(2026, 12, 23, 12)  # a Wednesday, so the window is Wed 16 Dec 12:00 to Wed 23 Dec 12:00

    def track(self, state, used, fetched_at, reset=None):
        return usage.track_weekend(state, {"used": used, "resetsAtMs": reset or self.reset}, fetched_at)

    def record(self, used, weekend, when, reset=None):
        return {"weekly": {"resetsAtMs": reset or self.reset, "atMs": when, "used": used, "weekendUsed": weekend}}

    def test_no_record_starts_at_zero_without_splitting(self):
        state = {}
        now = at(2026, 12, 21, 12)  # a Sunday: the past is unknown, so none of the 30 is called weekend use
        self.assertEqual(self.track(state, 30, now), (0, True))
        self.assertEqual(state["weekly"], {"resetsAtMs": self.reset, "atMs": now, "used": 30, "weekendUsed": 0})

    def test_weekday_interval_adds_nothing(self):
        before = at(2026, 12, 17, 9)
        state = self.record(10, 2, before)
        self.assertEqual(self.track(state, 15, at(2026, 12, 17, 15)), (2, True))
        self.assertEqual(state["weekly"]["used"], 15)

    def test_weekend_interval_adds_all(self):
        state = self.record(10, 2, at(2026, 12, 19, 8))
        w, changed = self.track(state, 15, at(2026, 12, 20, 20))
        self.assertTrue(changed)
        self.assertAlmostEqual(w, 7)

    def test_mixed_interval_is_split(self):
        # Fri 18 Dec 12:00 to Sat 19 Dec 12:00: half of it is weekend.
        state = self.record(10, 0, at(2026, 12, 18, 12))
        w, _ = self.track(state, 20, at(2026, 12, 19, 12))
        self.assertAlmostEqual(w, 5)

    def test_interval_across_a_whole_weekend(self):
        # Fri 18:00 to Mon 06:00 is 60 h, 48 of them weekend.
        state = self.record(10, 0, at(2026, 12, 18, 18))
        w, _ = self.track(state, 20, at(2026, 12, 21, 6))
        self.assertAlmostEqual(w, 8)

    def test_no_newer_reading_changes_nothing(self):
        state = self.record(10, 2, at(2026, 12, 19, 8))
        saved = json.dumps(state)
        self.assertEqual(self.track(state, 10, at(2026, 12, 19, 8)), (2, False))
        self.assertEqual(self.track(state, 12, at(2026, 12, 19, 7)), (2, False))
        self.assertEqual(json.dumps(state), saved)

    def test_a_newer_reading_with_the_same_figure_moves_the_time_only(self):
        state = self.record(10, 2, at(2026, 12, 17, 8))
        self.assertEqual(self.track(state, 10, at(2026, 12, 17, 9)), (2, True))
        self.assertEqual(state["weekly"]["atMs"], at(2026, 12, 17, 9))

    def test_figure_goes_down(self):
        state = self.record(40, 25, at(2026, 12, 19, 8))
        w, changed = self.track(state, 20, at(2026, 12, 19, 9))
        self.assertEqual((w, changed), (20, True))
        self.assertEqual(state["weekly"]["used"], 20)
        # ...and later use is measured from the new figure.
        w, _ = self.track(state, 24, at(2026, 12, 19, 10))
        self.assertAlmostEqual(w, 24)

    def test_figure_goes_down_below_the_weekend_part_only_when_needed(self):
        state = self.record(40, 5, at(2026, 12, 19, 8))
        self.assertEqual(self.track(state, 30, at(2026, 12, 19, 9))[0], 5)

    def test_new_window_counts_from_its_start(self):
        # The old window ended Wed 16 Dec 12:00. First reading of the next one comes Fri 18 Dec 12:00 with 20 used.
        old_reset, new_reset = at(2026, 12, 16, 12), at(2026, 12, 23, 12)
        state = self.record(70, 30, at(2026, 12, 16, 11), reset=old_reset)
        w, changed = self.track(state, 20, at(2026, 12, 18, 12), reset=new_reset)
        self.assertTrue(changed)
        self.assertEqual(w, 0)  # Wed 12:00 to Fri 12:00 has no weekend
        self.assertEqual(state["weekly"]["resetsAtMs"], new_reset)

    def test_new_window_split_starts_at_its_start(self):
        # A window that starts on Saturday 16:30: its first 31.5 h to Mon 00:00 are weekend, then 9 h of Monday.
        old_reset, new_reset = at(2026, 12, 12, 16, 30), at(2026, 12, 19, 16, 30)
        state = self.record(60, 20, at(2026, 12, 12, 16), reset=old_reset)
        w, _ = self.track(state, 4, at(2026, 12, 14, 9), reset=new_reset)
        self.assertAlmostEqual(w, 4 * 31.5 / 40.5)

    def test_reset_time_wobble_is_the_same_window(self):
        state = self.record(10, 2, at(2026, 12, 17, 8))
        w, _ = self.track(state, 12, at(2026, 12, 17, 9), reset=self.reset - 5 * 60000)
        self.assertEqual(w, 2)
        self.assertEqual(state["weekly"]["resetsAtMs"], self.reset - 5 * 60000)

    def test_more_than_ten_minutes_is_a_new_window(self):
        state = self.record(50, 20, at(2026, 12, 17, 8))
        w, _ = self.track(state, 3, at(2026, 12, 17, 9), reset=self.reset + 11 * 60000)
        self.assertEqual(w, 0)

    def test_broken_records_count_as_none(self):
        for bad in ({"weekly": "x"}, {"weekly": {}}, {"weekly": {"resetsAtMs": None, "atMs": "1", "used": 3}}, {"weekly": []}):
            state = dict(bad)
            self.assertEqual(self.track(state, 12, at(2026, 12, 17, 9)), (0, True))
            self.assertEqual(state["weekly"]["used"], 12)

    def test_missing_weekend_figure_is_zero(self):
        state = {"weekly": {"resetsAtMs": self.reset, "atMs": at(2026, 12, 17, 8), "used": 10}}
        self.assertEqual(self.track(state, 12, at(2026, 12, 17, 9))[0], 0)

    def test_missing_reading_fields(self):
        state = {}
        self.assertEqual(usage.track_weekend(state, {"used": None, "resetsAtMs": self.reset}, 1), (0, False))
        self.assertEqual(usage.track_weekend(state, {"used": 5, "resetsAtMs": None}, 1), (0, False))
        self.assertEqual(usage.track_weekend(state, {"used": 5, "resetsAtMs": self.reset}, None), (0, False))
        self.assertEqual(state, {})


class MainTest(InZone):
    """Runs main() against a temporary home; the live check is replaced so nothing can reach the network."""

    def setUp(self):
        super().setUp()
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        home = Path(self.dir.name)
        (home / "claude").mkdir()
        env = {"CLAUDE_CONFIG_DIR": str(home / "claude"), "XDG_CACHE_HOME": str(home / "cache"), "HOME": str(home)}
        patcher = mock.patch.dict(os.environ, env)
        patcher.start()
        self.addCleanup(patcher.stop)
        live = mock.patch.object(usage, "check_live", side_effect=AssertionError("live check"))
        live.start()
        self.addCleanup(live.stop)
        self.home = home

    def saved_copy(self, fetched_at, weekly_used, weekly_reset, session_used=20, session_reset=None):
        body = {
            "five_hour": {"utilization": session_used, "resets_at": datetime.fromtimestamp((session_reset or fetched_at + 3 * H) / 1000).astimezone().isoformat()},
            "seven_day": {"utilization": weekly_used, "resets_at": datetime.fromtimestamp(weekly_reset / 1000).astimezone().isoformat()},
        }
        (self.home / "claude" / ".claude.json").write_text(json.dumps({"cachedUsageUtilization": {"fetchedAtMs": fetched_at, "utilization": body}}))

    def run_main(self, now):
        with mock.patch.object(usage, "now_ms", return_value=now):
            return usage.main()

    def state(self):
        return usage.read_json(usage.state_path())

    def test_owners_case_end_to_end_without_a_state_file(self):
        now, reset = at(2026, 12, 16, 15, 14), at(2026, 12, 19, 16, 30)
        self.saved_copy(now - 1000, 37, reset)
        self.assertIsNone(self.state())
        out = self.run_main(now)
        self.assertTrue(out["ok"])
        weekly = out["weekly"]
        self.assertAlmostEqual(weekly["evenUsed"], 52.69, places=1)
        self.assertAlmostEqual(weekly["forecast"]["projected"], 70.2, places=1)
        self.assertEqual(weekly["forecast"]["activeMs"], 120 * H)
        self.assertEqual(weekly["forecast"]["endsAtMs"], at(2026, 12, 19))
        self.assertAlmostEqual(out["session"]["evenUsed"], 40, places=1)  # 2 h of 5
        self.assertEqual(out["session"]["forecast"]["endsAtMs"], out["session"]["resetsAtMs"])
        self.assertEqual(self.state()["weekly"]["weekendUsed"], 0)
        json.dumps(out)  # the widget reads it as JSON

    def test_state_is_written_only_on_change(self):
        now, reset = at(2026, 12, 16, 15, 14), at(2026, 12, 19, 16, 30)
        self.saved_copy(now - 1000, 37, reset)
        self.run_main(now)
        path = usage.state_path()
        first = os.stat(path).st_mtime_ns
        with mock.patch.object(usage, "write_state", side_effect=AssertionError("written")):
            self.run_main(now + 30000)  # the same reading again
        self.assertEqual(os.stat(path).st_mtime_ns, first)

    def test_old_format_state_file_is_kept_and_extended(self):
        now, reset = at(2026, 12, 17, 12), at(2026, 12, 19, 16, 30)
        old = {"fetchedAtMs": now - 10 * 60000, "usage": {"five_hour": {"utilization": 1, "resets_at": None}}, "liveError": "offline", "nextAttemptMs": 5}
        Path(usage.state_path()).parent.mkdir(parents=True)
        Path(usage.state_path()).write_text(json.dumps(old))
        self.saved_copy(now - 1000, 40, reset)
        self.run_main(now)
        saved = self.state()
        for key, value in old.items():
            self.assertEqual(saved[key], value)
        self.assertEqual(saved["weekly"]["used"], 40)

    def test_garbage_state_file(self):
        now, reset = at(2026, 12, 17, 12), at(2026, 12, 19, 16, 30)
        Path(usage.state_path()).parent.mkdir(parents=True)
        for text in ("[1, 2]", "not json", '{"weekly": 5}'):
            Path(usage.state_path()).write_text(text)
            self.saved_copy(now - 1000, 40, reset)
            self.assertTrue(self.run_main(now)["ok"])

    def test_sunday_right_after_the_reset(self):
        reset = at(2026, 12, 19, 16, 30)
        now = at(2026, 12, 20, 10)
        self.saved_copy(now - 1000, 90, reset, session_reset=reset)  # Claude Code has not rolled the window over yet
        out = self.run_main(now)
        self.assertIsNone(out["weekly"]["evenUsed"])
        self.assertIsNone(out["weekly"]["forecast"])
        self.assertIsNone(out["session"]["forecast"])

    def test_weekend_use_is_remembered_between_runs(self):
        reset = at(2026, 12, 23, 12)
        self.saved_copy(at(2026, 12, 18, 12), 10, reset)
        self.run_main(at(2026, 12, 18, 12))
        self.saved_copy(at(2026, 12, 20, 12), 25, reset)
        out = self.run_main(at(2026, 12, 20, 12))
        # Fri 12:00 to Sun 12:00 is 48 h, 36 of them weekend: three quarters of the 15 points.
        self.assertAlmostEqual(self.state()["weekly"]["weekendUsed"], 15 * 0.75)
        self.assertGreater(out["weekly"]["evenUsed"], 10)

    def test_scoped_limits_have_no_forecast(self):
        now, reset = at(2026, 12, 17, 12), at(2026, 12, 19, 16, 30)
        self.saved_copy(now - 1000, 40, reset)
        data = json.loads((self.home / "claude" / ".claude.json").read_text())
        data["cachedUsageUtilization"]["utilization"]["limits"] = [
            {"kind": "weekly_scoped", "scope": {"model": {"display_name": "Fable"}}, "percent": 50, "resets_at": None}
        ]
        (self.home / "claude" / ".claude.json").write_text(json.dumps(data))
        scoped = self.run_main(now)["scoped"]
        self.assertEqual(scoped, [{"name": "Fable", "used": 50.0, "resetsAtMs": None}])


if __name__ == "__main__":
    unittest.main()
