"""Sonus 1.7 device QA: transition and listening-accounting analyser.

Reads what the evidence collector saved for one QA block (logcat lines and
a read-only database extract) and checks, per transition and for the
block as a whole, the rules that a computer can judge:

- dropped music stays within the personality's ceiling (decision §7.2):
  Subtle none, Balanced min(5 s, 2 %), Bold min(10 s, 5 %), crossfade none;
- R-13: no overlap above a third of either song, none for a song < 30 s;
- the crossover the listener heard against the planned crossover;
- cancellations and their reasons;
- D3 accounting: handoffs are `completed` (never skips), user skips are
  `skipped`, no two sessions open together, credited time never above
  wall-clock time, no qualified play without enough credited time, no
  duplicate qualified play, and no ending records while every transition
  setting is off (R-12).

A check that lacks the data it needs (for example the song's duration,
or the Fusion personality) is reported as "unchecked", never as a pass.

Python 3 standard library only. Read-only: it never writes anything but its
own new report folder.

Usage:
  python -I analyse_transitions.py --block-dir <block folder>
  python -I analyse_transitions.py --log logcat.txt [--log more.txt]
      [--db-extract db-extract.json] [--origin fusion --personality bold]
      [--settings off|crossfade|fusion|skipSilence] [--out <new folder>]
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import math
import pathlib
import re
import sys
from dataclasses import dataclass, field
from typing import Any

PASS, FAIL, REVIEW, UNCHECKED = "pass", "fail", "review", "unchecked"

PLAN_PREFIX = "SONUS_TRANSITION_PLAN"
KOTLIN_TAG = "SonusTransition"
DART_TAG = "flutter"

# R-13 and the qualification policy (ListeningQualificationPolicy).
SHORT_SONG_MS = 30_000
STANDARD_THRESHOLD_MS = 30_000
SHORT_TRACK_MINIMUM_MS = 5_000

# Crossover timing. Not an approved specification: the engine reads the
# incoming deck's position on the main thread after it switched, so a few
# tens of milliseconds are expected. Within PASS_MS passes; above FAIL_MS
# fails; in between needs a look.
CROSSOVER_PASS_MS = 250
CROSSOVER_FAIL_MS = 1_000

# How far apart a logcat crossover line and the ending record's
# `crossover_at` (the session's end, written by Dart when it hears the
# crossover event) may be to be the same transition.
MATCH_TOLERANCE_S = 3.0

# Tolerance for wall-clock comparisons (timestamps are written separately).
WALL_CLOCK_TOLERANCE_MS = 1_000

PERSONALITIES = ("subtle", "balanced", "bold")
ORIGINS = ("crossfade", "fusion")
HANDOFF_KINDS = {"fusionHandoff": "fusion", "crossfadeHandoff": "crossfade"}


# --------------------------------------------------------------- rules


def fusion_drop_ceiling_ms(personality: str, duration_ms: int | None) -> int | None:
    """The approved ceiling (transition_plan.dart fusionDropCeiling).

    None when it cannot be computed (unknown duration for Balanced/Bold).
    Subtle is zero whatever the duration.
    """
    if personality == "subtle":
        return 0
    if duration_ms is None or duration_ms <= 0:
        return None
    if personality == "balanced":
        return min(5_000, math.floor(duration_ms * 0.02))
    if personality == "bold":
        return min(10_000, math.floor(duration_ms * 0.05))
    raise ValueError(f"unknown personality {personality!r}")


def qualification_threshold_ms(track_duration_ms: int) -> int:
    """ListeningQualificationPolicy.thresholdFor, in milliseconds."""
    if track_duration_ms <= 0 or track_duration_ms >= STANDARD_THRESHOLD_MS:
        return STANDARD_THRESHOLD_MS
    half = math.ceil(track_duration_ms / 2)
    return min(track_duration_ms, max(SHORT_TRACK_MINIMUM_MS, half))


# --------------------------------------------------------------- logcat

_LOGCAT = re.compile(
    r"^(?:(?P<year>\d{4})-)?(?P<month>\d\d)-(?P<day>\d\d)\s+"
    r"(?P<h>\d\d):(?P<m>\d\d):(?P<s>\d\d)\.(?P<frac>\d+)"
    r"(?:\s+(?:[+-]\d{4}|UTC|GMT))?\s+"
    r"(?P<pid>\d+)\s+(?P<tid>\d+)\s+(?P<level>[VDIWEF])\s+"
    r"(?P<tag>.*?)\s*: (?P<msg>.*)$"
)


@dataclass
class LogLine:
    time: dt.datetime | None
    pid: int | None
    tag: str | None
    message: str
    source: str
    number: int


def parse_logcat_line(line: str, default_year: int, source: str = "", number: int = 0) -> LogLine:
    """One logcat line (threadtime, optionally with year and UTC); a line
    without a logcat prefix is kept as a bare message."""
    text = line.rstrip("\r\n")
    match = _LOGCAT.match(text)
    if not match:
        return LogLine(None, None, None, text.strip(), source, number)
    year = int(match["year"]) if match["year"] else default_year
    micros = int((match["frac"] + "000000")[:6])
    stamp = dt.datetime(
        year,
        int(match["month"]),
        int(match["day"]),
        int(match["h"]),
        int(match["m"]),
        int(match["s"]),
        micros,
        tzinfo=dt.timezone.utc,
    )
    return LogLine(stamp, int(match["pid"]), match["tag"].strip(), match["msg"], source, number)


def _fields(text: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for token in text.split():
        if "=" in token:
            key, _, value = token.partition("=")
            out[key] = value
    return out


def _int(value: str | None) -> int | None:
    if value is None or value == "null" or value == "":
        return None
    try:
        return int(value)
    except ValueError:
        return None


@dataclass
class Event:
    type: str  # plan | start | crossover | cancel
    line: LogLine
    data: dict[str, Any]


def parse_event(line: LogLine) -> Event | None:
    """Recognises the frozen build's QA lines (formats verified in
    native_mix_audio_player.dart `_logPlanForQa` and SonusMixPlayer.kt)."""
    msg = line.message
    if line.tag not in (None, DART_TAG, KOTLIN_TAG):
        return None
    if PLAN_PREFIX in msg and line.tag in (None, DART_TAG):
        body = msg[msg.index(PLAN_PREFIX) + len(PLAN_PREFIX):]
        f = _fields(body)
        data: dict[str, Any] = {
            "kind": f.get("kind"),
            "origin": f.get("origin"),
            "overlapMs": _int(f.get("overlapMs")),
            "crossoverMs": _int(f.get("crossoverMs")),
            "droppedMs": _int(f.get("droppedMs")),
            "trimTrailMs": _int(f.get("trimTrailMs")),
            "trimLeadMs": _int(f.get("trimLeadMs")),
            "nextWindowStartMs": None,
            "nextWindowEndMs": None,
            "nextWindowReason": None,
        }
        window = f.get("nextWindow")
        if window:
            m = re.match(r"^(-?\d+)\.\.(-?\d+|null)/(\w+)$", window)
            if m:
                data["nextWindowStartMs"] = int(m[1])
                data["nextWindowEndMs"] = _int(m[2])
                data["nextWindowReason"] = m[3]
        return Event("plan", line, data)
    if line.tag not in (None, KOTLIN_TAG):
        return None
    f = _fields(msg)
    if msg.startswith("start "):
        return Event(
            "start",
            line,
            {
                "kind": f.get("kind"),
                "origin": f.get("origin"),
                "overlapMs": _int(f.get("overlapMs")),
                "crossoverMs": _int(f.get("crossoverMs")),
                "leadFrames": _int(f.get("leadFrames")),
                "preRollFrames": _int(f.get("preRollFrames")),
                "rate": _int(f.get("rate")),
            },
        )
    if msg.startswith("crossover "):
        return Event(
            "crossover",
            line,
            {"heardMs": _int(f.get("heardMs")), "exitInFrames": _int(f.get("exitInFrames"))},
        )
    if msg.startswith("cancel "):
        return Event("cancel", line, {"reason": f.get("reason"), "armed": f.get("armed") == "true"})
    return None


def read_events(
    paths: list[pathlib.Path],
    default_year: int,
    pids: set[int] | None,
    since: dt.datetime | None,
    until: dt.datetime | None,
) -> tuple[list[Event], dict[str, int]]:
    """Events from every file, de-duplicated (the streamed capture and the
    end-of-block dump overlap) and in time order."""
    seen: set[tuple[Any, ...]] = set()
    events: list[Event] = []
    stats = {"lines": 0, "events": 0, "other_pid": 0, "outside_window": 0, "duplicates": 0}
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as handle:
            for number, raw in enumerate(handle, 1):
                stats["lines"] += 1
                line = parse_logcat_line(raw, default_year, path.name, number)
                event = parse_event(line)
                if event is None:
                    continue
                if pids and line.pid is not None and line.pid not in pids:
                    stats["other_pid"] += 1
                    continue
                if line.time is not None and (
                    (since and line.time < since) or (until and line.time > until)
                ):
                    stats["outside_window"] += 1
                    continue
                key = (line.time, line.pid, line.tag, line.message) if line.time else None
                if key is not None:
                    if key in seen:
                        stats["duplicates"] += 1
                        continue
                    seen.add(key)
                events.append(event)
    if all(e.line.time is not None for e in events):
        events.sort(key=lambda e: (e.line.time, e.line.source, e.line.number))
    stats["events"] = len(events)
    return events, stats


# --------------------------------------------------------------- transitions


@dataclass
class Transition:
    index: int
    start: Event | None = None
    plan: Event | None = None
    outcome: str = "unknown"  # crossed | cancelled | unknown | db-only
    crossover: Event | None = None
    cancel: Event | None = None
    ending: dict[str, Any] | None = None
    outgoing_session: dict[str, Any] | None = None
    incoming_session: dict[str, Any] | None = None
    checks: dict[str, dict[str, Any]] = field(default_factory=dict)

    @property
    def origin(self) -> str | None:
        if self.start:
            return self.start.data["origin"]
        if self.ending:
            return HANDOFF_KINDS.get(self.ending.get("ending_kind"))
        return None

    @property
    def kind(self) -> str | None:
        if self.start:
            return self.start.data["kind"]
        return self.ending.get("transition_kind") if self.ending else None

    @property
    def dropped_ms(self) -> int | None:
        if self.plan and self.plan.data["droppedMs"] is not None:
            return self.plan.data["droppedMs"]
        if self.ending:
            return self.ending.get("dropped_content_ms")
        return None

    @property
    def overlap_ms(self) -> int | None:
        return self.start.data["overlapMs"] if self.start else None

    @property
    def time(self) -> dt.datetime | None:
        for event in (self.crossover, self.cancel, self.start):
            if event and event.line.time:
                return event.line.time
        if self.ending and self.ending.get("crossover_at"):
            return parse_time(self.ending["crossover_at"])
        return None


def _same_plan(plan: Event, start: Event) -> bool:
    return all(plan.data[k] == start.data[k] for k in ("kind", "origin", "overlapMs", "crossoverMs"))


def build_transitions(events: list[Event]) -> tuple[list[Transition], list[Event]]:
    """Each Kotlin `start` with the latest matching Dart plan before it and
    the crossover or cancel that followed. Returns transitions and the
    crossover/cancel events that had no start."""
    transitions: list[Transition] = []
    orphans: list[Event] = []
    plans: list[Event] = []
    current: Transition | None = None
    for event in events:
        if event.type == "plan":
            if event.data["kind"] is not None:
                plans.append(event)
            continue
        if event.type == "start":
            if current is not None and current.outcome == "unknown":
                current.outcome = "superseded"
            current = Transition(index=len(transitions) + 1, start=event)
            current.plan = next((p for p in reversed(plans) if _same_plan(p, event)), None)
            transitions.append(current)
            continue
        if current is None or current.outcome != "unknown":
            # A plan cancelled before it was armed never logged a start.
            if not (event.type == "cancel" and event.data["armed"] is False):
                orphans.append(event)
            continue
        if event.type == "crossover":
            current.outcome, current.crossover = "crossed", event
        elif event.type == "cancel":
            current.outcome, current.cancel = "cancelled", event
    return transitions, orphans


# --------------------------------------------------------------- database


def parse_time(value: str | None) -> dt.datetime | None:
    if not value:
        return None
    text = value.strip().replace("Z", "+00:00")
    # Dart writes up to 6 fractional digits; Python accepts that.
    try:
        stamp = dt.datetime.fromisoformat(text)
    except ValueError:
        return None
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=dt.timezone.utc)
    return stamp.astimezone(dt.timezone.utc)


def _ms_between(a: dt.datetime, b: dt.datetime) -> int:
    return int(round((b - a).total_seconds() * 1000))


def match_endings(transitions: list[Transition], extract: dict[str, Any]) -> list[Transition]:
    """Attaches each handoff ending record (and the outgoing and incoming
    sessions) to the crossed transition it belongs to. Handoffs with no
    log transition are returned as db-only transitions."""
    sessions = sorted(extract.get("sessions", []), key=lambda s: s.get("started_at") or "")
    by_id = {s["id"]: s for s in sessions}
    endings = [e for e in extract.get("endings", []) if e.get("ending_kind") in HANDOFF_KINDS]
    endings.sort(key=lambda e: e.get("crossover_at") or "")
    crossed = [t for t in transitions if t.outcome == "crossed"]

    unmatched = list(endings)
    timed = all(t.crossover.line.time for t in crossed) and all(parse_time(e.get("crossover_at")) for e in endings)
    if timed:
        for t in crossed:
            best, best_gap = None, None
            for e in unmatched:
                gap = abs((parse_time(e["crossover_at"]) - t.crossover.line.time).total_seconds())
                if gap <= MATCH_TOLERANCE_S and (best_gap is None or gap < best_gap):
                    best, best_gap = e, gap
            if best is not None:
                t.ending = best
                unmatched.remove(best)
    elif len(crossed) == len(endings):
        for t, e in zip(crossed, endings):
            t.ending = e
        unmatched = []

    extra: list[Transition] = []
    for e in unmatched:
        extra.append(Transition(index=0, outcome="db-only", ending=e))
    everything = transitions + extra
    for t in everything:
        if t.ending is None:
            continue
        t.outgoing_session = by_id.get(t.ending["playback_session_id"])
        if t.outgoing_session is not None:
            at = sessions.index(t.outgoing_session)
            if at + 1 < len(sessions):
                t.incoming_session = sessions[at + 1]
    everything.sort(key=lambda t: t.time or dt.datetime.max.replace(tzinfo=dt.timezone.utc))
    for number, t in enumerate(everything, 1):
        t.index = number
    return everything


# --------------------------------------------------------------- checks


def _check(status: str, detail: str, **values: Any) -> dict[str, Any]:
    return {"status": status, "detail": detail, **values}


def check_drop(t: Transition, personality: str | None) -> dict[str, Any]:
    dropped = t.dropped_ms
    origin = t.origin
    if dropped is None:
        return _check(UNCHECKED, "dropped content not logged or recorded")
    if origin == "crossfade":
        ok = dropped == 0
        return _check(PASS if ok else FAIL, f"crossfade drops nothing (dropped {dropped} ms)", droppedMs=dropped, ceilingMs=0)
    if origin != "fusion":
        return _check(UNCHECKED, f"unknown origin {origin!r}")
    if personality not in PERSONALITIES:
        return _check(UNCHECKED, "Fusion personality of this block unknown (give --personality or block.json)", droppedMs=dropped)
    duration = t.outgoing_session.get("track_duration_ms") if t.outgoing_session else None
    ceiling = fusion_drop_ceiling_ms(personality, duration if duration else None)
    if ceiling is None:
        return _check(UNCHECKED, "outgoing song's duration unknown (no matching session row)", droppedMs=dropped)
    ok = dropped <= ceiling
    return _check(
        PASS if ok else FAIL,
        f"{personality}: dropped {dropped} ms, ceiling {ceiling} ms",
        droppedMs=dropped,
        ceilingMs=ceiling,
        durationMs=duration,
    )


def check_subtle_music(t: Transition, personality: str | None) -> dict[str, Any] | None:
    """Subtle preserves all audible music: droppedContent must be zero.
    Trimmed trailing silence (trimTrailMs) is trusted silence, not music,
    and is allowed (decision §8.1)."""
    if t.origin != "fusion" or personality != "subtle":
        return None
    dropped = t.dropped_ms
    if dropped is None:
        return _check(UNCHECKED, "dropped content unknown")
    trail = t.plan.data["trimTrailMs"] if t.plan else (t.ending or {}).get("trimmed_trailing_ms")
    return _check(
        PASS if dropped == 0 else FAIL,
        f"music dropped {dropped} ms; trusted trailing silence skipped {trail} ms (allowed)",
    )


def check_r13(t: Transition) -> dict[str, Any] | None:
    overlap = t.overlap_ms
    if overlap is None:
        return None
    durations = {
        "outgoing": t.outgoing_session.get("track_duration_ms") if t.outgoing_session else None,
        "incoming": t.incoming_session.get("track_duration_ms") if t.incoming_session else None,
    }
    problems, unknown = [], []
    for side, duration in durations.items():
        if not duration:
            unknown.append(side)
            continue
        if duration < SHORT_SONG_MS and overlap > 0:
            problems.append(f"{side} song shorter than 30 s overlapped")
        if overlap * 3 > duration:
            problems.append(f"overlap {overlap} ms above a third of the {side} song ({duration} ms)")
    if problems:
        return _check(FAIL, "; ".join(problems))
    if unknown:
        return _check(UNCHECKED, f"duration unknown for: {', '.join(unknown)}")
    return _check(PASS, f"overlap {overlap} ms within a third of both songs")


def check_crossover_timing(t: Transition) -> dict[str, Any] | None:
    if t.outcome != "crossed":
        return None
    heard = t.crossover.data["heardMs"]
    if heard is None or t.plan is None:
        return _check(UNCHECKED, "no plan line matched this start (or heardMs missing)")
    entry = t.plan.data["nextWindowStartMs"]
    if entry is None:
        entry = t.plan.data["trimLeadMs"] or 0
    planned = entry + t.start.data["crossoverMs"]
    error = heard - planned
    status = PASS if abs(error) <= CROSSOVER_PASS_MS else FAIL if abs(error) > CROSSOVER_FAIL_MS else REVIEW
    return _check(status, f"heard {heard} ms, planned {planned} ms, error {error:+d} ms", errorMs=error, plannedMs=planned, heardMs=heard)


def check_db_consistency(t: Transition) -> dict[str, Any] | None:
    if t.outcome == "crossed" and t.ending is None:
        return _check(UNCHECKED, "no handoff ending record matched this crossover")
    if t.ending is None:
        return None
    problems = []
    session = t.outgoing_session
    if session is None:
        problems.append("ending record's session not in the extract")
    elif session.get("end_reason") != "completed":
        problems.append(f"handoff session end_reason {session.get('end_reason')!r}, expected 'completed'")
    if not t.ending.get("crossover_at"):
        problems.append("handoff without crossover_at")
    if t.start is not None:
        if t.ending.get("transition_kind") != t.start.data["kind"]:
            problems.append(f"transition_kind {t.ending.get('transition_kind')!r} vs logged {t.start.data['kind']!r}")
        expected = HANDOFF_KINDS.get(t.ending.get("ending_kind"))
        if expected != t.start.data["origin"]:
            problems.append(f"ending_kind {t.ending.get('ending_kind')!r} vs logged origin {t.start.data['origin']!r}")
        if t.plan and t.plan.data["droppedMs"] is not None and t.ending.get("dropped_content_ms") != t.plan.data["droppedMs"]:
            problems.append(f"dropped_content_ms {t.ending.get('dropped_content_ms')} vs logged {t.plan.data['droppedMs']}")
    if problems:
        return _check(FAIL, "; ".join(problems))
    return _check(PASS, "ending record agrees with the log" if t.start else "ending record consistent (no log line)")


def check_transitions(transitions: list[Transition], personality: str | None) -> None:
    for t in transitions:
        if t.outcome in ("crossed", "db-only"):
            t.checks["drop_ceiling"] = check_drop(t, personality)
            subtle = check_subtle_music(t, personality)
            if subtle:
                t.checks["subtle_no_music_dropped"] = subtle
        elif t.dropped_ms is not None:
            # A plan that started but was cancelled still must have been legal.
            t.checks["drop_ceiling"] = check_drop(t, personality)
        for name, check in (
            ("r13_overlap", check_r13(t)),
            ("crossover_timing", check_crossover_timing(t)),
            ("db_consistency", check_db_consistency(t)),
        ):
            if check:
                t.checks[name] = check


def check_accounting(
    extract: dict[str, Any] | None,
    settings: str | None,
    since: dt.datetime | None = None,
) -> dict[str, dict[str, Any]]:
    if extract is None:
        return {"accounting": _check(UNCHECKED, "no database extract")}
    sessions = sorted(extract.get("sessions", []), key=lambda s: s.get("started_at") or "")
    endings = extract.get("endings", [])
    plays = extract.get("qualified_plays", [])
    by_id = {s["id"]: s for s in sessions}
    checks: dict[str, dict[str, Any]] = {}

    # R-1: no two sessions open together.
    overlaps = []
    for a, b in zip(sessions, sessions[1:]):
        end, start = parse_time(a.get("ended_at")), parse_time(b.get("started_at"))
        if end is None:
            overlaps.append(f"{a['id']} never ended but {b['id']} started")
        elif start is not None and _ms_between(start, end) > WALL_CLOCK_TOLERANCE_MS:
            overlaps.append(f"{a['id']} ended {_ms_between(start, end)} ms after {b['id']} started")
    checks["one_session_at_a_time"] = _check(FAIL if overlaps else PASS, "; ".join(overlaps) or f"{len(sessions)} sessions, none overlap")

    # R-3: credited time never above wall-clock time.
    # A session still open when the block stopped has credit but no end, so
    # neither its credit nor its time is part of the total-versus-span check.
    over, total_credit = [], 0
    for s in sessions:
        credited = s.get("listened_duration_ms") or 0
        start, end = parse_time(s.get("started_at")), parse_time(s.get("ended_at"))
        if end:
            total_credit += credited
        if start and end and credited > _ms_between(start, end) + WALL_CLOCK_TOLERANCE_MS:
            over.append(f"{s['id']} credited {credited} ms in {_ms_between(start, end)} ms")
    starts = [parse_time(s.get("started_at")) for s in sessions if s.get("started_at")]
    ends = [parse_time(s.get("ended_at")) for s in sessions if s.get("ended_at")]
    if starts and ends:
        span = _ms_between(min(starts), max(ends))
        if total_credit > span + WALL_CLOCK_TOLERANCE_MS:
            over.append(f"total credited {total_credit} ms above the {span} ms the sessions spanned")
    checks["credited_within_wall_clock"] = _check(FAIL if over else PASS, "; ".join(over) or f"total credited {total_credit} ms")

    # Ending record credited_ms is the session's listened time.
    mismatched = [
        f"{e['playback_session_id']}: credited_ms {e.get('credited_ms')} vs listened {by_id[e['playback_session_id']].get('listened_duration_ms')}"
        for e in endings
        if e["playback_session_id"] in by_id and e.get("credited_ms") != by_id[e["playback_session_id"]].get("listened_duration_ms")
    ]
    checks["ending_credit_matches_session"] = _check(FAIL if mismatched else PASS, "; ".join(mismatched) or f"{len(endings)} ending records agree")

    # R-4 / R-5: ending kinds and legacy end reasons agree.
    expected_reason = {
        "fusionHandoff": "completed",
        "crossfadeHandoff": "completed",
        "naturalCompletion": "completed",
        "userSkip": "skipped",
    }
    wrong = []
    for e in endings:
        s = by_id.get(e["playback_session_id"])
        want = expected_reason.get(e.get("ending_kind"))
        if s is not None and want and s.get("end_reason") != want:
            wrong.append(f"{s['id']}: {e['ending_kind']} recorded with end_reason {s.get('end_reason')!r}")
    checks["ending_kind_vs_end_reason"] = _check(FAIL if wrong else PASS, "; ".join(wrong) or "handoffs completed, user skips skipped")

    # Qualified plays: none without enough credited time, none duplicated.
    phantom, duplicate, missing, seen = [], [], [], {}
    for p in plays:
        sid = p.get("playback_session_id")
        seen[sid] = seen.get(sid, 0) + 1
        s = by_id.get(sid)
        if s is None:
            phantom.append(f"{p['id']}: its session {sid} is not in the block")
            continue
        if p.get("song_id") != s.get("song_id"):
            phantom.append(f"{p['id']}: song {p.get('song_id')} but session song {s.get('song_id')}")
        threshold = qualification_threshold_ms(s.get("track_duration_ms") or 0)
        if (s.get("listened_duration_ms") or 0) < threshold:
            phantom.append(f"{p['id']}: session credited {s.get('listened_duration_ms')} ms, threshold {threshold} ms")
    duplicate = [f"{sid}: {count} qualified plays" for sid, count in seen.items() if count > 1]
    for s in sessions:
        if not s.get("ended_at"):
            continue
        threshold = qualification_threshold_ms(s.get("track_duration_ms") or 0)
        if (s.get("listened_duration_ms") or 0) >= threshold and s["id"] not in seen:
            missing.append(f"{s['id']} credited {s.get('listened_duration_ms')} ms (threshold {threshold}) but no qualified play")
    checks["no_phantom_qualified_play"] = _check(FAIL if phantom else PASS, "; ".join(phantom) or f"{len(plays)} qualified plays, each backed by credited time")
    checks["no_duplicate_qualified_play"] = _check(FAIL if duplicate else PASS, "; ".join(duplicate) or "one per session at most")
    checks["no_missing_qualified_play"] = _check(REVIEW if missing else PASS, "; ".join(missing) or "every qualifying session has its qualified play")

    # Handoffs: never a qualified stream by reaching C alone (covered by
    # the phantom check), listed for the reader.
    handoffs = [e for e in endings if e.get("ending_kind") in HANDOFF_KINDS]
    checks["handoff_count"] = _check(PASS, f"{len(handoffs)} handoff ending records", count=len(handoffs))

    if settings == "off":
        # A session that began before the block played under the previous
        # block's settings; a skip inside this block rightly records how it ended.
        started = {s["id"]: parse_time(s.get("started_at")) for s in sessions}
        carried = [
            e for e in endings
            if since is not None and (started.get(e["playback_session_id"]) or since) < since
        ]
        own = [e for e in endings if e not in carried]
        detail = f"{len(own)} ending records while every transition setting was off (R-12 expects none)"
        if carried:
            detail += f"; {len(carried)} carried over from sessions started before the block"
        checks["no_endings_with_settings_off"] = _check(FAIL if own else PASS, detail)
    elif settings is None:
        checks["no_endings_with_settings_off"] = _check(UNCHECKED, "block settings unknown")
    return checks


def check_fixtures(extract: dict[str, Any] | None, manifest_path: pathlib.Path | None) -> dict[str, dict[str, Any]]:
    """Compares the app's analysis rows for imported fixture songs with the
    manifest's expectations (matched by song title)."""
    if manifest_path is None:
        return {}
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    rows = {r.get("song_title"): r for r in (extract or {}).get("audio_analysis", [])}
    checks: dict[str, dict[str, Any]] = {}
    for fixture in manifest["fixtures"]:
        name = f"fixture:{fixture['id']}"
        row = rows.get(fixture["title"])
        if row is None:
            checks[name] = _check(UNCHECKED, "not imported or not analysed (no analysis row with this title)")
            continue
        expected = fixture["expected_analysis"]
        tolerance = manifest["tolerances_ms"]
        problems = []
        for column, key in (("leading_silence_ms", "leading_silence_ms"), ("trailing_silence_ms", "trailing_silence_ms")):
            want, got = expected.get(key), row.get(column)
            if want is None:
                continue
            if got is None:
                problems.append(f"{column} missing")
            elif abs(got - want) > tolerance["silence_edge"]:
                problems.append(f"{column} {got} vs expected {want}")
        bpm = expected.get("tempo_bpm")
        if bpm and row.get("tempo_bpm") and abs(row["tempo_bpm"] - bpm) > manifest["tolerances_bpm"]:
            problems.append(f"tempo_bpm {row['tempo_bpm']} vs expected {bpm}")
        checks[name] = _check(FAIL if problems else PASS, "; ".join(problems) or "analysis agrees with the manifest")
    return checks


# --------------------------------------------------------------- report


def overall(statuses: list[str]) -> str:
    if FAIL in statuses:
        return FAIL
    if UNCHECKED in statuses:
        return "incomplete"
    if REVIEW in statuses:
        return REVIEW
    return PASS if statuses else "incomplete"


def _transition_row(t: Transition) -> dict[str, Any]:
    plan = t.plan.data if t.plan else {}
    start = t.start.data if t.start else {}
    lead_ms = None
    if start.get("leadFrames") is not None and start.get("rate"):
        lead_ms = round(start["leadFrames"] * 1000 / start["rate"])
    return {
        "index": t.index,
        "time": t.time.isoformat() if t.time else None,
        "outcome": t.outcome,
        "origin": t.origin,
        "kind": t.kind,
        "overlapMs": t.overlap_ms,
        "crossoverMs": start.get("crossoverMs"),
        "droppedMs": t.dropped_ms,
        "trimTrailMs": plan.get("trimTrailMs", (t.ending or {}).get("trimmed_trailing_ms")),
        "trimLeadMs": plan.get("trimLeadMs", (t.ending or {}).get("trimmed_leading_ms")),
        "leadMs": lead_ms,
        "preRollFrames": start.get("preRollFrames"),
        "heardMs": t.crossover.data["heardMs"] if t.crossover else None,
        "cancelReason": t.cancel.data["reason"] if t.cancel else None,
        "cancelArmed": t.cancel.data["armed"] if t.cancel else None,
        "outgoingSong": (t.outgoing_session or {}).get("song_title"),
        "outgoingDurationMs": (t.outgoing_session or {}).get("track_duration_ms"),
        "incomingSong": (t.incoming_session or {}).get("song_title"),
        "endingSessionId": (t.ending or {}).get("playback_session_id"),
        "checks": t.checks,
    }


def read_ratings(path: pathlib.Path) -> list[dict[str, str]]:
    if not path.is_file():
        return []
    with open(path, encoding="utf-8-sig", newline="") as handle:
        return [row for row in csv.DictReader(handle) if any((v or "").strip() for v in row.values())]


def analyse(
    log_paths: list[pathlib.Path],
    extract: dict[str, Any] | None,
    *,
    origin: str | None,
    personality: str | None,
    settings: str | None,
    since: dt.datetime | None = None,
    until: dt.datetime | None = None,
    pids: set[int] | None = None,
    fixtures_manifest: pathlib.Path | None = None,
    ratings: list[dict[str, str]] | None = None,
    block: dict[str, Any] | None = None,
) -> dict[str, Any]:
    default_year = (since or dt.datetime.now(dt.timezone.utc)).year
    events, stats = read_events(log_paths, default_year, pids, since, until)
    transitions, orphans = build_transitions(events)
    if extract is not None:
        transitions = match_endings(transitions, extract)
    check_transitions(transitions, personality)
    block_checks = check_accounting(extract, settings, since)
    block_checks.update(check_fixtures(extract, fixtures_manifest))

    if origin and settings in ("crossfade", "fusion"):
        wrong = [t.index for t in transitions if t.origin and t.origin != origin]
        block_checks["origin_matches_settings"] = _check(
            FAIL if wrong else PASS,
            f"transitions {wrong} have another origin than {origin}" if wrong else f"every transition is {origin}",
        )
    if settings == "off":
        started = [t.index for t in transitions if t.start is not None]
        block_checks["no_transitions_with_settings_off"] = _check(
            FAIL if started else PASS,
            f"{len(started)} transitions started with every setting off",
        )
    if orphans:
        block_checks["orphan_events"] = _check(REVIEW, f"{len(orphans)} crossover/cancel lines without a start (capture began mid-transition?)")
    if not log_paths:
        block_checks["log"] = _check(UNCHECKED, "no log given")

    cancels: dict[str, int] = {}
    for t in transitions:
        if t.cancel:
            reason = t.cancel.data["reason"] or "?"
            cancels[reason] = cancels.get(reason, 0) + 1
    if cancels.get("late") or cancels.get("notReady") or cancels.get("rejected"):
        block_checks["engine_cancellations"] = _check(
            REVIEW,
            "engine-side cancellations (late/notReady/rejected) mean the planned transition fell back to gapless: "
            + ", ".join(f"{k}={v}" for k, v in sorted(cancels.items())),
        )

    statuses = [c["status"] for t in transitions for c in t.checks.values()] + [c["status"] for c in block_checks.values()]
    return {
        "tool": "tool/device_qa_1_7/analyse_transitions.py",
        "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "block": block,
        "inputs": {
            "logs": [str(p) for p in log_paths],
            "db_extract": extract.get("_path") if extract else None,
            "origin": origin,
            "personality": personality,
            "settings": settings,
            "since": since.isoformat() if since else None,
            "until": until.isoformat() if until else None,
            "pids": sorted(pids) if pids else None,
        },
        "log_stats": stats,
        "verdict": overall(statuses),
        "counts": {
            "transitions": len(transitions),
            "crossed": sum(t.outcome == "crossed" for t in transitions),
            "cancelled": sum(t.outcome == "cancelled" for t in transitions),
            "db_only": sum(t.outcome == "db-only" for t in transitions),
            "cancel_reasons": cancels,
            "fail": statuses.count(FAIL),
            "review": statuses.count(REVIEW),
            "unchecked": statuses.count(UNCHECKED),
            "pass": statuses.count(PASS),
        },
        "transitions": [_transition_row(t) for t in transitions],
        "block_checks": block_checks,
        "owner_ratings": ratings or [],
    }


def _cell(value: Any) -> str:
    if value is None:
        return "–"
    return str(value).replace("|", "\\|")


def render_markdown(report: dict[str, Any]) -> str:
    lines = [
        "# Sonus 1.7 device QA: transition analysis",
        "",
        f"Verdict: **{report['verdict']}** (fail {report['counts']['fail']}, review {report['counts']['review']}, "
        f"unchecked {report['counts']['unchecked']}, pass {report['counts']['pass']}).",
        "",
        "A verdict of `incomplete` means at least one check lacked its data; it is not a pass.",
        "",
    ]
    block = report.get("block") or {}
    if block:
        lines += [f"Block: {block.get('block')} `{block.get('label')}`, settings `{report['inputs']['settings']}`, "
                  f"origin `{report['inputs']['origin']}`, personality `{report['inputs']['personality']}`.", ""]
    lines += [
        f"Window: {report['inputs']['since']} – {report['inputs']['until']}. "
        f"Log lines {report['log_stats']['lines']}, QA events {report['log_stats']['events']}.",
        "",
        "## Transitions",
        "",
        "| # | Time (UTC) | Outcome | Origin | Kind | Overlap ms | C ms | Dropped ms | Trim trail/lead ms | Outgoing song (duration ms) | Heard C ms | Cancel | Checks |",
        "|---|---|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for row in report["transitions"]:
        checks = "; ".join(f"{name}: **{c['status']}** ({c['detail']})" for name, c in row["checks"].items())
        lines.append(
            "| " + " | ".join(
                _cell(v)
                for v in (
                    row["index"],
                    row["time"],
                    row["outcome"],
                    row["origin"],
                    row["kind"],
                    row["overlapMs"],
                    row["crossoverMs"],
                    row["droppedMs"],
                    f"{_cell(row['trimTrailMs'])}/{_cell(row['trimLeadMs'])}",
                    f"{_cell(row['outgoingSong'])} ({_cell(row['outgoingDurationMs'])})",
                    row["heardMs"],
                    row["cancelReason"],
                    checks or "–",
                )
            ) + " |"
        )
    if not report["transitions"]:
        lines.append("| – | | no transitions | | | | | | | | | | |")
    lines += ["", "## Block checks", "", "| Check | Status | Detail |", "|---|---|---|"]
    for name, c in report["block_checks"].items():
        lines.append(f"| {name} | **{c['status']}** | {_cell(c['detail'])} |")
    if report["owner_ratings"]:
        lines += ["", "## Owner ratings (owner judgment, not automated)", ""]
        headers = list(report["owner_ratings"][0].keys())
        lines += ["| " + " | ".join(headers) + " |", "|" + "---|" * len(headers)]
        for row in report["owner_ratings"]:
            lines.append("| " + " | ".join(_cell(row.get(h)) for h in headers) + " |")
    lines += [
        "",
        "Crossover timing thresholds (pass ≤ "
        f"{CROSSOVER_PASS_MS} ms, fail > {CROSSOVER_FAIL_MS} ms) are provisional QA thresholds, not an approved specification.",
        "",
    ]
    return "\n".join(lines)


# --------------------------------------------------------------- CLI


def _load_block(block_dir: pathlib.Path) -> dict[str, Any]:
    path = block_dir / "block.json"
    if not path.is_file():
        raise SystemExit(f"{path} not found")
    return json.loads(path.read_text(encoding="utf-8-sig"))


def _new_dir(parent: pathlib.Path, prefix: str) -> pathlib.Path:
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d-%H%M%S")
    for n in range(100):
        path = parent / (f"{prefix}-{stamp}" + (f"-{n}" if n else ""))
        try:
            path.mkdir(parents=True)
            return path
        except FileExistsError:
            continue
    raise SystemExit("could not create a new report folder")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--block-dir", type=pathlib.Path, help="a block folder made by Invoke-QaEvidence.ps1")
    parser.add_argument("--log", type=pathlib.Path, action="append", default=[], help="logcat file (repeatable)")
    parser.add_argument("--db-extract", type=pathlib.Path, help="db-extract.json from extract_qa_db.py")
    parser.add_argument("--origin", choices=ORIGINS)
    parser.add_argument("--personality", choices=PERSONALITIES)
    parser.add_argument("--settings", choices=("off", "crossfade", "fusion", "skipSilence"))
    parser.add_argument("--since", help="UTC ISO time; earlier log lines are ignored")
    parser.add_argument("--until", help="UTC ISO time; later log lines are ignored")
    parser.add_argument("--pid", type=int, action="append", default=[], help="Sonus QA pid (repeatable)")
    parser.add_argument("--fixtures-manifest", type=pathlib.Path)
    parser.add_argument("--ratings", type=pathlib.Path, help="owner ratings CSV")
    parser.add_argument("--out", type=pathlib.Path, help="parent folder for the new report folder")
    args = parser.parse_args(argv)

    block = None
    logs = list(args.log)
    extract_path = args.db_extract
    origin, personality, settings = args.origin, args.personality, args.settings
    since, until = parse_time(args.since), parse_time(args.until)
    pids = set(args.pid)
    ratings_path = args.ratings
    out_parent = args.out
    if args.block_dir:
        block = _load_block(args.block_dir)
        cfg = block.get("settings") or {}
        origin = origin or cfg.get("origin")
        personality = personality or cfg.get("personality")
        settings = settings or cfg.get("mode")
        window = block.get("device_window") or {}
        since = since or parse_time(window.get("since_utc"))
        until = until or parse_time(window.get("until_utc"))
        pids |= set(block.get("qa_pids") or [])
        if not logs:
            logs = [args.block_dir / name for name in block.get("log_files", []) if (args.block_dir / name).is_file()]
        if extract_path is None and (args.block_dir / "db" / "db-extract.json").is_file():
            extract_path = args.block_dir / "db" / "db-extract.json"
        ratings_path = ratings_path or args.block_dir / "owner-ratings.csv"
        out_parent = out_parent or args.block_dir
    if not logs and extract_path is None:
        parser.error("give --block-dir, --log or --db-extract")

    extract = None
    if extract_path is not None:
        extract = json.loads(extract_path.read_text(encoding="utf-8-sig"))
        extract["_path"] = str(extract_path)
    report = analyse(
        logs,
        extract,
        origin=origin,
        personality=personality,
        settings=settings,
        since=since,
        until=until,
        pids=pids or None,
        fixtures_manifest=args.fixtures_manifest,
        ratings=read_ratings(ratings_path) if ratings_path else [],
        block=block,
    )
    out_dir = _new_dir(out_parent or pathlib.Path.cwd(), "analysis")
    (out_dir / "report.json").write_text(json.dumps(report, indent=2, default=str) + "\n", encoding="utf-8")
    (out_dir / "report.md").write_text(render_markdown(report), encoding="utf-8")
    print(f"verdict {report['verdict']}: {out_dir}")
    return 1 if report["verdict"] == FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
