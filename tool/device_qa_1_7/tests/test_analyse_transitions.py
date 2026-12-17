"""Offline tests for analyse_transitions.py (synthetic logs and extracts)."""

import copy
import datetime as dt
import json
import pathlib
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import analyse_transitions as at  # noqa: E402

LOG = HERE / "fixtures" / "fusion_balanced_logcat.txt"
SINCE = dt.datetime(2026, 12, 20, 9, 59, tzinfo=dt.timezone.utc)
UNTIL = dt.datetime(2026, 12, 20, 10, 15, tzinfo=dt.timezone.utc)


def session(sid, song, start, end, listened, duration, reason="completed", title=None):
    return {
        "id": sid,
        "song_id": song,
        "song_title": title or f"Song {song}",
        "started_at": start,
        "ended_at": end,
        "listened_duration_ms": listened,
        "track_duration_ms": duration,
        "final_position_ms": listened,
        "end_reason": reason,
    }


def ending(sid, kind, transition=None, crossover=None, credited=0, dropped=0, trail=0, lead=0):
    return {
        "playback_session_id": sid,
        "ending_kind": kind,
        "transition_kind": transition,
        "crossover_at": crossover,
        "credited_ms": credited,
        "audible_ms": credited,
        "dropped_content_ms": dropped,
        "trimmed_trailing_ms": trail,
        "trimmed_leading_ms": lead,
    }


def play(pid, sid, song, listened, duration, at="2026-12-20T10:00:30.000000Z"):
    return {
        "id": pid,
        "playback_session_id": sid,
        "song_id": song,
        "qualified_at": at,
        "listened_duration_ms": listened,
        "track_duration_ms": duration,
    }


def good_extract():
    return {
        "sessions": [
            session("S1", "A", "2026-12-20T10:00:00.000000Z", "2026-12-20T10:03:16.030000Z", 196000, 200000),
            session("S2", "B", "2026-12-20T10:03:16.030000Z", "2026-12-20T10:06:33.015000Z", 196000, 200000),
            session("S3", "C", "2026-12-20T10:06:33.015000Z", "2026-12-20T10:10:00.000000Z", 140000, 150000),
        ],
        "endings": [
            ending("S1", "fusionHandoff", "blend", "2026-12-20T10:03:16.030000Z", 196000, dropped=3000),
            ending("S2", "fusionHandoff", "fade", "2026-12-20T10:06:33.015000Z", 196000, dropped=4500),
            ending("S3", "naturalCompletion", None, None, 140000),
        ],
        "qualified_plays": [
            play("Q1", "S1", "A", 30000, 200000),
            play("Q2", "S2", "B", 30000, 200000),
            play("Q3", "S3", "C", 30000, 150000),
        ],
        "audio_analysis": [],
    }


def run(extract=None, personality="balanced", settings="fusion", logs=None, **kw):
    return at.analyse(
        [LOG] if logs is None else logs,
        extract,
        origin="fusion" if settings == "fusion" else settings if settings == "crossfade" else None,
        personality=personality,
        settings=settings,
        since=kw.pop("since", SINCE),
        until=kw.pop("until", UNTIL),
        **kw,
    )


class RulesTest(unittest.TestCase):
    def test_drop_ceilings_match_decision_7_2(self):
        self.assertEqual(at.fusion_drop_ceiling_ms("subtle", 300_000), 0)
        self.assertEqual(at.fusion_drop_ceiling_ms("subtle", None), 0)
        self.assertEqual(at.fusion_drop_ceiling_ms("balanced", 300_000), 5_000)
        self.assertEqual(at.fusion_drop_ceiling_ms("balanced", 200_000), 4_000)
        self.assertEqual(at.fusion_drop_ceiling_ms("balanced", 123_456), 2_469)
        self.assertEqual(at.fusion_drop_ceiling_ms("bold", 150_000), 7_500)
        self.assertEqual(at.fusion_drop_ceiling_ms("bold", 400_000), 10_000)
        self.assertIsNone(at.fusion_drop_ceiling_ms("bold", None))
        self.assertIsNone(at.fusion_drop_ceiling_ms("balanced", 0))

    def test_qualification_threshold_matches_policy(self):
        self.assertEqual(at.qualification_threshold_ms(0), 30_000)
        self.assertEqual(at.qualification_threshold_ms(240_000), 30_000)
        self.assertEqual(at.qualification_threshold_ms(30_000), 30_000)
        self.assertEqual(at.qualification_threshold_ms(20_000), 10_000)
        self.assertEqual(at.qualification_threshold_ms(8_000), 5_000)
        self.assertEqual(at.qualification_threshold_ms(4_000), 4_000)
        self.assertEqual(at.qualification_threshold_ms(11_001), 5_501)


class ParsingTest(unittest.TestCase):
    def test_threadtime_with_year_and_utc(self):
        line = at.parse_logcat_line(
            "2026-12-20 10:03:12.000  4321  4400 I SonusTransition: start kind=blend origin=fusion overlapMs=8000 crossoverMs=4000 leadFrames=1 preRollFrames=2 rate=48000",
            2000,
        )
        self.assertEqual(line.tag, "SonusTransition")
        self.assertEqual(line.pid, 4321)
        self.assertEqual(line.time, dt.datetime(2026, 12, 20, 10, 3, 12, tzinfo=dt.timezone.utc))
        event = at.parse_event(line)
        self.assertEqual(event.type, "start")
        self.assertEqual(event.data["overlapMs"], 8000)
        self.assertEqual(event.data["rate"], 48000)

    def test_threadtime_without_year_uses_default_year(self):
        line = at.parse_logcat_line("12-20 10:00:01.123456  1  2 I flutter : SONUS_TRANSITION_PLAN nextWindow=0..null/fullFile", 2026)
        self.assertEqual(line.time.year, 2026)
        self.assertEqual(line.time.microsecond, 123456)
        event = at.parse_event(line)
        self.assertEqual(event.type, "plan")
        self.assertIsNone(event.data["kind"])
        self.assertEqual(event.data["nextWindowStartMs"], 0)
        self.assertIsNone(event.data["nextWindowEndMs"])
        self.assertEqual(event.data["nextWindowReason"], "fullFile")

    def test_zone_suffix_and_bare_lines(self):
        line = at.parse_logcat_line("2026-12-20 10:00:00.000 +0000  5  6 I SonusTransition: cancel reason=late armed=false", 2026)
        event = at.parse_event(line)
        self.assertEqual(event.data, {"reason": "late", "armed": False})
        bare = at.parse_logcat_line("crossover heardMs=12 exitInFrames=3", 2026)
        self.assertIsNone(bare.time)
        self.assertEqual(at.parse_event(bare).data["heardMs"], 12)

    def test_declined_plan_line_never_matches_a_start(self):
        # The player now logs a pair it sends no plan for (kind=none).
        line = at.parse_logcat_line(
            "2026-12-20 10:00:00.000  1  2 I flutter : SONUS_TRANSITION_PLAN kind=none origin=fusion reason=notOverlapping:gapless",
            2026,
        )
        declined = at.parse_event(line)
        self.assertEqual(declined.type, "plan")
        self.assertEqual(declined.data["kind"], "none")
        self.assertIsNone(declined.data["overlapMs"])
        start = at.parse_event(
            at.parse_logcat_line(
                "2026-12-20 10:00:05.000  1  3 I SonusTransition: start kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 leadFrames=1 preRollFrames=2 rate=48000",
                2026,
            )
        )
        transitions, _ = at.build_transitions([declined, start])
        self.assertEqual(len(transitions), 1)
        self.assertIsNone(transitions[0].plan)

    def test_other_tags_ignored(self):
        line = at.parse_logcat_line("2026-12-20 10:00:00.000  5  6 I OtherApp: start kind=fade origin=fusion", 2026)
        self.assertIsNone(at.parse_event(line))

    def test_dedup_across_capture_and_dump(self):
        events, stats = at.read_events([LOG, LOG], 2026, None, SINCE, UNTIL)
        single, _ = at.read_events([LOG], 2026, None, SINCE, UNTIL)
        self.assertEqual(len(events), len(single))
        self.assertGreater(stats["duplicates"], 0)

    def test_pid_filter(self):
        events, stats = at.read_events([LOG], 2026, {4321}, SINCE, UNTIL)
        self.assertEqual(stats["other_pid"], 1)
        self.assertTrue(all(e.line.pid == 4321 for e in events))

    def test_window_filter(self):
        late = dt.datetime(2026, 12, 20, 10, 5, tzinfo=dt.timezone.utc)
        events, stats = at.read_events([LOG], 2026, None, late, UNTIL)
        self.assertTrue(all(e.line.time >= late for e in events))
        self.assertGreater(stats["outside_window"], 0)


class TransitionTest(unittest.TestCase):
    def test_full_block_balanced(self):
        report = run(good_extract(), pids={4321})
        rows = report["transitions"]
        self.assertEqual([r["outcome"] for r in rows], ["crossed", "crossed", "cancelled"])
        first, second, third = rows
        self.assertEqual(first["checks"]["drop_ceiling"]["status"], at.PASS)
        self.assertEqual(first["checks"]["drop_ceiling"]["ceilingMs"], 4000)
        self.assertEqual(first["checks"]["crossover_timing"]["errorMs"], 30)
        self.assertEqual(first["checks"]["crossover_timing"]["status"], at.PASS)
        self.assertEqual(first["checks"]["r13_overlap"]["status"], at.PASS)
        self.assertEqual(first["checks"]["db_consistency"]["status"], at.PASS)
        self.assertEqual(first["leadMs"], 100)
        self.assertEqual(first["outgoingSong"], "Song A")
        # 4.5 s dropped from a 200 s song: Balanced allows 4 s.
        self.assertEqual(second["checks"]["drop_ceiling"]["status"], at.FAIL)
        # Planned C = incoming window start 1500 + C offset 3000.
        self.assertEqual(second["checks"]["crossover_timing"]["plannedMs"], 4500)
        self.assertEqual(second["checks"]["crossover_timing"]["status"], at.FAIL)
        self.assertEqual(third["cancelReason"], "seek")
        self.assertEqual(report["counts"]["cancel_reasons"], {"seek": 1})
        self.assertEqual(report["verdict"], at.FAIL)

    def test_bold_allows_the_same_drop(self):
        report = run(good_extract(), personality="bold", pids={4321})
        self.assertEqual(report["transitions"][1]["checks"]["drop_ceiling"]["status"], at.PASS)
        self.assertEqual(report["transitions"][1]["checks"]["drop_ceiling"]["ceilingMs"], 10000)

    def test_unknown_duration_is_unchecked_never_pass(self):
        report = run(None, pids={4321})
        drop = report["transitions"][0]["checks"]["drop_ceiling"]
        self.assertEqual(drop["status"], at.UNCHECKED)
        self.assertIn(report["verdict"], (at.FAIL, "incomplete"))
        # Remove the failing transition: still never "pass" without durations.
        report = run(None, pids={4321}, until=dt.datetime(2026, 12, 20, 10, 5, tzinfo=dt.timezone.utc))
        self.assertEqual(report["verdict"], "incomplete")

    def test_unknown_personality_is_unchecked(self):
        report = run(good_extract(), personality=None, pids={4321})
        self.assertEqual(report["transitions"][0]["checks"]["drop_ceiling"]["status"], at.UNCHECKED)

    def test_subtle_allows_trailing_silence_but_no_music(self):
        lines = [
            "2026-12-20 10:00:01.000  1  1 I flutter : SONUS_TRANSITION_PLAN kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 droppedMs=0 trimTrailMs=8000 trimLeadMs=0 nextWindow=0..null/fullFile",
            "2026-12-20 10:01:00.000  1  1 I SonusTransition: start kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 leadFrames=0 preRollFrames=0 rate=48000",
            "2026-12-20 10:01:01.500  1  1 I SonusTransition: crossover heardMs=1510 exitInFrames=0",
            "2026-12-20 10:02:01.000  1  1 I flutter : SONUS_TRANSITION_PLAN kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 droppedMs=200 trimTrailMs=0 trimLeadMs=0 nextWindow=0..null/fullFile",
            "2026-12-20 10:03:00.000  1  1 I SonusTransition: start kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 leadFrames=0 preRollFrames=0 rate=48000",
            "2026-12-20 10:03:01.500  1  1 I SonusTransition: crossover heardMs=1500 exitInFrames=0",
        ]
        with tempfile.TemporaryDirectory() as tmp:
            log = pathlib.Path(tmp) / "log.txt"
            log.write_text("\n".join(lines) + "\n", encoding="utf-8")
            report = run(None, personality="subtle", logs=[log])
        first, second = report["transitions"]
        self.assertEqual(first["checks"]["drop_ceiling"]["status"], at.PASS)
        self.assertEqual(first["checks"]["subtle_no_music_dropped"]["status"], at.PASS)
        self.assertEqual(second["checks"]["subtle_no_music_dropped"]["status"], at.FAIL)
        self.assertEqual(second["checks"]["drop_ceiling"]["status"], at.FAIL)

    def test_crossfade_never_drops(self):
        lines = [
            "2026-12-20 10:00:01.000  1  1 I flutter : SONUS_TRANSITION_PLAN kind=fade origin=crossfade overlapMs=6000 crossoverMs=3000 droppedMs=10 trimTrailMs=0 trimLeadMs=0",
            "2026-12-20 10:01:00.000  1  1 I SonusTransition: start kind=fade origin=crossfade overlapMs=6000 crossoverMs=3000 leadFrames=0 preRollFrames=0 rate=48000",
            "2026-12-20 10:01:03.000  1  1 I SonusTransition: crossover heardMs=3000 exitInFrames=0",
        ]
        with tempfile.TemporaryDirectory() as tmp:
            log = pathlib.Path(tmp) / "log.txt"
            log.write_text("\n".join(lines) + "\n", encoding="utf-8")
            report = run(None, personality=None, settings="crossfade", logs=[log])
        self.assertEqual(report["transitions"][0]["checks"]["drop_ceiling"]["status"], at.FAIL)
        self.assertEqual(report["block_checks"]["origin_matches_settings"]["status"], at.PASS)

    def test_r13_third_and_short_song(self):
        extract = good_extract()
        extract["sessions"][1]["track_duration_ms"] = 20_000  # incoming of transition 1
        report = run(extract, pids={4321})
        detail = report["transitions"][0]["checks"]["r13_overlap"]
        self.assertEqual(detail["status"], at.FAIL)
        self.assertIn("shorter than 30 s", detail["detail"])

    def test_db_disagreement_fails(self):
        extract = good_extract()
        extract["endings"][0]["dropped_content_ms"] = 2500
        extract["sessions"][0]["end_reason"] = "skipped"
        report = run(extract, pids={4321})
        check = report["transitions"][0]["checks"]["db_consistency"]
        self.assertEqual(check["status"], at.FAIL)
        self.assertIn("dropped_content_ms", check["detail"])
        self.assertIn("end_reason", check["detail"])

    def test_handoff_without_log_is_still_checked(self):
        extract = good_extract()
        report = run(extract, logs=[], pids={4321})
        rows = report["transitions"]
        self.assertEqual([r["outcome"] for r in rows], ["db-only", "db-only"])
        self.assertEqual(rows[0]["checks"]["drop_ceiling"]["status"], at.PASS)
        self.assertEqual(rows[1]["checks"]["drop_ceiling"]["status"], at.FAIL)
        self.assertEqual(report["block_checks"]["log"]["status"], at.UNCHECKED)

    def test_ordinal_matching_without_timestamps(self):
        lines = [
            "SONUS_TRANSITION_PLAN kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 droppedMs=0 trimTrailMs=0 trimLeadMs=0",
            "start kind=fade origin=fusion overlapMs=3000 crossoverMs=1500 leadFrames=0 preRollFrames=0 rate=48000",
            "crossover heardMs=1500 exitInFrames=0",
        ]
        extract = {
            "sessions": [
                session("S1", "A", "2026-12-20T10:00:00Z", "2026-12-20T10:03:00Z", 170000, 180000),
                session("S2", "B", "2026-12-20T10:03:00Z", "2026-12-20T10:06:00Z", 170000, 180000),
            ],
            "endings": [ending("S1", "fusionHandoff", "fade", "2026-12-20T10:03:00Z", 170000)],
            "qualified_plays": [play("Q1", "S1", "A", 30000, 180000), play("Q2", "S2", "B", 30000, 180000)],
        }
        with tempfile.TemporaryDirectory() as tmp:
            log = pathlib.Path(tmp) / "log.txt"
            log.write_text("\n".join(lines) + "\n", encoding="utf-8")
            report = run(extract, logs=[log])
        row = report["transitions"][0]
        self.assertEqual(row["endingSessionId"], "S1")
        self.assertEqual(row["checks"]["db_consistency"]["status"], at.PASS)
        self.assertEqual(report["verdict"], at.PASS)


class OrphanTest(unittest.TestCase):
    @staticmethod
    def _events(*messages):
        lines = [
            at.parse_logcat_line(f"2026-12-20 10:00:{i:02d}.000 +0000  5  6 I SonusTransition: {m}", 2026)
            for i, m in enumerate(messages)
        ]
        return [at.parse_event(line) for line in lines]

    def test_cancel_of_an_unarmed_plan_is_not_an_orphan(self):
        # A seek before the fade was armed cancels a plan that never started.
        events = self._events("cancel reason=seek armed=false")
        transitions, orphans = at.build_transitions(events)
        self.assertEqual(([], []), (transitions, orphans))

    def test_armed_cancel_or_crossover_without_a_start_is_an_orphan(self):
        events = self._events("cancel reason=seek armed=true", "crossover heardMs=3000 exitInFrames=1")
        _, orphans = at.build_transitions(events)
        self.assertEqual(["cancel", "crossover"], [e.type for e in orphans])


class AccountingTest(unittest.TestCase):
    def checks(self, extract, settings="fusion"):
        return at.check_accounting(extract, settings)

    def test_good_block_passes(self):
        checks = self.checks(good_extract())
        for name, check in checks.items():
            self.assertEqual(check["status"], at.PASS, name)

    def test_overlapping_sessions_fail(self):
        extract = good_extract()
        extract["sessions"][0]["ended_at"] = "2026-12-20T10:03:20.000000Z"
        self.assertEqual(self.checks(extract)["one_session_at_a_time"]["status"], at.FAIL)

    def test_credit_above_wall_clock_fails(self):
        extract = good_extract()
        extract["sessions"][2]["listened_duration_ms"] = 300_000
        extract["endings"][2]["credited_ms"] = 300_000
        self.assertEqual(self.checks(extract)["credited_within_wall_clock"]["status"], at.FAIL)

    def test_open_last_session_does_not_inflate_the_total(self):
        # Block 2 (2026-12-16): the session still playing when the block
        # stopped has credit but no end; its time is not part of the span.
        extract = good_extract()
        last = extract["sessions"][-1]
        extract["sessions"].append(
            session("S9", "Z", last["ended_at"], None, 90_000, 180000)
        )
        self.assertEqual(self.checks(extract)["credited_within_wall_clock"]["status"], at.PASS)

    def test_ending_credit_must_equal_session(self):
        extract = good_extract()
        extract["endings"][0]["credited_ms"] = 1
        self.assertEqual(self.checks(extract)["ending_credit_matches_session"]["status"], at.FAIL)

    def test_phantom_and_duplicate_plays_fail(self):
        extract = good_extract()
        extract["sessions"].append(session("S4", "D", "2026-12-20T10:10:00Z", "2026-12-20T10:10:20Z", 20000, 200000, "skipped"))
        extract["qualified_plays"].append(play("Q4", "S4", "D", 20000, 200000))
        extract["qualified_plays"].append(play("Q5", "S1", "A", 30000, 200000))
        extract["qualified_plays"].append(play("Q6", "S-missing", "Z", 30000, 200000))
        checks = self.checks(extract)
        self.assertEqual(checks["no_phantom_qualified_play"]["status"], at.FAIL)
        self.assertIn("Q4", checks["no_phantom_qualified_play"]["detail"])
        self.assertIn("Q6", checks["no_phantom_qualified_play"]["detail"])
        self.assertEqual(checks["no_duplicate_qualified_play"]["status"], at.FAIL)

    def test_handoff_does_not_qualify_by_itself(self):
        extract = good_extract()
        # 25 s credited before C: a handoff, but not a qualified stream.
        extract["sessions"][0]["listened_duration_ms"] = 25_000
        extract["endings"][0]["credited_ms"] = 25_000
        checks = self.checks(extract)
        self.assertEqual(checks["no_phantom_qualified_play"]["status"], at.FAIL)

    def test_missing_play_is_review(self):
        extract = good_extract()
        extract["qualified_plays"].pop()
        self.assertEqual(self.checks(extract)["no_missing_qualified_play"]["status"], at.REVIEW)

    def test_kind_and_reason_must_agree(self):
        extract = good_extract()
        extract["endings"].append(ending("S3", "userSkip"))
        extract["endings"].pop(2)
        checks = self.checks(extract)
        self.assertEqual(checks["ending_kind_vs_end_reason"]["status"], at.FAIL)

    def test_settings_off_expects_no_endings(self):
        self.assertEqual(self.checks(good_extract(), "off")["no_endings_with_settings_off"]["status"], at.FAIL)
        extract = good_extract()
        extract["endings"] = []
        self.assertEqual(self.checks(extract, "off")["no_endings_with_settings_off"]["status"], at.PASS)
        self.assertEqual(self.checks(extract, None)["no_endings_with_settings_off"]["status"], at.UNCHECKED)

    def test_settings_off_ignores_sessions_carried_over_from_before_the_block(self):
        # Device QA 2026-12-17: a session from the previous block (Skip Silence
        # on) ended by a skip inside the settings-off block.
        extract = good_extract()
        since = dt.datetime(2026, 12, 20, 10, 6, 40, tzinfo=dt.timezone.utc)
        check = at.check_accounting(extract, "off", since=since)["no_endings_with_settings_off"]
        self.assertEqual(check["status"], at.PASS)
        self.assertIn("3 carried over", check["detail"])
        early = dt.datetime(2026, 12, 20, 10, 3, 0, tzinfo=dt.timezone.utc)
        check = at.check_accounting(extract, "off", since=early)["no_endings_with_settings_off"]
        self.assertEqual(check["status"], at.FAIL)  # S2 and S3 started inside the block

    def test_settings_off_with_transitions_fails(self):
        extract = good_extract()
        extract["endings"] = []
        report = run(extract, personality=None, settings="off", pids={4321})
        self.assertEqual(report["block_checks"]["no_transitions_with_settings_off"]["status"], at.FAIL)


class FixtureCheckTest(unittest.TestCase):
    def test_analysis_rows_compared_with_manifest(self):
        manifest = {
            "tolerances_ms": {"silence_edge": 60},
            "tolerances_bpm": 1.0,
            "fixtures": [
                {"id": "a", "title": "SonusQA a", "expected_analysis": {"leading_silence_ms": 2000, "trailing_silence_ms": 8000, "tempo_bpm": None}},
                {"id": "b", "title": "SonusQA b", "expected_analysis": {"leading_silence_ms": 0, "trailing_silence_ms": 0, "tempo_bpm": 120.0}},
                {"id": "c", "title": "SonusQA c", "expected_analysis": {"leading_silence_ms": 0, "trailing_silence_ms": 0, "tempo_bpm": None}},
            ],
        }
        extract = {"audio_analysis": [
            {"song_title": "SonusQA a", "leading_silence_ms": 2030, "trailing_silence_ms": 7990, "tempo_bpm": None},
            {"song_title": "SonusQA b", "leading_silence_ms": 0, "trailing_silence_ms": 400, "tempo_bpm": 126.0},
        ]}
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "m.json"
            path.write_text(json.dumps(manifest), encoding="utf-8")
            checks = at.check_fixtures(extract, path)
        self.assertEqual(checks["fixture:a"]["status"], at.PASS)
        self.assertEqual(checks["fixture:b"]["status"], at.FAIL)
        self.assertEqual(checks["fixture:c"]["status"], at.UNCHECKED)


class CliTest(unittest.TestCase):
    def test_block_dir_writes_new_report_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            block = pathlib.Path(tmp)
            (block / "db").mkdir()
            (block / "logcat-transitions.txt").write_text(LOG.read_text(encoding="utf-8"), encoding="utf-8")
            (block / "logcat-dump.txt").write_text(LOG.read_text(encoding="utf-8"), encoding="utf-8")
            (block / "db" / "db-extract.json").write_text(json.dumps(good_extract()), encoding="utf-8")
            (block / "owner-ratings.csv").write_text(
                "transition,from_song,to_song,rating (natural/acceptable/unwanted),click,level_jump,early_cut,notes\n1,A,B,natural,no,no,no,\n",
                encoding="utf-8",
            )
            (block / "block.json").write_text(json.dumps({
                "block": "3", "label": "fusion-bold",
                "settings": {"mode": "fusion", "origin": "fusion", "personality": "bold"},
                "device_window": {"since_utc": "2026-12-20T09:59:00.000000Z", "until_utc": "2026-12-20T10:15:00.000000Z"},
                "qa_pids": [4321],
                "log_files": ["logcat-transitions.txt", "logcat-app.txt", "logcat-dump.txt"],
            }), encoding="utf-8")
            code = at.main(["--block-dir", str(block)])
            reports = sorted(block.glob("analysis-*"))
            self.assertEqual(len(reports), 1)
            data = json.loads((reports[0] / "report.json").read_text(encoding="utf-8"))
            md = (reports[0] / "report.md").read_text(encoding="utf-8")
            # Bold: the 4.5 s drop passes, but the second crossover is 1.4 s late.
            self.assertEqual(data["inputs"]["personality"], "bold")
            self.assertEqual(data["log_stats"]["duplicates"] > 0, True)
            self.assertEqual(data["verdict"], at.FAIL)
            self.assertEqual(code, 1)
            self.assertIn("Owner ratings", md)
            self.assertIn("| 1 |", md)
            # A second run makes a second folder; nothing is overwritten.
            at.main(["--block-dir", str(block)])
            self.assertEqual(len(list(block.glob("analysis-*"))), 2)


if __name__ == "__main__":
    unittest.main()
