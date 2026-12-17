"""Objective checks on a capture. Each returns findings with a verdict:

- ``pass`` / ``fail``: an objective threshold was met / exceeded;
- ``review``: measured, but a person (or more context) must decide;
- ``info``: measured, no threshold applies (e.g. silence that is in the source);
- ``skip``: the data needed is not in this capture.

Every threshold is a named constant below and is listed in
docs/sonus-1.7/SONUS_1_7_AUDIO_CAPTURE_QA.md. Nothing here judges whether a mix
is musically good; heuristics are labelled as such.
"""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
from scipy import signal

from . import dsp, limiter
from .capture import STATE_UNDERRUN, Capture

# ---- Thresholds ------------------------------------------------------------------

SILENCE_DB = -60.0  # 10 ms window RMS below this is silence
MUSIC_DB = -50.0  # ... above this is music (between: quiet, not judged)
DIGITAL_ZERO = 1e-6
WIN_MS = 10

GAP_PASS_MS = 1.0  # engine-added gap at a gapless boundary
GAP_REVIEW_MS = 5.0
BOUNDARY_WINDOW_S = 4.0  # how far around a boundary silence is measured

DROPOUT_MIN_MS = 1.0  # digital-zero run inside music
DROPOUT_CONTEXT_MS = 50

CLICK_RATIO = 10.0  # second-difference spike vs its local RMS
CLICK_MIN_ABS = 0.01
CLICK_LOCAL_MS = 5.0
BOUNDARY_CLICK_MS = 5.0  # a deck-input transient this close to a stream boundary needs review

CLIP_LEVEL = 0.9999
CLIP_RUN = 3
TRUE_PEAK_PASS_DBTP = -0.5  # the engine's limiter ceiling is -1 dBTP
TRUE_PEAK_FAIL_DBTP = 0.0

ENVELOPE_WIN_MS = 20
ENVELOPE_PASS = 0.03  # max |measured - planned| gain (linear, normalised)
ENVELOPE_REVIEW = 0.10
TIMING_PASS_MS = 25.0
TIMING_REVIEW_MS = 60.0
AUDIBLE_GAIN = 0.05

LOUDNESS_JUMP_LEVELING = (2.0, 4.0)  # LU: pass, review (volume leveling on)
LOUDNESS_JUMP_UNLEVELED_REVIEW = 6.0
OVERLAP_BUMP_LU = 3.0

STALL_REVIEW_MS = 80.0  # render-thread stall about the AudioTrack buffer
UNDERRUN_STARTUP_MS = 500.0  # ring empty right after a start/seek is start-up latency

BEAT_PASS_MS = 20.0
BEAT_REVIEW_MS = 50.0
VOCAL_OVERLAP_REVIEW_S = 2.0

TRUNCATION_TOLERANCE_MS = 50.0
NO_GAPLESS_TOLERANCE_MS = 60.0  # MP3 without LAME/Xing: decoder delay and padding are unknown

MUSIC_DROP_LIMITS = {  # Decision 7.2: non-silent outgoing audio omitted by a transition
    "subtle": lambda dur_s: 0.0,
    "balanced": lambda dur_s: min(5.0, 0.02 * dur_s),
    "bold": lambda dur_s: min(10.0, 0.05 * dur_s),
}

CURVES = {
    "linear": lambda t, a, b: a + (b - a) * t,
    "equalPower": lambda t, a, b: a * np.cos(t * np.pi / 2) + b * np.sin(t * np.pi / 2),
    "exponential": None,  # handled in curve_gain
}


@dataclass
class Finding:
    check: str
    verdict: str
    summary: str
    metrics: dict = field(default_factory=dict)
    heuristic: bool = False
    at_s: float | None = None

    def as_dict(self) -> dict:
        d = {"check": self.check, "verdict": self.verdict, "summary": self.summary, "metrics": self.metrics}
        if self.heuristic:
            d["heuristic"] = True
        if self.at_s is not None:
            d["atSeconds"] = round(self.at_s, 4)
        return d


def curve_gain(curve: str, t: np.ndarray, a: float, b: float) -> np.ndarray:
    """GainCurve.kt shapes, t in [0, 1]."""
    t = np.clip(t, 0.0, 1.0)
    if curve == "exponential":
        lo = 0.001
        fa, fb = max(a, lo), max(b, lo)
        g = fa * (fb / fa) ** t
        g = np.minimum(np.maximum(g, 0), max(fa, fb))
        return np.where(t >= 1.0, b, g)
    return CURVES.get(curve, CURVES["linear"])(t, a, b)


def _win(c: Capture) -> int:
    return c.fs * WIN_MS // 1000


def _sec(c: Capture, frame_index: int) -> float:
    return frame_index / c.fs


def _deck_at_output(c: Capture, deck: int) -> np.ndarray:
    """The deck's audio shifted to line up with the output (limiter delay)."""
    d = c.decks[deck]
    lat = c.mix_latency
    if lat <= 0:
        return d
    return np.concatenate((np.zeros((lat, 2), dtype=d.dtype), d[:-lat]))


# ---- Capture integrity ---------------------------------------------------------------


def check_capture_integrity(c: Capture) -> list[Finding]:
    drops = c.meta.get("drops", {}) or {}
    gaps = c.events_of("captureGap")
    dropped = int(drops.get("frames", 0) or 0)
    m = {"droppedFrames": dropped, "droppedBlocks": drops.get("blocks", 0), "captureGaps": len(gaps),
         "stopReason": c.meta.get("stopReason"), "seconds": round(c.frames / c.fs, 3)}
    if dropped or gaps:
        where = ", ".join(f"{_sec(c, c.index(g['busFrame'])):.3f}s" for g in gaps[:10])
        return [Finding("capture_integrity", "review",
                        f"The capture itself dropped {dropped} frames (zeros at {where}); exclude those regions.", m)]
    return [Finding("capture_integrity", "pass", "No capture drops: the file is every bus frame.", m)]


# ---- Deck and output underruns, stalls -------------------------------------------


def _starts(c: Capture) -> list[int]:
    """Bus frames where a deck (re)started taking audio: start-up silence there is latency, not a dropout."""
    return [int(e["busFrame"]) for e in c.events_of("deckRenderStart", "deckReadJump", "primaryRestart")]


def _played_between(c: Capture, deck, start: int, at: int) -> bool:
    """Whether [deck] delivered audio in a block that ended in [start, at]."""
    if deck is None or c.blocks is None:
        return False
    b = c.blocks
    got = b[:, 3 + 5 * int(deck) + 2]
    ended = b[:, 0] + b[:, 1]
    return bool(np.any((b[:, 0] >= start) & (ended <= at) & (got > 0)))


def check_underruns(c: Capture) -> list[Finding]:
    if c.blocks is None:
        return [Finding("deck_underruns", "skip", "No block records in this capture.")]
    findings = []
    startup_frames = int(UNDERRUN_STARTUP_MS * c.fs / 1000)
    starts = _starts(c)
    mid, startup = [], []
    for e in c.events_of("deckUnderrun"):
        f = int(e["busFrame"])
        # Before a deck's first audio after a (re)start, silence is waiting for
        # the decoder. Once that deck has played, running dry again is a dropout
        # (a stutter after a seek), however soon after the start.
        near_start = any(0 <= f - s <= startup_frames and not _played_between(c, e.get("deck"), s, f)
                         for s in starts)
        (startup if near_start else mid).append(e)
    m = {"midStreamEvents": len(mid), "midStreamFrames": int(sum(e.get("frames", 0) for e in mid)),
         "startupEvents": len(startup), "startupFrames": int(sum(e.get("frames", 0) for e in startup))}
    if mid:
        first = mid[0]
        findings.append(Finding("deck_underruns", "fail",
                                f"{len(mid)} deck ring underrun(s) inside playback ({m['midStreamFrames']} frames "
                                f"of silence inserted by the engine).", m, at_s=_sec(c, c.index(first["busFrame"]))))
    else:
        findings.append(Finding("deck_underruns", "pass", "No deck ring ran dry while playing.", m))
    if startup:
        findings.append(Finding("startup_latency", "info",
                                f"{len(startup)} start-up wait(s) after a start/seek ({m['startupFrames']} frames).", m))
    return findings


def check_output(c: Capture) -> list[Finding]:
    findings = []
    events = c.events_of("outputUnderrun")
    controls = [int(e["busFrame"]) for e in c.events_of("play", "pause", "seek", "load", "primaryRestart", "sinkFlush")]
    near = int(0.5 * c.fs)
    unexplained = [e for e in events if not any(abs(int(e["busFrame"]) - f) <= near for f in controls)]
    total = int(sum(int(e.get("delta", 0)) for e in events))
    m = {"outputUnderruns": total, "unexplained": len(unexplained),
         "atStart": c.meta.get("outputUnderrunsAtStart"), "atEnd": c.meta.get("outputUnderrunsAtEnd")}
    if "outputUnderrunsAtStart" not in c.meta:
        findings.append(Finding("output_underruns", "skip", "No AudioTrack underrun counts (offline capture).", m))
    elif unexplained:
        findings.append(Finding("output_underruns", "fail",
                                f"AudioTrack reported {total} underrun(s), {len(unexplained)} not at a play/seek.", m,
                                at_s=_sec(c, c.index(unexplained[0]["busFrame"]))))
    elif events:
        findings.append(Finding("output_underruns", "review", f"AudioTrack underrun(s) at play/seek: {total}.", m))
    else:
        findings.append(Finding("output_underruns", "pass", "AudioTrack reported no underrun.", m))

    if c.blocks is not None and len(c.blocks) > 1 and "outputUnderrunsAtStart" in c.meta:
        b = c.blocks
        dt_ms = np.diff(b[:, 2]) / 1e6
        dur_ms = b[:-1, 1] * 1000.0 / c.fs
        stall = dt_ms - dur_ms
        pauses = [int(e["busFrame"]) for e in c.events_of("pause", "sinkPause", "primaryRestart", "seek", "load")]
        bad = []
        for i in np.flatnonzero(stall > STALL_REVIEW_MS):
            f = int(b[i + 1, 0])
            if not any(abs(f - p) <= near for p in pauses):
                bad.append((f, float(stall[i])))
        sm = {"stallsOverThreshold": len(bad), "worstMs": round(max((s for _, s in bad), default=0.0), 1)}
        if bad and not events:
            # The AudioTrack's own counter says it never ran dry: the gaps are
            # the renderer waiting on a full buffer (blocking writes), not stalls.
            findings.append(Finding("render_stalls", "info",
                                    f"{len(bad)} render gap(s) > {STALL_REVIEW_MS:.0f} ms, but the AudioTrack "
                                    f"reported no underrun: buffered writes, not audible.", sm,
                                    at_s=_sec(c, c.index(bad[0][0]))))
        elif bad:
            findings.append(Finding("render_stalls", "review",
                                    f"{len(bad)} render stall(s) > {STALL_REVIEW_MS:.0f} ms while playing "
                                    f"(audible only if longer than the AudioTrack buffer).", sm,
                                    at_s=_sec(c, c.index(bad[0][0]))))
        else:
            findings.append(Finding("render_stalls", "pass", "The render thread kept pace while playing.", sm))
    return findings


# ---- Gapless boundaries --------------------------------------------------------------


def stream_boundaries(c: Capture) -> list[dict]:
    """Gapless stream changes: a sinkConfigure whose first frame was read right after the previous stream's last."""
    out = []
    for e in c.events_of("sinkConfigure"):
        deck = int(e.get("deck", 0))
        ring = e.get("ringIndex")
        if ring is None or deck >= len(c.decks):
            continue
        bus = c.ring_to_bus(deck, int(ring))
        if bus is None:
            continue
        runs = c.deck_active_runs(deck)
        inside = any(s < bus < e_ for s, e_ in runs)
        prev_contiguous = c.ring_to_bus(deck, int(ring) - 1) is not None
        if inside or prev_contiguous:
            out.append({"deck": deck, "busFrame": bus, "ringIndex": int(ring)})
    return out


def _silence_extent(levels: np.ndarray, centre: int, limit: int) -> tuple[int, int]:
    """Windows of silence just before and just after window [centre]."""
    before = 0
    i = centre - 1
    while i >= 0 and before < limit and levels[i] < SILENCE_DB:
        before += 1
        i -= 1
    after = 0
    i = centre
    while i < len(levels) and after < limit and levels[i] < SILENCE_DB:
        after += 1
        i += 1
    return before, after


def check_boundaries(c: Capture) -> list[Finding]:
    if not c.decks or c.blocks is None:
        return [Finding("gapless_boundary", "skip", "Needs deck channels and block records.")]
    bounds = stream_boundaries(c)
    if not bounds:
        return [Finding("gapless_boundary", "skip", "No gapless stream change in this capture.")]
    win = _win(c)
    out_db = dsp.window_rms_db(c.out, win)
    findings: list[Finding] = []
    jumps = c.events_of("deckReadJump")
    limit = int(BOUNDARY_WINDOW_S * 1000 / WIN_MS)
    # A stream change on the frame of a user's load or seek is that item change (its ring is
    # flushed on purpose), not a gapless boundary; automatic boundaries never carry one.
    user = [int(e["busFrame"]) for e in c.events_of("load", "seek")]
    user_changes = [b for b in bounds if any(abs(b["busFrame"] - u) <= USER_CHANGE_FRAMES for u in user)]
    bounds = [b for b in bounds if b not in user_changes]
    if user_changes:
        findings.append(Finding("gapless_boundary", "info",
                                f"{len(user_changes)} stream change(s) on a user's track change or seek: not gapless "
                                "boundaries.", {"userChanges": len(user_changes)}))
    for bnd in bounds:
        deck, bus = bnd["deck"], bnd["busFrame"]
        i = c.index(bus)
        deck_db = dsp.window_rms_db(_deck_at_output(c, deck), win)
        span = int(c.fs * 1.0)
        under = c.underrun_frames(deck, bus - span, bus + span)
        flushed = [j for j in jumps if int(j.get("deck", -1)) == deck and abs(int(j["busFrame"]) - bus) <= span]
        centre = (i + c.mix_latency) // win
        ob, oa = _silence_extent(out_db, centre, limit)
        db_, da = _silence_extent(deck_db, centre, limit)
        # Output silent where the deck's own audio was not: added by the engine (gain/flush/underrun).
        lo, hi = max(0, centre - limit), min(len(out_db), centre + limit)
        engine_windows = int(np.sum((out_db[lo:hi] < SILENCE_DB) & (deck_db[lo:hi] > MUSIC_DB)))
        engine_ms = under * 1000.0 / c.fs + engine_windows * WIN_MS
        m = {
            "deck": deck,
            "busFrame": bus,
            "engineAddedMs": round(engine_ms, 3),
            "underrunFrames": under,
            "outputSilentWhileDeckLoudMs": engine_windows * WIN_MS,
            "ringFlushesNearBoundary": len(flushed),
            "outputSilenceBeforeMs": ob * WIN_MS,
            "outputSilenceAfterMs": oa * WIN_MS,
            "sourceSilenceBeforeMs": db_ * WIN_MS,
            "sourceSilenceAfterMs": da * WIN_MS,
            "audibleSilenceTotalMs": (ob + oa) * WIN_MS,
        }
        at = _sec(c, i)
        source_ms = (db_ + da) * WIN_MS
        if flushed:
            verdict, text = "fail", "the deck's ring was flushed at a gapless boundary (audio dropped)"
        elif engine_ms > GAP_REVIEW_MS:
            verdict, text = "fail", f"the engine added {engine_ms:.1f} ms of silence"
        elif engine_ms > GAP_PASS_MS:
            verdict, text = "review", f"the engine may have added {engine_ms:.1f} ms"
        else:
            verdict, text = "pass", "the engine added no silence"
        findings.append(Finding("gapless_boundary", verdict,
                                f"Boundary at {at:.3f}s: {text}; silence heard there {(ob + oa) * WIN_MS} ms, "
                                f"of which {source_ms} ms is in the decoded source.", m, at_s=at))
    return findings


# ---- Dropouts and clicks ---------------------------------------------------------------


def check_dropouts(c: Capture) -> list[Finding]:
    x = c.out
    zero = np.all(np.abs(x) <= DIGITAL_ZERO, axis=1)
    min_len = int(DROPOUT_MIN_MS * c.fs / 1000)
    ctx = int(DROPOUT_CONTEXT_MS * c.fs / 1000)
    engine, source = [], []
    decks = [_deck_at_output(c, d) for d in range(len(c.decks))]
    flushes = [c.index(int(e["busFrame"])) for e in c.events_of("sinkFlush", "primaryRestart") if "busFrame" in e]
    for s, e in dsp.runs(zero):
        if e - s < min_len or s < ctx or e + ctx > len(x):
            continue
        before = dsp.db(np.sqrt(np.mean(x[s - ctx : s].astype(np.float64) ** 2)))
        after = dsp.db(np.sqrt(np.mean(x[e : e + ctx].astype(np.float64) ** 2)))
        if before < MUSIC_DB or after < MUSIC_DB:
            continue  # silence between quiet passages, not a dropout inside music
        # At a flush the limiter's lookahead (the latency the decks are shifted by) is dropped on
        # purpose: those deck frames were never meant to be heard.
        ds = s + c.mix_latency if any(abs(s - f) <= FLUSH_CUT_FRAMES for f in flushes) else s
        in_source = decks and all(np.all(np.abs(d[ds:e]) <= DIGITAL_ZERO) for d in decks)
        (source if in_source else engine).append((s, e))
    m = {"engineDropouts": len(engine), "sourceDropouts": len(source),
         "longestEngineMs": round(max(((e - s) * 1000 / c.fs for s, e in engine), default=0.0), 3)}
    if engine:
        verdict = "fail" if c.decks else "review"
        return [Finding("dropouts", verdict,
                        f"{len(engine)} digital-silence dropout(s) inside music not present in the decks' input.", m,
                        at_s=_sec(c, engine[0][0]))]
    if source:
        return [Finding("dropouts", "info", f"{len(source)} zero run(s) inside music that are in the source.", m)]
    return [Finding("dropouts", "pass", "No dropout inside music.", m)]


def click_candidates(x: np.ndarray, fs: int) -> np.ndarray:
    """Frames where the second difference spikes far above its local level (either channel)."""
    hits = []
    w = max(16, int(CLICK_LOCAL_MS * fs / 1000))
    for ch in range(x.shape[1]):
        v = x[:, ch].astype(np.float64)
        e = np.zeros_like(v)
        e[2:] = v[2:] - 2 * v[1:-1] + v[:-2]
        e2 = e * e
        local = (dsp.moving_sum(e2, w) - dsp.moving_sum(e2, 5)) / (w - 5)
        ratio = np.abs(e) / np.sqrt(local + 1e-18)
        hits.append(np.flatnonzero((ratio > CLICK_RATIO) & (np.abs(e) > CLICK_MIN_ABS)))
    if not hits:
        return np.zeros(0, dtype=np.int64)
    allh = np.unique(np.concatenate(hits))
    if allh.size == 0:
        return allh
    keep = [allh[0]]
    for h in allh[1:]:
        if h - keep[-1] > w:
            keep.append(h)
    return np.array(keep, dtype=np.int64)


def check_clicks(c: Capture) -> list[Finding]:
    cand = click_candidates(c.out, c.fs)
    deck_hits = [click_candidates(_deck_at_output(c, d), c.fs) for d in range(len(c.decks))]
    engine, source = [], []
    for f in cand:
        if any(h.size and np.min(np.abs(h - f)) <= 3 for h in deck_hits):
            source.append(int(f))
        else:
            engine.append(int(f))
    # The deck channels are after the ingest (trim, resample, splice): a discontinuity made there
    # shows in them too. One at a stream boundary needs the source comparison to be cleared.
    near = int(BOUNDARY_CLICK_MS * c.fs / 1000)
    bounds = [c.index(b["busFrame"]) + c.mix_latency for b in stream_boundaries(c)] if c.blocks is not None else []
    at_boundary = [f for f in source if any(abs(f - b) <= near for b in bounds)]
    # A pause or flush stops rendering mid-waveform: the capture (taken before the AudioTrack)
    # shows the deck's own audio ending in silence at that frame. What is heard there is the
    # AudioTrack's pause, after the capture point, and audio rendered just before a flush is
    # dropped unheard. Only a cut of the deck's own audio at a flush frame is cleared this way;
    # output audio that is in no deck (stale audio) still fails.
    cuts = [f for f in engine if _is_flush_cut(c, f)]
    engine = [f for f in engine if f not in cuts]
    m = {"engineClicks": len(engine), "sourceClicks": len(source), "sourceClicksAtStreamBoundaries": len(at_boundary),
         "engineAtSeconds": [round(f / c.fs, 4) for f in engine[:20]],
         "flushCuts": len(cuts), "flushCutAtSeconds": [round(f / c.fs, 4) for f in cuts[:20]]}
    if engine:
        verdict = "fail" if c.decks else "review"
        return [Finding("clicks", verdict,
                        f"{len(engine)} click/discontinuity transient(s) in the output not present in any deck input.",
                        m, at_s=engine[0] / c.fs)]
    if at_boundary:
        return [Finding("clicks", "review",
                        f"{len(at_boundary)} discontinuity(ies) at a gapless stream boundary, also in the deck input: "
                        "made by the source or by the ingest's splice; compare with --source.", m,
                        at_s=at_boundary[0] / c.fs)]
    if source or cuts:
        parts = []
        if source:
            parts.append(f"{len(source)} sharp transient(s), all in the deck input audio")
        if cuts:
            parts.append(f"{len(cuts)} cut(s) to silence at a pause/flush frame (heard through the AudioTrack's "
                         "pause, after the capture point)")
        return [Finding("clicks", "info", "; ".join(parts) + ".", m)]
    return [Finding("clicks", "pass", "No click or discontinuity.", m)]


FLUSH_CUT_FRAMES = 64  # how close to a pause/flush event a cut must be
USER_CHANGE_FRAMES = 1024  # a stream change this close to a load/seek is that change


def _is_flush_cut(c: Capture, f: int) -> bool:
    """The output ends in silence at a pause/flush frame, and what it cut was the deck's own audio."""
    if not c.decks:
        return False
    frames = [c.index(int(e["busFrame"])) for e in c.events_of("sinkFlush", "pause", "sinkPause") if "busFrame" in e]
    if not any(abs(f - x) <= FLUSH_CUT_FRAMES for x in frames):
        return False
    after = c.out[f + 1 : f + 1 + 256]
    if after.size == 0 or np.max(np.abs(after)) > 1e-6:
        return False
    lo = max(0, f - 32)
    before_out = c.out[lo : f + 1].astype(np.float64)
    decks = sum(_deck_at_output(c, d)[lo : f + 1].astype(np.float64) for d in range(len(c.decks)))
    # The cut audio was the decks' (up to the gains applied): compare shapes, not levels.
    num = float(np.sum(before_out * decks))
    den = float(np.sqrt(np.sum(before_out ** 2) * np.sum(decks ** 2))) + 1e-20
    return np.max(np.abs(before_out)) > 1e-4 and num / den > 0.9


# ---- Clipping and true peak ------------------------------------------------------------


def check_peaks(c: Capture, oversample: int = 4) -> list[Finding]:
    x = c.out
    over = np.abs(x) >= CLIP_LEVEL
    clip_runs = sum(1 for ch in range(x.shape[1]) for s, e in dsp.runs(over[:, ch]) if e - s >= CLIP_RUN)
    above_one = int(np.sum(np.abs(x) > 1.0))
    sample_peak = float(dsp.db(np.max(np.abs(x)))) if x.size else -200.0
    tp = dsp.true_peak_db(x, oversample) if x.size else -200.0
    m = {"samplePeakDbfs": round(sample_peak, 2), "truePeakDbtp": round(tp, 2), "oversample": oversample,
         "clippedRuns": clip_runs, "samplesAboveFullScale": above_one}
    if clip_runs or above_one or tp > TRUE_PEAK_FAIL_DBTP:
        return [Finding("clipping_true_peak", "fail",
                        f"Output clips or overs: true peak {tp:.2f} dBTP, {clip_runs} clipped run(s).", m)]
    if tp > TRUE_PEAK_PASS_DBTP:
        return [Finding("clipping_true_peak", "review", f"True peak {tp:.2f} dBTP is above the limiter's ceiling.", m)]
    return [Finding("clipping_true_peak", "pass", f"True peak {tp:.2f} dBTP; no clipping.", m)]


# ---- Transitions: envelope, timing, loudness bump, beats, vocals ------------------------


def _ls_gains(y: np.ndarray, a: np.ndarray, b: np.ndarray) -> tuple[float, float, float]:
    """Least-squares y ~ ga * a + gb * b (stereo stacked); returns ga, gb and relative residual."""
    yv, av, bv = y.reshape(-1).astype(np.float64), a.reshape(-1).astype(np.float64), b.reshape(-1).astype(np.float64)
    ea, eb = float(av @ av), float(bv @ bv)
    if ea < 1e-9 and eb < 1e-9:
        return float("nan"), float("nan"), float("nan")
    if eb < 1e-9:
        ga = float(yv @ av) / ea
        return ga, float("nan"), float(np.linalg.norm(yv - ga * av) / (np.linalg.norm(yv) + 1e-12))
    if ea < 1e-9:
        gb = float(yv @ bv) / eb
        return float("nan"), gb, float(np.linalg.norm(yv - gb * bv) / (np.linalg.norm(yv) + 1e-12))
    m = np.stack([av, bv], axis=1)
    sol, *_ = np.linalg.lstsq(m, yv, rcond=None)
    res = float(np.linalg.norm(yv - m @ sol) / (np.linalg.norm(yv) + 1e-12))
    return float(sol[0]), float(sol[1]), res


def transitions(c: Capture) -> list[dict]:
    return [e for e in c.events_of("transitionStart") if "startFrame" in e and "exitFrame" in e]


def measured_envelopes(c: Capture, t: dict) -> dict:
    out_deck, in_deck = int(t.get("outDeck", 0)), int(t.get("inDeck", 1))
    start, exit_ = int(t["startFrame"]), int(t["exitFrame"])
    w = c.fs * ENVELOPE_WIN_MS // 1000
    pad = int(0.5 * c.fs)
    lat = c.mix_latency
    da, dbk = c.decks[out_deck], c.decks[in_deck]
    centres, ga, gb, res, ha, hb, lim = [], [], [], [], [], [], []
    lo = max(0, c.index(start) - pad)
    hi = min(c.frames - lat - w, c.index(exit_) + pad)
    # The output is taken after the master limiter, the decks before it: when
    # the planned mix goes over the ceiling the limiter lowers both decks at
    # once. Model it from the planned mix so that is not read as a fade error.
    lim_gain = None
    if c.meta.get("limiterEnabled") and hi > lo:
        span = np.arange(lo, hi + w)
        planned = (_planned_gain(c, t, span, incoming=False)[:, None] * da[lo : hi + w]
                   + _planned_gain(c, t, span, incoming=True)[:, None] * dbk[lo : hi + w])
        lim_gain = limiter.gain_curve(planned, c.fs)
    for s in range(lo, hi, w):
        a, b = da[s : s + w], dbk[s : s + w]
        y = c.out[s + lat : s + lat + w]
        la = dsp.db(np.sqrt(np.mean(a.astype(np.float64) ** 2) + 1e-20))
        lb = dsp.db(np.sqrt(np.mean(b.astype(np.float64) ** 2) + 1e-20))
        lg = lim_gain[s - lo : s - lo + w, None] if lim_gain is not None else 1.0
        a_use = a * lg if la > MUSIC_DB else np.zeros_like(a)
        b_use = b * lg if lb > MUSIC_DB else np.zeros_like(b)
        x, z, r = _ls_gains(y, a_use, b_use)
        lim.append(float(np.min(lg)) if lim_gain is not None else 1.0)
        centres.append(s + w // 2)
        ha.append(la > MUSIC_DB)
        hb.append(lb > MUSIC_DB)
        ga.append(x)
        gb.append(z)
        res.append(r)
    return {"centres": np.array(centres), "out": np.array(ga), "in": np.array(gb), "residual": np.array(res), "w": w,
            "limiterGain": np.array(lim),
            # Windows where each deck's own input has music: only there can its gain be seen.
            "outHasMusic": np.array(ha, dtype=bool), "inHasMusic": np.array(hb, dtype=bool)}


def _planned_gain(c: Capture, t: dict, frames: np.ndarray, incoming: bool) -> np.ndarray:
    """The planned fade gain of one deck at each capture frame index."""
    start, exit_ = c.index(int(t["startFrame"])), c.index(int(t["exitFrame"]))
    length = max(1, exit_ - start)
    curve = t.get("inCurve" if incoming else "outCurve", "linear")
    a, b = (0.0, 1.0) if incoming else (1.0, 0.0)
    g = curve_gain(curve, (frames - start) / length, a, b)
    return np.where(frames < start, 0.0, g) if incoming else np.where(frames >= exit_, 0.0, g)


def _expected(c: Capture, t: dict, centres: np.ndarray, w: int, incoming: bool) -> np.ndarray:
    start, exit_ = c.index(int(t["startFrame"])), c.index(int(t["exitFrame"]))
    length = max(1, exit_ - start)
    curve = t.get("inCurve" if incoming else "outCurve", "linear")
    a, b = (0.0, 1.0) if incoming else (1.0, 0.0)
    frames = centres[:, None] - w // 2 + np.arange(w)[None, :]
    g = curve_gain(curve, (frames - start) / length, a, b)
    if incoming:
        g = np.where(frames < start, 0.0, g)
    else:
        g = np.where(frames >= exit_, 0.0, g)
    return g.mean(axis=1)


def check_envelopes(c: Capture) -> list[Finding]:
    ts = transitions(c)
    if not ts:
        return [Finding("transition_envelope", "skip", "No transition in this capture.")]
    if len(c.decks) < 2:
        return [Finding("transition_envelope", "skip", "Needs both deck channels.")]
    findings = []
    for t in ts:
        env = measured_envelopes(c, t)
        centres, w = env["centres"], env["w"]
        if centres.size == 0:
            findings.append(Finding("transition_envelope", "skip", "Transition outside the capture."))
            continue
        exp_out = _expected(c, t, centres, w, incoming=False)
        exp_in = _expected(c, t, centres, w, incoming=True)
        start_i, exit_i = c.index(int(t["startFrame"])), c.index(int(t["exitFrame"]))
        before = (centres < start_i) & np.isfinite(env["out"])
        after = (centres > exit_i) & np.isfinite(env["in"])
        ref_out = float(np.nanmedian(env["out"][before])) if before.any() else 1.0
        ref_in = float(np.nanmedian(env["in"][after])) if after.any() else 1.0
        if not (ref_out > 1e-3):
            ref_out = 1.0
        if not (ref_in > 1e-3):
            ref_in = 1.0
        mo, mi = env["out"] / ref_out, env["in"] / ref_in
        err_out = np.abs(mo - exp_out)[np.isfinite(mo)]
        err_in = np.abs(mi - exp_in)[np.isfinite(mi)]
        worst = float(max(err_out.max(initial=0.0), err_in.max(initial=0.0)))

        # Timing is compared only where the deck's own input has music: silence
        # inside a song (its fade-out tail, a quiet intro) hides its gain, and is
        # not an engine timing error. The exact deck start/stop frames below
        # check the edges independently.
        def first_audible(series: np.ndarray, has_music: np.ndarray) -> float | None:
            idx = np.flatnonzero((np.nan_to_num(series) > AUDIBLE_GAIN) & has_music)
            return float(centres[idx[0]]) if idx.size else None

        def last_audible(series: np.ndarray, has_music: np.ndarray) -> float | None:
            idx = np.flatnonzero((np.nan_to_num(series) > AUDIBLE_GAIN) & has_music)
            return float(centres[idx[-1]]) if idx.size else None

        dt_in = _diff_ms(c, first_audible(mi, env["inHasMusic"]), first_audible(exp_in, env["inHasMusic"]))
        dt_out = _diff_ms(c, last_audible(mo, env["outHasMusic"]), last_audible(exp_out, env["outHasMusic"]))
        timing = max(abs(dt_in or 0.0), abs(dt_out or 0.0))
        resid = float(np.nanmedian(env["residual"])) if np.isfinite(env["residual"]).any() else float("nan")
        exact_start = _deck_start_error(c, int(t.get("inDeck", 1)), int(t["startFrame"]))
        exact_stop = _deck_stop_error(c, int(t.get("outDeck", 0)), int(t["exitFrame"]))
        m = {
            "kind": t.get("planKind"), "origin": t.get("origin"), "outCurve": t.get("outCurve"), "inCurve": t.get("inCurve"),
            "overlapMs": t.get("overlapMs"), "maxGainError": round(worst, 4),
            "incomingStartErrorMs": dt_in, "outgoingEndErrorMs": dt_out,
            "incomingDeckStartErrorFrames": exact_start, "outgoingDeckStopErrorFrames": exact_stop,
            "outgoingReferenceGain": round(ref_out, 4), "incomingReferenceGain": round(ref_in, 4),
            "modelResidual": None if resid != resid else round(resid, 4),
            "limiterMinGain": round(float(env["limiterGain"].min(initial=1.0)), 4),
        }
        at = _sec(c, start_i)
        if worst > ENVELOPE_REVIEW or timing > TIMING_REVIEW_MS:
            verdict = "fail"
        elif worst > ENVELOPE_PASS or timing > TIMING_PASS_MS:
            verdict = "review"
        else:
            verdict = "pass"
        note = " (model residual high: EQ or limiter active; gains approximate)" if resid == resid and resid > 0.2 else ""
        lim_db = -20 * np.log10(max(m["limiterMinGain"], 1e-6))
        if lim_db >= 0.1:
            note += f"; limiter lowered the mix by up to {lim_db:.1f} dB, modelled"
        findings.append(Finding("transition_envelope", verdict,
                                f"{t.get('origin')}/{t.get('planKind')} at {at:.3f}s: gain error {worst:.3f}, "
                                f"timing error {timing:.1f} ms{note}.", m, at_s=at))
        findings.extend(_overlap_loudness(c, t))
        findings.extend(_beat_alignment(c, t))
        findings.extend(_vocal_overlap(c, t, exp_out, exp_in, centres))
    return findings


def _diff_ms(c: Capture, a: float | None, b: float | None) -> float | None:
    if a is None or b is None:
        return None
    return round((a - b) * 1000.0 / c.fs, 2)


def _deck_start_error(c: Capture, deck: int, planned: int) -> int | None:
    for e in c.events_of("deckRenderStart"):
        if int(e.get("deck", -1)) == deck and int(e["busFrame"]) >= planned - c.fs:
            return int(e["busFrame"]) - planned
    return None


def _deck_stop_error(c: Capture, deck: int, planned: int) -> int | None:
    rows = c.deck_rows(deck)
    if len(rows) == 0:
        return None
    ends = rows[:, 0] + rows[:, 1]
    near = ends[(ends > planned - c.fs) & (ends <= planned + c.fs)]
    if near.size == 0:
        return None
    return int(near.max()) - planned


def _overlap_loudness(c: Capture, t: dict) -> list[Finding]:
    s, e = c.index(int(t["startFrame"])), c.index(int(t["exitFrame"]))
    ctx = 3 * c.fs
    if s - ctx < 0 or e + ctx > c.frames:
        return []
    mom, times = dsp.loudness_series(c.out[s - ctx : e + ctx], c.fs, 0.4, 0.1)
    if mom.size == 0:
        return []
    t0 = ctx / c.fs
    t1 = t0 + (e - s) / c.fs
    inside = mom[(times >= t0) & (times <= t1)]
    outside = mom[((times < t0) | (times > t1)) & (mom > -70)]
    if inside.size == 0 or outside.size == 0:
        return []
    bump = float(inside.max() - np.percentile(outside, 95))
    m = {"overlapMaxMomentaryLufs": round(float(inside.max()), 2), "contextP95Lufs": round(float(np.percentile(outside, 95)), 2),
         "bumpLu": round(bump, 2)}
    verdict = "review" if bump > OVERLAP_BUMP_LU else "pass"
    return [Finding("overlap_loudness", verdict,
                    f"Overlap loudness {'+' if bump >= 0 else ''}{bump:.1f} LU against the songs around it.", m,
                    at_s=_sec(c, s))]


def _beat_alignment(c: Capture, t: dict) -> list[Finding]:
    out_deck, in_deck = int(t.get("outDeck", 0)), int(t.get("inDeck", 1))
    s, e = c.index(int(t["startFrame"])), c.index(int(t["exitFrame"]))
    if e - s < 2 * c.fs:
        return []
    hop = 256
    oa = dsp.onset_envelope(c.decks[out_deck][s:e], c.fs, hop)
    ob = dsp.onset_envelope(c.decks[in_deck][s:e], c.fs, hop)
    n = min(len(oa), len(ob))
    if n < 32 or np.std(oa[:n]) < 1e-9 or np.std(ob[:n]) < 1e-9:
        return [Finding("beat_alignment", "skip", "No clear onsets in the overlap.", heuristic=True)]
    max_lag = int(0.3 * c.fs / hop)
    lag, score = dsp.xcorr_lag(oa[:n], ob[:n], max_lag)
    lag_ms = lag * hop * 1000.0 / c.fs
    period_ms = _beat_period_ms(oa[:n] + ob[:n], c.fs, hop)
    offset = lag_ms
    if period_ms:
        offset = ((lag_ms + period_ms / 2) % period_ms) - period_ms / 2
    m = {"onsetLagMs": round(lag_ms, 1), "beatPeriodMs": period_ms and round(period_ms, 1),
         "phaseOffsetMs": round(offset, 1), "onsetCorrelation": round(score, 3), "kind": t.get("planKind")}
    if t.get("planKind") != "blend":
        return [Finding("beat_alignment", "info", f"Fade (not beat-matched): onset offset {offset:.0f} ms.", m,
                        heuristic=True, at_s=_sec(c, s))]
    if score < 0.2:
        return [Finding("beat_alignment", "review", "Onsets too weakly correlated to estimate alignment.", m,
                        heuristic=True, at_s=_sec(c, s))]
    verdict = "pass" if abs(offset) <= BEAT_PASS_MS else "review"
    return [Finding("beat_alignment", verdict, f"Blend beats offset by {offset:.0f} ms (onset estimate).", m,
                    heuristic=True, at_s=_sec(c, s))]


def _beat_period_ms(env: np.ndarray, fs: int, hop: int) -> float | None:
    e = env - env.mean()
    ac = np.correlate(e, e, mode="full")[len(e) - 1 :]
    lo, hi = int(0.3 * fs / hop), int(1.0 * fs / hop)
    if hi >= len(ac) or lo >= hi:
        return None
    i = lo + int(np.argmax(ac[lo:hi]))
    return i * hop * 1000.0 / fs


def vocal_like(x: np.ndarray, fs: int, n_fft: int = 2048, hop: int = 1024) -> tuple[np.ndarray, np.ndarray]:
    """Heuristic per-frame "voice-like" flag (energy concentrated 250-4000 Hz, harmonic, not flat) and level dB."""
    m = dsp.mono(x).astype(np.float64)
    if len(m) < n_fft:
        return np.zeros(0, dtype=bool), np.zeros(0)
    f, _, z = signal.stft(m, fs, nperseg=n_fft, noverlap=n_fft - hop, boundary=None, padded=False)
    p = np.abs(z) ** 2 + 1e-20
    band = (f >= 250) & (f <= 4000)
    frac = p[band].sum(axis=0) / p.sum(axis=0)
    flat = np.exp(np.mean(np.log(p[band]), axis=0)) / np.mean(p[band], axis=0)
    starts = np.arange(p.shape[1]) * hop
    c2 = np.concatenate(([0.0], np.cumsum(m * m)))
    level = 10 * np.log10((c2[starts + n_fft] - c2[starts]) / n_fft + 1e-20)  # frame RMS, dBFS
    return (frac > 0.6) & (flat < 0.05) & (level > -45), level


def _vocal_overlap(c: Capture, t: dict, exp_out: np.ndarray, exp_in: np.ndarray, centres: np.ndarray) -> list[Finding]:
    out_deck, in_deck = int(t.get("outDeck", 0)), int(t.get("inDeck", 1))
    s, e = c.index(int(t["startFrame"])), c.index(int(t["exitFrame"]))
    if e - s < c.fs:
        return []
    hop = 1024
    va, la = vocal_like(c.decks[out_deck][s:e], c.fs, hop=hop)
    vb, lb = vocal_like(c.decks[in_deck][s:e], c.fs, hop=hop)
    n = min(len(va), len(vb))
    if n == 0:
        return []
    frame_pos = s + np.arange(n) * hop + 1024
    g_out = np.interp(frame_pos, centres, exp_out)
    g_in = np.interp(frame_pos, centres, exp_in)
    la_g = la[:n] + 20 * np.log10(np.maximum(g_out, 1e-6))
    lb_g = lb[:n] + 20 * np.log10(np.maximum(g_in, 1e-6))
    both = va[:n] & vb[:n] & (np.abs(la_g - lb_g) < 10) & (la_g > -45) & (lb_g > -45)
    seconds = float(both.sum() * hop / c.fs)
    m = {"simultaneousVoiceLikeSeconds": round(seconds, 2)}
    verdict = "review" if seconds > VOCAL_OVERLAP_REVIEW_S else "pass"
    return [Finding("vocal_overlap", verdict,
                    f"Voice-like material on both decks at similar level for {seconds:.1f} s (heuristic; listen).",
                    m, heuristic=True, at_s=_sec(c, s))]


# ---- Loudness across boundaries ---------------------------------------------------------


def check_loudness_jumps(c: Capture, leveling: bool | None) -> list[Finding]:
    points = [(b["busFrame"], "gapless") for b in stream_boundaries(c)] if c.blocks is not None else []
    points += [(int(t["exitFrame"]), "transition") for t in transitions(c)]
    if not points:
        return [Finding("loudness_jump", "skip", "No item boundary in this capture.")]
    findings = []
    span = 5 * c.fs
    for bus, kind in points:
        i = c.index(bus)
        if kind == "transition":
            t = next(t for t in transitions(c) if int(t["exitFrame"]) == bus)
            pre_end = c.index(int(t["startFrame"]))
        else:
            pre_end = i
        before = c.out[max(0, pre_end - span) : pre_end]
        after = c.out[i : i + span]
        lb, la = dsp.integrated_loudness(before, c.fs), dsp.integrated_loudness(after, c.fs)
        m = {"beforeLufs": None if lb != lb else round(lb, 2), "afterLufs": None if la != la else round(la, 2),
             "kind": kind, "leveling": leveling}
        at = _sec(c, i)
        if lb != lb or la != la:
            findings.append(Finding("loudness_jump", "skip", f"Not enough audio around {at:.3f}s.", m, at_s=at))
            continue
        jump = la - lb
        m["jumpLu"] = round(jump, 2)
        if leveling:
            p, r = LOUDNESS_JUMP_LEVELING
            verdict = "pass" if abs(jump) <= p else "review" if abs(jump) <= r else "fail"
        else:
            verdict = "review" if abs(jump) > LOUDNESS_JUMP_UNLEVELED_REVIEW else "info"
        findings.append(Finding("loudness_jump", verdict,
                                f"Loudness {lb:.1f} -> {la:.1f} LUFS ({jump:+.1f} LU) at {at:.3f}s.", m, at_s=at))
    return findings


# ---- Comparison with the source files ---------------------------------------------------


def item_segments(c: Capture, min_seconds: float = 0.25) -> list[dict]:
    """What each deck played, split at stream changes and ring jumps, in bus order."""
    segs = []
    splits_by_deck: dict[int, set[int]] = {}
    for b in stream_boundaries(c):
        splits_by_deck.setdefault(b["deck"], set()).add(b["busFrame"])
    for j in c.events_of("deckReadJump"):
        splits_by_deck.setdefault(int(j.get("deck", 0)), set()).add(int(j["busFrame"]))
    for d in range(len(c.decks)):
        for s, e in c.deck_active_runs(d):
            cuts = sorted(x for x in splits_by_deck.get(d, set()) if s < x < e)
            edges = [s] + cuts + [e]
            for a, b in zip(edges[:-1], edges[1:]):
                if b - a >= min_seconds * c.fs:
                    segs.append({"deck": d, "start": a, "end": b})
    return sorted(segs, key=lambda x: x["start"])


def compare_with_source(c: Capture, seg: dict, source: np.ndarray, gapless_metadata: bool,
                        personality: str | None, is_outgoing_of_transition: bool) -> list[Finding]:
    """Aligns what a deck played with the decoded source; measures head skip and tail drop (music only)."""
    win = _win(c)
    deck = c.decks[seg["deck"]][c.index(seg["start"]) : c.index(seg["end"])]
    played = len(deck)
    src_db = dsp.window_rms_db(source, win)
    loud = np.flatnonzero(src_db > MUSIC_DB)
    # Excerpt: 2 s of the played audio from its first music.
    deck_db = dsp.window_rms_db(deck, win)
    dl = np.flatnonzero(deck_db > MUSIC_DB)
    if loud.size == 0 or dl.size == 0:
        return [Finding("source_alignment", "skip", "No music to align.")]
    ex_start = int(dl[0] * win)
    ex = dsp.mono(deck[ex_start : ex_start + 2 * c.fs])
    off, score = dsp.find_excerpt(dsp.mono(source), ex)
    head = off - ex_start  # source frame at the deck segment's first frame
    tail_start = head + played  # first source frame not played
    tol = (NO_GAPLESS_TOLERANCE_MS if not gapless_metadata else TRUNCATION_TOLERANCE_MS) / 1000.0
    music_before = float(np.sum(src_db[: max(0, head) // win] > MUSIC_DB) * WIN_MS / 1000)
    music_after = float(np.sum(src_db[max(0, tail_start) // win :] > MUSIC_DB) * WIN_MS / 1000)
    dur = len(source) / c.fs
    m = {"alignmentScore": round(score, 3), "sourceStartFrame": int(head), "sourceEndFrame": int(tail_start),
         "sourceFrames": len(source), "headSkippedMusicS": round(music_before, 3),
         "tailDroppedMusicS": round(music_after, 3), "gaplessMetadata": gapless_metadata,
         "toleranceS": tol, "personality": personality}
    at = _sec(c, c.index(seg["start"]))
    findings = []
    if score < 0.8:
        return [Finding("source_alignment", "review", f"Could not align the item at {at:.3f}s with its source "
                                                      f"(score {score:.2f}).", m, at_s=at)]
    findings.append(Finding("source_alignment", "pass", f"Item at {at:.3f}s matches its source (score {score:.2f}).",
                            m, at_s=at))
    if music_before > tol:
        findings.append(Finding("start_truncation", "fail" if not is_outgoing_of_transition else "review",
                                f"{music_before:.3f} s of music at the song's start was not played.", m, at_s=at))
    else:
        findings.append(Finding("start_truncation", "pass", "The song's start was played.", m, at_s=at))
    if is_outgoing_of_transition and personality:
        limit = MUSIC_DROP_LIMITS[personality](dur)
        verdict = "pass" if music_after <= limit + tol else "fail"
        findings.append(Finding("music_drop", verdict,
                                f"{music_after:.2f} s of music after the exit (limit {personality}: {limit:.2f} s).",
                                {**m, "limitS": round(limit, 3)}, at_s=at))
    elif is_outgoing_of_transition:
        findings.append(Finding("music_drop", "info", f"{music_after:.2f} s of music after the exit "
                                                      f"(give --personality to judge).", m, at_s=at))
    elif seg["end"] < c.bus_start + c.frames - c.fs // 10:
        verdict = "pass" if music_after <= tol else "fail"
        findings.append(Finding("end_truncation", verdict,
                                f"{music_after:.3f} s of music at the song's end was not played.", m, at_s=at))
    return findings


def run_all(c: Capture, leveling: bool | None = None, oversample: int = 4) -> list[Finding]:
    findings: list[Finding] = []
    findings += check_capture_integrity(c)
    findings += check_underruns(c)
    findings += check_output(c)
    findings += check_boundaries(c)
    findings += check_dropouts(c)
    findings += check_clicks(c)
    findings += check_peaks(c, oversample)
    findings += check_envelopes(c)
    findings += check_loudness_jumps(c, leveling)
    return findings
