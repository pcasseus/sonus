"""Offline tests for extract_qa_db.py and make_fixtures.py."""

import array
import hashlib
import json
import math
import pathlib
import sqlite3
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import extract_qa_db as ex  # noqa: E402
import make_fixtures as mf  # noqa: E402

SCHEMA = """
CREATE TABLE songs (id TEXT PRIMARY KEY, title TEXT NOT NULL, artist_id TEXT);
CREATE TABLE playback_sessions (
  id TEXT PRIMARY KEY, user_id TEXT, song_id TEXT, artist_id TEXT, album_id TEXT,
  album_edition_id TEXT, song_title TEXT, artist_name TEXT, album_title TEXT,
  album_edition_title TEXT, started_at TEXT, ended_at TEXT,
  listened_duration_ms INTEGER, track_duration_ms INTEGER, final_position_ms INTEGER,
  end_reason TEXT, source_context TEXT, created_at TEXT, updated_at TEXT);
CREATE TABLE playback_session_endings (
  playback_session_id TEXT PRIMARY KEY, ending_kind TEXT, transition_kind TEXT,
  crossover_at TEXT, credited_ms INTEGER, audible_ms INTEGER,
  incoming_audible_before_credit_ms INTEGER, outgoing_audible_after_credit_ms INTEGER,
  effective_end_ms INTEGER, outgoing_reached_effective_end INTEGER,
  dropped_content_ms INTEGER, trimmed_leading_ms INTEGER, trimmed_trailing_ms INTEGER,
  audio_edit_id TEXT, deck_frames INTEGER);
CREATE TABLE qualified_plays (
  id TEXT PRIMARY KEY, playback_session_id TEXT UNIQUE, user_id TEXT, song_id TEXT,
  artist_id TEXT, album_id TEXT, album_edition_id TEXT, qualified_at TEXT,
  listened_duration_ms INTEGER, track_duration_ms INTEGER, created_at TEXT);
CREATE TABLE auto_lyrics_status (
  song_id TEXT PRIMARY KEY, state TEXT, need TEXT, method TEXT, quality_tier INTEGER,
  confidence REAL, lines_total INTEGER, lines_timed INTEGER, engine TEXT,
  algorithm_version INTEGER, audio_signature TEXT, source_text_hash TEXT,
  failure_code TEXT, attempts INTEGER, detected_at TEXT, processed_at TEXT, updated_at TEXT);
CREATE TABLE media_file_bindings (id TEXT PRIMARY KEY, song_id TEXT, file_path TEXT, audio_signature TEXT);
CREATE TABLE audio_analysis (
  audio_signature TEXT PRIMARY KEY, analysis_version INTEGER, status TEXT, mime TEXT,
  decoded_duration_ms INTEGER, leading_silence_ms INTEGER, trailing_silence_ms INTEGER,
  silence_trusted INTEGER, tempo_bpm REAL, energy_curve BLOB, reliability_flags TEXT,
  limitations TEXT, analysed_at TEXT);
PRAGMA user_version = 58;
"""


def make_db(path: pathlib.Path) -> None:
    db = sqlite3.connect(path)
    db.executescript(SCHEMA)
    db.executemany("INSERT INTO songs VALUES (?, ?, ?)", [("A", "Song A", "ar"), ("B", "Song B", "ar"), ("Z", "Old", "ar")])
    rows = [
        ("S0", "Z", "2026-12-19T08:00:00.000000Z", "2026-12-19T08:03:00.000000Z", 180000),
        ("S1", "A", "2026-12-20T10:00:00.000000Z", "2026-12-20T10:03:00.000000Z", 176000),
        ("S2", "B", "2026-12-20T10:03:00.000000Z", None, 10000),
    ]
    for sid, song, start, end, listened in rows:
        db.execute(
            "INSERT INTO playback_sessions VALUES (?, 'user-secret', ?, 'ar', 'al', 'ed', ?, 'Artist Private', 'Album', 'Ed', ?, ?, ?, 180000, 0, ?, NULL, 'c', 'u')",
            (sid, song, f"Song {song}", start, end, listened, "completed" if end else None),
        )
    db.execute(
        "INSERT INTO playback_session_endings VALUES ('S1', 'fusionHandoff', 'blend', '2026-12-20T10:03:00.000000Z', 176000, 180000, NULL, 4000, NULL, 1, 2000, 0, 0, NULL, NULL)"
    )
    db.execute("INSERT INTO playback_session_endings VALUES ('S0', 'naturalCompletion', NULL, NULL, 180000, 180000, NULL, NULL, NULL, NULL, 0, 0, 0, NULL, NULL)")
    db.execute("INSERT INTO qualified_plays VALUES ('Q0', 'S0', 'user-secret', 'Z', 'ar', 'al', 'ed', '2026-12-19T08:00:30.000000Z', 30000, 180000, 'c')")
    db.execute("INSERT INTO qualified_plays VALUES ('Q1', 'S1', 'user-secret', 'A', 'ar', 'al', 'ed', '2026-12-20T10:00:30.000000Z', 30000, 180000, 'c')")
    db.execute("INSERT INTO qualified_plays VALUES ('QX', 'S-gone', 'user-secret', 'A', 'ar', 'al', 'ed', '2026-12-20T10:01:00.000000Z', 30000, 180000, 'c')")
    db.execute("INSERT INTO auto_lyrics_status VALUES ('A', 'generated', 'transcription', 'transcription', 1, 0.7, 20, 20, 'whisper', 1, 'sig', 'h', NULL, 1, 'd', 'p', 'u')")
    db.execute("INSERT INTO media_file_bindings VALUES ('b1', 'A', '/storage/x.mp3', 'sigA')")
    db.execute("INSERT INTO audio_analysis VALUES ('sigA', 5, 'complete', 'audio/mpeg', 180000, 2000, 8000, 1, 120.0, x'00', '', '', 't')")
    db.commit()
    db.close()


class ExtractTest(unittest.TestCase):
    def test_window_rows_without_personal_fields_and_source_unchanged(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "copy.db"
            make_db(path)
            before = hashlib.sha256(path.read_bytes()).hexdigest()
            data = ex.extract(path, ex._parse("2026-12-20T09:59:00Z"), ex._parse("2026-12-20T10:15:00Z"))
            after = hashlib.sha256(path.read_bytes()).hexdigest()
        self.assertEqual(before, after)
        self.assertEqual(data["source_db_sha256"], before)
        self.assertEqual(data["user_version"], 58)
        self.assertEqual([s["id"] for s in data["sessions"]], ["S1", "S2"])
        self.assertEqual([e["playback_session_id"] for e in data["endings"]], ["S1"])
        self.assertEqual({p["id"] for p in data["qualified_plays"]}, {"Q1", "QX"})
        text = json.dumps(data)
        for private in ("user-secret", "Artist Private", "user_id", "artist_name", "/storage/x.mp3", "energy_curve"):
            self.assertNotIn(private, text)
        self.assertEqual(data["auto_lyrics_status"][0]["song_title"], "Song A")
        self.assertEqual(data["audio_analysis"][0]["leading_silence_ms"], 2000)
        self.assertEqual(data["audio_analysis"][0]["song_title"], "Song A")

    def test_connection_refuses_writes(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "copy.db"
            make_db(path)
            db = ex.open_read_only(path)
            try:
                with self.assertRaises(sqlite3.DatabaseError):
                    db.execute("DELETE FROM songs")
            finally:
                db.close()

    def test_missing_tables_are_reported_not_fatal(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "old.db"
            db = sqlite3.connect(path)
            db.executescript("CREATE TABLE playback_sessions (id TEXT, song_id TEXT, started_at TEXT, ended_at TEXT);")
            db.close()
            data = ex.extract(path, None, None)
        self.assertIn("table playback_session_endings missing", data["notes"])
        self.assertIn("playback_sessions.listened_duration_ms missing", data["notes"])

    def test_cli_never_overwrites(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "copy.db"
            make_db(path)
            out = pathlib.Path(tmp) / "x.json"
            self.assertEqual(ex.main([str(path), "--out", str(out)]), 0)
            with self.assertRaises(SystemExit):
                ex.main([str(path), "--out", str(out)])


def tone(ms: int, db: float, freq: float = 440.0) -> array.array:
    amp = 10 ** (db / 20)
    n = mf.RATE * ms // 1000
    return array.array("h", (int(round(amp * 32767 * math.sin(2 * math.pi * freq * i / mf.RATE))) for i in range(n)))


def zeros(ms: int) -> array.array:
    return array.array("h", bytes(2 * (mf.RATE * ms // 1000)))


class SilenceModelTest(unittest.TestCase):
    def test_digital_edges_measured_exactly(self):
        samples = zeros(2000) + tone(3000, -12) + zeros(1500)
        result = mf.expected_silence(samples)
        self.assertEqual(result["leading_silence_ms"], 2000)
        self.assertEqual(result["trailing_silence_ms"], 1500)
        self.assertEqual(result["internal_gaps_ms"], [])

    def test_internal_gap_reported_only_from_one_second(self):
        samples = tone(2000, -12) + zeros(1200) + tone(2000, -12) + zeros(500) + tone(2000, -12)
        result = mf.expected_silence(samples)
        self.assertEqual(result["internal_gaps_ms"], [[2000, 3200]])

    def test_quiet_is_not_silence(self):
        result = mf.expected_silence(tone(2000, -50))
        self.assertEqual((result["leading_silence_ms"], result["trailing_silence_ms"]), (0, 0))
        self.assertEqual(result["threshold_dbfs"], -90.0)

    def test_quiet_tail_below_threshold_is_silence(self):
        # -12 dB music, then a -80 dBFS tail: threshold is -60 dBFS.
        samples = tone(3000, -12) + tone(1000, -85)
        result = mf.expected_silence(samples)
        self.assertEqual(result["trailing_silence_ms"], 1000)


class FixturesTest(unittest.TestCase):
    def test_generator_is_deterministic_and_matches_committed_manifest(self):
        committed = json.loads((HERE.parent / mf.MANIFEST_NAME).read_text(encoding="utf-8"))
        ids = [f["id"] for f in committed["fixtures"]]
        self.assertEqual(ids, [f.id for f in mf.FIXTURES])
        self.assertEqual(committed["generator_version"], mf.GENERATOR_VERSION)
        with tempfile.TemporaryDirectory() as tmp:
            first = mf.generate(pathlib.Path(tmp) / "one", {"short-20s"})
            second = mf.generate(pathlib.Path(tmp) / "two", {"short-20s"})
            self.assertEqual(first["fixtures"][0]["sha256_wav"], second["fixtures"][0]["sha256_wav"])
            entry = next(f for f in committed["fixtures"] if f["id"] == "short-20s")
            self.assertEqual(first["fixtures"][0]["sha256_wav"], entry["sha256_wav"])
            self.assertEqual(first["fixtures"][0]["expected_analysis"], entry["expected_analysis"])
            self.assertEqual(mf.verify(pathlib.Path(tmp) / "one", pathlib.Path(tmp) / "one" / mf.MANIFEST_NAME), [])
            with self.assertRaises(FileExistsError):
                mf.generate(pathlib.Path(tmp) / "one", {"short-20s"})

    def test_committed_expectations_cover_required_kinds(self):
        committed = {f["id"]: f for f in json.loads((HERE.parent / mf.MANIFEST_NAME).read_text(encoding="utf-8"))["fixtures"]}
        self.assertEqual(committed["click-120bpm"]["expected_analysis"]["tempo_bpm"], 120.0)
        self.assertEqual(committed["silence-lead2000-trail8000"]["expected_analysis"]["leading_silence_ms"], 2000)
        self.assertEqual(committed["silence-lead2000-trail8000"]["expected_analysis"]["trailing_silence_ms"], 8000)
        self.assertEqual(committed["internal-pause"]["expected_analysis"]["internal_gaps_ms"], [[30000, 34000]])
        self.assertEqual(committed["near-silent"]["expected_analysis"]["trailing_silence_ms"], 0)
        self.assertEqual(committed["album-continuous-01"]["expected_analysis"]["trailing_silence_ms"], 0)
        self.assertEqual(committed["album-continuous-02"]["expected_analysis"]["leading_silence_ms"], 0)
        self.assertLess(committed["short-20s"]["duration_ms"], 30000)
        for f in committed.values():
            self.assertRegex(f["sha256_wav"], "^[0-9a-f]{64}$")


if __name__ == "__main__":
    unittest.main()
