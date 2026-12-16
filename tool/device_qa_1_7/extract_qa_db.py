"""Sonus 1.7 device QA: read-only extract of a COPY of the Sonus QA database.

The copy is made by Invoke-QaEvidence.ps1 (`adb exec-out run-as
com.sonus.sonus_next.qa cat databases/sonus_next.db`). This script opens
that local copy read-only and immutable (it can never change it) and runs
SELECT statements only. It writes one JSON file with the rows the QA
analysis needs:

- playback_sessions (no user, artist or album fields; the song title only),
- playback_session_endings (D3, schema v58),
- qualified_plays (no user field),
- auto_lyrics_status (states only; never lyric text),
- audio_analysis summaries joined to song titles (no curves or blobs).

Usage:
  python -I extract_qa_db.py <copy.db> --out <new db-extract.json>
      [--since 2026-12-20T10:00:00Z] [--until 2026-12-20T11:00:00Z]
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import pathlib
import sqlite3
import sys
from typing import Any

SESSION_COLUMNS = (
    "id",
    "song_id",
    "song_title",
    "started_at",
    "ended_at",
    "listened_duration_ms",
    "track_duration_ms",
    "final_position_ms",
    "end_reason",
    "source_context",
)

ENDING_COLUMNS = (
    "playback_session_id",
    "ending_kind",
    "transition_kind",
    "crossover_at",
    "credited_ms",
    "audible_ms",
    "incoming_audible_before_credit_ms",
    "outgoing_audible_after_credit_ms",
    "effective_end_ms",
    "outgoing_reached_effective_end",
    "dropped_content_ms",
    "trimmed_leading_ms",
    "trimmed_trailing_ms",
    "audio_edit_id",
    "deck_frames",
)

PLAY_COLUMNS = (
    "id",
    "playback_session_id",
    "song_id",
    "qualified_at",
    "listened_duration_ms",
    "track_duration_ms",
)

AUTO_LYRICS_COLUMNS = (
    "song_id",
    "state",
    "need",
    "method",
    "quality_tier",
    "confidence",
    "lines_total",
    "lines_timed",
    "engine",
    "algorithm_version",
    "failure_code",
    "attempts",
    "detected_at",
    "processed_at",
    "updated_at",
)

ANALYSIS_COLUMNS = (
    "analysis_version",
    "status",
    "mime",
    "decoder_name",
    "sample_rate",
    "channels",
    "declared_duration_ms",
    "decoded_duration_ms",
    "missing_ms",
    "leading_silence_ms",
    "trailing_silence_ms",
    "silence_trusted",
    "integrated_lufs",
    "loudness_range_lu",
    "true_peak_dbtp",
    "tempo_bpm",
    "tempo_confidence",
    "limitations",
    "reliability_flags",
    "failure_code",
    "analysed_at",
)


def open_read_only(path: pathlib.Path) -> sqlite3.Connection:
    uri = path.resolve().as_uri() + "?mode=ro&immutable=1"
    db = sqlite3.connect(uri, uri=True)
    db.row_factory = sqlite3.Row
    # Belt and braces: the connection refuses every write.
    db.execute("PRAGMA query_only = ON")
    return db


def _columns(db: sqlite3.Connection, table: str) -> set[str]:
    return {row[1] for row in db.execute(f'PRAGMA table_info("{table}")')}


def _select(db: sqlite3.Connection, table: str, wanted: tuple[str, ...], where: str = "", params: tuple[Any, ...] = ()) -> tuple[list[dict[str, Any]], list[str]]:
    have = _columns(db, table)
    if not have:
        return [], [f"table {table} missing"]
    present = [c for c in wanted if c in have]
    missing = [f"{table}.{c} missing" for c in wanted if c not in have]
    cols = ", ".join(f'"{c}"' for c in present)
    sql = f'SELECT {cols} FROM "{table}" {where}'
    return [dict(row) for row in db.execute(sql, params)], missing


def _iso(stamp: dt.datetime) -> str:
    """The same text form Dart writes (UTC, microseconds, Z), so string
    comparison in SQL orders correctly."""
    return stamp.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def _parse(value: str | None) -> dt.datetime | None:
    if not value:
        return None
    stamp = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    return stamp if stamp.tzinfo else stamp.replace(tzinfo=dt.timezone.utc)


def extract(path: pathlib.Path, since: dt.datetime | None, until: dt.datetime | None) -> dict[str, Any]:
    db = open_read_only(path)
    notes: list[str] = []
    try:
        user_version = db.execute("PRAGMA user_version").fetchone()[0]
        lo = _iso(since) if since else "0000"
        hi = _iso(until) if until else "9999"
        # A session belongs to the window when it overlaps it.
        sessions, missing = _select(
            db,
            "playback_sessions",
            SESSION_COLUMNS,
            "WHERE started_at <= ? AND (ended_at IS NULL OR ended_at >= ?) ORDER BY started_at, id",
            (hi, lo),
        )
        notes += missing
        ids = [s["id"] for s in sessions]
        marks = ",".join("?" * len(ids)) or "NULL"
        endings, missing = _select(
            db,
            "playback_session_endings",
            ENDING_COLUMNS,
            f"WHERE playback_session_id IN ({marks}) ORDER BY crossover_at, playback_session_id",
            tuple(ids),
        )
        notes += missing
        # Qualified plays of the window's sessions, and any qualified inside
        # the window whatever its session (a phantom has no real session).
        plays, missing = _select(
            db,
            "qualified_plays",
            PLAY_COLUMNS,
            f"WHERE playback_session_id IN ({marks}) OR (qualified_at >= ? AND qualified_at <= ?) ORDER BY qualified_at, id",
            tuple(ids) + (lo, hi),
        )
        notes += missing
        lyrics, missing = _select(db, "auto_lyrics_status", AUTO_LYRICS_COLUMNS, "ORDER BY song_id")
        notes += missing
        titles = {
            row["id"]: row["title"]
            for row in db.execute('SELECT id, title FROM "songs"')
        } if {"id", "title"} <= _columns(db, "songs") else {}
        for row in lyrics:
            row["song_title"] = titles.get(row["song_id"])
        analysis: list[dict[str, Any]] = []
        if _columns(db, "audio_analysis") and {"song_id", "audio_signature"} <= _columns(db, "media_file_bindings"):
            present = [c for c in ANALYSIS_COLUMNS if c in _columns(db, "audio_analysis")]
            cols = ", ".join(f'a."{c}"' for c in present)
            sql = (
                f'SELECT DISTINCT b.song_id AS song_id, {cols} FROM "audio_analysis" a '
                'JOIN "media_file_bindings" b ON b.audio_signature = a.audio_signature '
                "ORDER BY b.song_id"
            )
            analysis = [dict(row) for row in db.execute(sql)]
            for row in analysis:
                row["song_title"] = titles.get(row["song_id"])
        else:
            notes.append("audio_analysis or media_file_bindings.audio_signature missing")
    finally:
        db.close()
    return {
        "tool": "tool/device_qa_1_7/extract_qa_db.py",
        "source_db": str(path),
        "source_db_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "user_version": user_version,
        "window": {"since_utc": _iso(since) if since else None, "until_utc": _iso(until) if until else None},
        "notes": notes,
        "sessions": sessions,
        "endings": endings,
        "qualified_plays": plays,
        "auto_lyrics_status": lyrics,
        "audio_analysis": analysis,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("database", type=pathlib.Path, help="a local COPY of sonus_next.db")
    parser.add_argument("--out", type=pathlib.Path, required=True, help="new JSON file (never overwritten)")
    parser.add_argument("--since")
    parser.add_argument("--until")
    args = parser.parse_args(argv)
    if not args.database.is_file():
        parser.error(f"{args.database} not found")
    if args.out.exists():
        parser.error(f"{args.out} exists; evidence is never overwritten")
    report = extract(args.database, _parse(args.since), _parse(args.until))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with open(args.out, "x", encoding="utf-8") as handle:
        handle.write(json.dumps(report, indent=2, sort_keys=False) + "\n")
    print(
        f"{len(report['sessions'])} sessions, {len(report['endings'])} ending records, "
        f"{len(report['qualified_plays'])} qualified plays -> {args.out}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
