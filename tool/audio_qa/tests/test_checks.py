"""Synthetic fixtures for every detector: each must fire on its defect and stay quiet without it.

Run: <research venv>\\Scripts\\python.exe -m unittest discover -s tool/audio_qa/tests -v
No recorded audio is used anywhere.
"""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from sonus_audio_qa import checks, dsp, limiter  # noqa: E402
from sonus_audio_qa.capture import Capture, load_capture  # noqa: E402
from sonus_audio_qa.source import decode  # noqa: E402

FS = 48_000
BLOCK = 1024
RNG = np.random.default_rng(7)


def sine(seconds: float, freq: float = 440.0, amp: float = 0.5, phase: float = 0.0, start: float = 0.0) -> np.ndarray:
    t = start + np.arange(int(seconds * FS)) / FS
    v = amp * np.sin(2 * np.pi * freq * t + phase)
    return np.stack([v, v], axis=1).astype(np.float32)


def noise(seconds: float, amp: float = 0.2, seed: int = 1) -> np.ndarray:
    r = np.random.default_rng(seed)
    return (r.uniform(-amp, amp, size=(int(seconds * FS), 2))).astype(np.float32)


def blocks_for(n: int, specs: list[dict], deck_count: int = 2) -> np.ndarray:
    """Block records: spec = {deck, start, end, missing: {block indices with no data}, ring: base index}."""
    rows = []
    cursors = {s["deck"]: s.get("ring", 0) for s in specs}
    for b, first in enumerate(range(0, n, BLOCK)):
        frames = min(BLOCK, n - first)
        row = [first, frames, first * 1_000_000_000 // FS]
        for d in range(deck_count):
            spec = next((s for s in specs if s["deck"] == d and s["start"] < first + frames and s["end"] > first), None)
            if spec is None:
                row += [0, 0, 0, -1, 0]
                continue
            off = max(spec["start"] - first, 0)
            count = min(spec["end"], first + frames) - (first + off)
            got = 0 if b in spec.get("missing", set()) else count
            row += [off, count, got, cursors[d], 2 if got < count else 1]
            cursors[d] += got
        rows.append(row)
    return np.array(rows, dtype=np.int64)


def capture(out, decks, events=(), blocks=None, meta=None) -> Capture:
    return Capture(fs=FS, out=np.asarray(out, dtype=np.float32), decks=[np.asarray(d, dtype=np.float32) for d in decks],
                   meta=dict(meta or {}), events=list(events), blocks=blocks, name="synthetic")


def verdicts(findings, check):
    return [f.verdict for f in findings if f.check == check]


class GapTests(unittest.TestCase):
    def _gapless(self, inject_gap: bool, source_silence_s: float = 0.0):
        a = sine(2.0, 300)
        silence = np.zeros((int(source_silence_s * FS), 2), dtype=np.float32)
        b = sine(2.0, 300, start=2.0)
        deck = np.concatenate([a, silence, b])
        n = len(deck)
        boundary = len(a) + len(silence)
        boundary -= boundary % BLOCK  # keep the fixture block-aligned
        missing = set()
        out = deck.copy()
        if inject_gap:
            k = boundary // BLOCK
            missing = {k, k + 1, k + 2}
            # The ring was empty: the deck's samples arrive later, shifted.
            shift = 3 * BLOCK
            deck = np.concatenate([deck[:boundary], np.zeros((shift, 2), np.float32), deck[boundary:]])[:n]
            out = deck.copy()
        blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": n, "missing": missing}])
        events = [{"kind": "sinkConfigure", "busFrame": 0, "deck": 0, "ringIndex": 0},
                  {"kind": "sinkConfigure", "busFrame": boundary - 20_000, "deck": 0, "ringIndex": boundary}]
        return capture(out, [deck, np.zeros_like(deck)], events, blocks, {"busStartFrame": 0})

    def test_no_engine_gap_passes(self):
        f = checks.check_boundaries(self._gapless(False))
        self.assertEqual(["pass"], verdicts(f, "gapless_boundary"))
        self.assertEqual(0.0, f[0].metrics["engineAddedMs"])

    def test_engine_gap_fails(self):
        f = checks.check_boundaries(self._gapless(True))
        self.assertEqual(["fail"], verdicts(f, "gapless_boundary"))
        self.assertAlmostEqual(3 * BLOCK * 1000 / FS, f[0].metrics["engineAddedMs"], delta=WIN_MS_TOL)

    def test_silence_in_the_source_is_not_blamed_on_the_engine(self):
        f = checks.check_boundaries(self._gapless(False, source_silence_s=2.0))
        self.assertEqual(["pass"], verdicts(f, "gapless_boundary"))
        m = f[0].metrics
        self.assertGreaterEqual(m["sourceSilenceBeforeMs"] + m["sourceSilenceAfterMs"], 1900)
        self.assertGreaterEqual(m["audibleSilenceTotalMs"], 1900)

    def test_a_users_track_change_is_not_a_gapless_boundary(self):
        # Device QA 2026-12-17 (504246): pause, next, play; the new stream follows on
        # the ring and its flush read as audio dropped at a gapless boundary.
        c = self._gapless(True)
        b = checks.stream_boundaries(c)[0]["busFrame"]
        c.events.append({"kind": "deckReadJump", "busFrame": b, "deck": 0})
        self.assertEqual(["fail"], verdicts(checks.check_boundaries(c), "gapless_boundary"))
        c.events.append({"kind": "load", "busFrame": b})
        self.assertEqual(["info"], verdicts(checks.check_boundaries(c), "gapless_boundary"))

    def test_stutter_after_a_seek_fails(self):
        # Device pattern: after a seek the ring runs dry, plays a little, and
        # runs dry again within the start-up window.
        n = 2 * FS
        restart = 20 * BLOCK
        blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": n, "missing": {20, 24}}])
        c = capture(sine(2), [sine(2), np.zeros((n, 2))], [
            {"kind": "primaryRestart", "busFrame": restart, "deck": 0},
            {"kind": "deckUnderrun", "busFrame": restart, "deck": 0, "frames": BLOCK},
        ], blocks)
        f = checks.check_underruns(c)
        self.assertEqual(["pass"], verdicts(f, "deck_underruns"))  # one clean start-up wait
        c.events.append({"kind": "deckUnderrun", "busFrame": restart + 4 * BLOCK, "deck": 0, "frames": BLOCK})
        f = checks.check_underruns(c)
        self.assertEqual(["fail"], verdicts(f, "deck_underruns"))  # dry again after playing

    def test_underrun_events_inside_music_fail(self):
        c = self._gapless(True)
        c.events.append({"kind": "deckRenderStart", "busFrame": 0, "deck": 0})
        c.events.append({"kind": "deckUnderrun", "busFrame": 96_256, "deck": 0, "frames": 3 * BLOCK})
        self.assertEqual(["fail"], verdicts(checks.check_underruns(c), "deck_underruns"))
        c.events[-1]["busFrame"] = 1000  # right after the start: start-up latency
        f = checks.check_underruns(c)
        self.assertEqual(["pass"], verdicts(f, "deck_underruns"))
        self.assertEqual(["info"], verdicts(f, "startup_latency"))


class RenderPacingTests(unittest.TestCase):
    def _bursty(self, underrun: bool):
        # Device pattern: 1024-frame blocks rendered ~2 ms apart until the
        # AudioTrack buffer is full, then a ~150 ms blocking write.
        n = 4 * FS
        blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": n}])
        t, wall = 0, []
        for i in range(len(blocks)):
            wall.append(t)
            t += 150_000_000 if i % 8 == 7 else 2_000_000
        blocks[:, 2] = np.array(wall, dtype=np.int64)
        events = [{"kind": "outputUnderrun", "busFrame": 2 * FS, "delta": 1}] if underrun else []
        meta = {"outputUnderrunsAtStart": 0, "outputUnderrunsAtEnd": 1 if underrun else 0}
        return capture(sine(4), [sine(4), np.zeros((n, 2))], events, blocks, meta)

    def test_bursty_writes_without_underruns_are_not_flagged(self):
        f = checks.check_output(self._bursty(underrun=False))
        self.assertEqual(["info"], verdicts(f, "render_stalls"))

    def test_long_gaps_with_an_underrun_need_review(self):
        f = checks.check_output(self._bursty(underrun=True))
        self.assertEqual(["review"], verdicts(f, "render_stalls"))


WIN_MS_TOL = 25.0


class DropoutAndClickTests(unittest.TestCase):
    def test_dropout_inside_music(self):
        x = sine(1.0, 500)
        out = x.copy()
        out[24_000:24_240] = 0
        self.assertEqual(["fail"], verdicts(checks.check_dropouts(capture(out, [x])), "dropouts"))
        self.assertEqual(["pass"], verdicts(checks.check_dropouts(capture(x, [x])), "dropouts"))
        deck = out.copy()  # the same zeros in the source: not the engine's
        self.assertEqual(["info"], verdicts(checks.check_dropouts(capture(out, [deck])), "dropouts"))

    def _restart_into_lead_silence(self, events):
        # Music, a restart, then the new song's own 0.5 s of lead-in silence. The decks are
        # shifted by the limiter latency, so the deck shows the 88 frames the limiter held.
        lat = 88
        a, b = sine(1.0, 440, amp=0.4), sine(1.0, 330, amp=0.4)
        lead = np.zeros((FS // 2, 2), np.float32)
        deck = np.concatenate([a, lead, b])
        out = np.concatenate([a[:-lat], np.zeros((lat, 2), np.float32), lead, b])
        out = np.concatenate([np.zeros((lat, 2), np.float32), out])[: len(deck)]
        return capture(out, [deck], events, None, {"busStartFrame": 0, "mixLatencyFrames": lat})

    def test_lead_silence_after_a_flush_is_the_source(self):
        f = checks.check_dropouts(self._restart_into_lead_silence([{"kind": "primaryRestart", "busFrame": FS}]))
        self.assertEqual(["info"], verdicts(f, "dropouts"))

    def test_the_same_silence_without_a_flush_is_an_engine_dropout(self):
        f = checks.check_dropouts(self._restart_into_lead_silence([]))
        self.assertEqual(["fail"], verdicts(f, "dropouts"))

    def test_click(self):
        x = sine(1.0, 440, amp=0.4)
        out = x.copy()
        out[30_000:, :] += 0.2  # a step: a splice discontinuity
        f = checks.check_clicks(capture(out, [x]))
        self.assertEqual(["fail"], verdicts(f, "clicks"))
        self.assertAlmostEqual(30_000 / FS, f[0].metrics["engineAtSeconds"][0], delta=0.001)
        self.assertEqual(["pass"], verdicts(checks.check_clicks(capture(x, [x])), "clicks"))
        self.assertEqual(["info"], verdicts(checks.check_clicks(capture(out, [out])), "clicks"))

    def test_cut_at_a_pause_flush_is_not_an_engine_click(self):
        # Device QA 2026-12-17 (build 504246): pausing and changing track stops
        # rendering mid-waveform; the capture shows the deck's audio cut to silence
        # at the flush frame. That is the pause, heard after the capture point.
        x = sine(1.0, 440, amp=0.4)
        out = x.copy()
        cut = FS // 2 + 13  # mid-waveform
        out[cut + 1 :] = 0
        ev = [{"kind": "pause", "busFrame": cut}, {"kind": "sinkFlush", "busFrame": cut}]
        f = checks.check_clicks(capture(out, [x], ev, None, {"busStartFrame": 0}))
        self.assertEqual(["info"], verdicts(f, "clicks"))
        self.assertEqual(1, f[0].metrics["flushCuts"])

    def test_stale_audio_after_a_flush_still_fails(self):
        # Build 504116: 1.8 ms of the previous song (in no deck input) at resume.
        x = sine(1.0, 440, amp=0.4)
        out = np.zeros_like(x)
        out[:88] = x[:88]
        deck = np.zeros_like(x)
        ev = [{"kind": "play", "busFrame": 0}, {"kind": "sinkFlush", "busFrame": 0}]
        f = checks.check_clicks(capture(out, [deck], ev, None, {"busStartFrame": 0}))
        self.assertEqual(["fail"], verdicts(f, "clicks"))

    def test_a_cut_away_from_any_flush_still_fails(self):
        x = sine(1.0, 440, amp=0.4)
        out = x.copy()
        out[FS // 2 + 14 :] = 0
        f = checks.check_clicks(capture(out, [x], [], None, {"busStartFrame": 0}))
        self.assertEqual(["fail"], verdicts(f, "clicks"))

    def test_splice_at_a_stream_boundary_needs_review(self):
        # A 34-frame cut at the boundary (as a resampler tail loss would make): in the deck input too.
        a, b = sine(1.0, 997), sine(1.0, 997, start=1.0 + 34 / FS)
        deck = np.concatenate([a, b])
        n = len(deck)
        blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": n}])
        events = [{"kind": "sinkConfigure", "busFrame": 0, "deck": 0, "ringIndex": len(a)}]
        f = checks.check_clicks(capture(deck, [deck, np.zeros_like(deck)], events, blocks, {"busStartFrame": 0}))
        self.assertEqual(["review"], verdicts(f, "clicks"))
        cont = np.concatenate([a, sine(1.0, 997, start=1.0)])
        f = checks.check_clicks(capture(cont, [cont, np.zeros_like(cont)], events, blocks, {"busStartFrame": 0}))
        self.assertEqual(["pass"], verdicts(f, "clicks"))

    def test_noise_is_not_a_click(self):
        x = noise(2.0, 0.3)
        self.assertEqual(["pass"], verdicts(checks.check_clicks(capture(x, [x])), "clicks"))


class PeakTests(unittest.TestCase):
    def test_clipping_fails(self):
        x = np.clip(sine(0.5, 440, amp=1.3), -1, 1)
        self.assertEqual(["fail"], verdicts(checks.check_peaks(capture(x, [])), "clipping_true_peak"))

    def test_inter_sample_over_is_found(self):
        # fs/4 at 45 degrees: samples peak at 0.707 * amp, the waveform at amp (+0.4 dBTP).
        x = sine(0.5, FS / 4, amp=1.05, phase=np.pi / 4)
        f = checks.check_peaks(capture(x, []))
        self.assertLess(f[0].metrics["samplePeakDbfs"], -2.5)
        self.assertGreater(f[0].metrics["truePeakDbtp"], 0.2)
        self.assertEqual(["fail"], verdicts(f, "clipping_true_peak"))

    def test_clean_level_passes(self):
        self.assertEqual(["pass"], verdicts(checks.check_peaks(capture(sine(0.5, 997, 0.5), [])), "clipping_true_peak"))


class EnvelopeTests(unittest.TestCase):
    def _blend(self, curve_used: str, shift_ms: float = 0.0, curve_planned: str = "equalPower",
               tail_silence_s: float = 0.0, lead_silence_s: float = 0.0, amp: float = 0.25,
               limited: bool = False):
        n = 10 * FS
        a, b = noise(10, amp, seed=1), noise(10, amp, seed=2)
        start, exit_ = 3 * FS, 7 * FS
        # Silence in the songs themselves: the outgoing song's end, the incoming one's start.
        a[exit_ - int(tail_silence_s * FS):] = 0
        b[: start + int(lead_silence_s * FS)] = 0
        s2 = start + int(shift_ms * FS / 1000)
        t = np.clip((np.arange(n) - s2) / (exit_ - start), 0, 1)
        g_out = checks.curve_gain(curve_used, t, 1.0, 0.0)
        g_in = checks.curve_gain(curve_used, t, 0.0, 1.0)
        g_in[np.arange(n) < s2] = 0
        da, dbk = a.copy(), b.copy()
        da[exit_:] = 0
        dbk[:start] = 0
        out = da * g_out[:, None] + dbk * g_in[:, None]
        if limited:  # the master limiter after the mix, as on the device
            out = out * limiter.gain_curve(out, FS)[:, None]
        ev = {"kind": "transitionStart", "busFrame": 0, "startFrame": start, "exitFrame": exit_, "outDeck": 0,
              "inDeck": 1, "outCurve": curve_planned, "inCurve": curve_planned, "planKind": "blend",
              "origin": "fusion", "overlapMs": 4000}
        return capture(out, [da, dbk], [ev], None, {"busStartFrame": 0, "limiterEnabled": limited})

    def test_limiter_in_a_loud_overlap_is_not_a_fade_error(self):
        # Device QA 2026-12-17 (build 504116): two loud masters overlapping
        # pushed the planned mix over -1 dBTP; the limiter lowered both decks
        # by up to 2 dB and the envelope check failed a correct fade.
        f = checks.check_envelopes(self._blend("equalPower", amp=0.8, limited=True))
        self.assertEqual(["pass"], verdicts(f, "transition_envelope"))
        self.assertLess(f[0].metrics["limiterMinGain"], 0.9)
        self.assertIn("limiter lowered the mix", f[0].summary)

    def test_wrong_curve_still_fails_under_the_limiter(self):
        f = checks.check_envelopes(self._blend("linear", amp=0.8, limited=True))
        self.assertEqual(["fail"], verdicts(f, "transition_envelope"))

    def test_planned_envelope_passes(self):
        f = checks.check_envelopes(self._blend("equalPower"))
        self.assertEqual(["pass"], verdicts(f, "transition_envelope"))

    def test_silence_in_the_songs_is_not_a_timing_error(self):
        # Device QA 2026-12-16: real songs end and start with silence inside the
        # fade; the deck edges were exact, so the envelope must not fail.
        f = checks.check_envelopes(self._blend("equalPower", tail_silence_s=2.0, lead_silence_s=1.0))
        self.assertEqual(["pass"], verdicts(f, "transition_envelope"))

    def test_wrong_curve_fails(self):
        f = checks.check_envelopes(self._blend("linear"))
        self.assertEqual(["fail"], verdicts(f, "transition_envelope"))
        self.assertGreater(f[0].metrics["maxGainError"], 0.15)

    def test_late_start_is_measured(self):
        f = checks.check_envelopes(self._blend("equalPower", shift_ms=100))
        self.assertIn(verdicts(f, "transition_envelope")[0], ("fail", "review"))
        self.assertGreater(abs(f[0].metrics["incomingStartErrorMs"]), 60)


class LimiterModelTests(unittest.TestCase):
    def test_below_the_ceiling_is_unity(self):
        g = limiter.gain_curve(sine(1, amp=0.5), FS)
        self.assertTrue(np.all(g == 1.0))

    def test_loud_audio_is_held_under_the_ceiling(self):
        x = sine(1, freq=997, amp=1.4)
        y = x * limiter.gain_curve(x, FS)[:, None]
        self.assertLessEqual(dsp.true_peak_db(y), -0.9)
        self.assertGreater(dsp.true_peak_db(y), -1.5)

    def test_gain_falls_before_a_peak_and_recovers_after(self):
        x = np.concatenate([sine(0.5, amp=0.3), sine(0.2, amp=1.5), sine(0.5, amp=0.3)])
        g = limiter.gain_curve(x, FS)
        burst = int(0.5 * FS)
        self.assertLess(g[burst], 0.95)  # lookahead: lowered at the burst's first frame
        self.assertAlmostEqual(float(g[-1]), 1.0, places=2)  # released afterwards


class LoudnessTests(unittest.TestCase):
    def test_k_weighted_level_of_a_1khz_tone(self):
        lufs = dsp.integrated_loudness(sine(5.0, 1000, amp=0.1).astype(np.float64), FS)
        self.assertAlmostEqual(-20.0, lufs, delta=0.2)

    def _jump(self, gain_after: float):
        a = noise(8, 0.1, seed=3)
        b = noise(8, 0.1, seed=4) * gain_after
        out = np.concatenate([a, b])
        n = len(out)
        boundary = len(a)
        blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": n}])
        events = [{"kind": "sinkConfigure", "busFrame": 0, "deck": 0, "ringIndex": boundary}]
        return capture(out, [out, np.zeros_like(out)], events, blocks, {"busStartFrame": 0})

    def test_jump_with_leveling(self):
        self.assertEqual(["fail"], verdicts(checks.check_loudness_jumps(self._jump(4.0), True), "loudness_jump"))
        self.assertEqual(["pass"], verdicts(checks.check_loudness_jumps(self._jump(1.0), True), "loudness_jump"))
        self.assertEqual(["review"], verdicts(checks.check_loudness_jumps(self._jump(4.0), False), "loudness_jump"))


class BeatAndVocalTests(unittest.TestCase):
    @staticmethod
    def _pulses(seconds: float, offset_s: float, seed: int) -> np.ndarray:
        n = int(seconds * FS)
        x = np.zeros((n, 2), np.float32)
        burst = noise(0.03, 0.8, seed)
        for t in np.arange(offset_s, seconds - 0.05, 0.5):
            i = int(t * FS)
            x[i : i + len(burst)] += burst * np.linspace(1, 0, len(burst))[:, None]
        return x

    def _blend(self, offset_s: float, a=None, b=None):
        n = 10 * FS
        a = self._pulses(10, 0.0, 1) if a is None else a
        b = self._pulses(10, offset_s, 2) if b is None else b
        ev = {"kind": "transitionStart", "busFrame": 0, "startFrame": 3 * FS, "exitFrame": 7 * FS, "outDeck": 0,
              "inDeck": 1, "outCurve": "equalPower", "inCurve": "equalPower", "planKind": "blend",
              "origin": "fusion", "overlapMs": 4000}
        return capture((a + b)[:n] * 0.5, [a[:n], b[:n]], [ev], None, {"busStartFrame": 0})

    def test_aligned_beats(self):
        c = self._blend(0.0)
        f = checks._beat_alignment(c, c.events[0])
        self.assertEqual("pass", f[0].verdict)
        self.assertLess(abs(f[0].metrics["phaseOffsetMs"]), 15)

    def test_misaligned_beats_need_review(self):
        c = self._blend(0.1)
        f = checks._beat_alignment(c, c.events[0])
        self.assertEqual("review", f[0].verdict)
        self.assertAlmostEqual(100, abs(f[0].metrics["phaseOffsetMs"]), delta=15)

    def test_vocal_overlap_heuristic(self):
        def voice(seed):
            t = np.arange(10 * FS) / FS
            f0 = 180 + 20 * seed
            v = sum(np.sin(2 * np.pi * f0 * k * t) / k for k in range(2, 12))
            v = 0.1 * v * (1 + 0.3 * np.sin(2 * np.pi * 5 * t))
            return np.stack([v, v], 1).astype(np.float32)

        c = self._blend(0.0, voice(0), voice(1))
        f = [x for x in checks.check_envelopes(c) if x.check == "vocal_overlap"]
        self.assertEqual("review", f[0].verdict)
        self.assertTrue(f[0].heuristic)
        c = self._blend(0.0, noise(10, 0.2, 5), noise(10, 0.2, 6))
        f = [x for x in checks.check_envelopes(c) if x.check == "vocal_overlap"]
        self.assertEqual("pass", f[0].verdict)


class SourceComparisonTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = Path(self.dir.name) / "song.wav"
        song = np.concatenate([noise(20, 0.2, seed=11), np.zeros((FS, 2), np.float32)])  # 20 s music + 1 s silence
        sf.write(str(self.path), song, FS, subtype="FLOAT")
        self.song = decode(self.path, FS)

    def tearDown(self):
        self.dir.cleanup()

    def _played(self, head: int, tail: int):
        deck = self.song[head : len(self.song) - tail]
        n = len(deck) + FS
        deck_full = np.concatenate([deck, np.zeros((FS, 2), np.float32)])
        blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": len(deck)}])
        c = capture(deck_full, [deck_full, np.zeros_like(deck_full)], [], blocks, {"busStartFrame": 0})
        seg = {"deck": 0, "start": 0, "end": len(deck)}
        return c, seg

    def test_decode_reads_the_file(self):
        self.assertEqual(21 * FS, len(self.song))

    def test_whole_song_played(self):
        c, seg = self._played(0, 0)
        f = checks.compare_with_source(c, seg, self.song, True, None, False)
        self.assertEqual("pass", next(x for x in f if x.check == "source_alignment").verdict)
        self.assertEqual("pass", next(x for x in f if x.check == "start_truncation").verdict)
        self.assertEqual("pass", next(x for x in f if x.check == "end_truncation").verdict)

    def test_truncated_start_and_end(self):
        c, seg = self._played(int(0.5 * FS), 4 * FS)
        f = checks.compare_with_source(c, seg, self.song, True, None, False)
        self.assertEqual("fail", next(x for x in f if x.check == "start_truncation").verdict)
        end = next(x for x in f if x.check == "end_truncation")
        self.assertEqual("fail", end.verdict)
        self.assertAlmostEqual(3.0, end.metrics["tailDroppedMusicS"], delta=0.05)

    def test_music_drop_limits(self):
        # Exit 1 s before the music ends, on a 21 s song: Balanced allows min(5, 0.42) s.
        c, seg = self._played(0, 2 * FS)
        f = checks.compare_with_source(c, seg, self.song, True, "balanced", True)
        self.assertEqual("fail", next(x for x in f if x.check == "music_drop").verdict)
        f = checks.compare_with_source(c, seg, self.song, True, "bold", True)  # min(10, 1.05) s
        self.assertEqual("pass", next(x for x in f if x.check == "music_drop").verdict)
        c, seg = self._played(0, FS // 2)  # only trailing silence dropped
        f = checks.compare_with_source(c, seg, self.song, True, "subtle", True)
        self.assertEqual("pass", next(x for x in f if x.check == "music_drop").verdict)


class LoaderTests(unittest.TestCase):
    def test_round_trip_and_ring_mapping(self):
        with tempfile.TemporaryDirectory() as d:
            n = 5 * BLOCK
            data = np.zeros((n, 6), np.float32)
            data[:, 0] = 0.25
            wav = Path(d) / "pcm-x.wav"
            sf.write(str(wav), data, FS, subtype="FLOAT")
            blocks = blocks_for(n, [{"deck": 0, "start": 0, "end": n, "ring": 100, "missing": {2}}])
            header = "busFrame,frames,uptimeNs," + ",".join(
                f"d{k}_offset,d{k}_count,d{k}_got,d{k}_readStart,d{k}_state" for k in range(2))
            np.savetxt(str(Path(d) / "pcm-x.blocks.csv"), blocks, fmt="%d", delimiter=",", header=header, comments="")
            (Path(d) / "pcm-x.json").write_text(json.dumps(
                {"schema": "sonus.pcmCapture/1", "busStartFrame": 0, "mixLatencyFrames": 0, "events": []}))
            c = load_capture(wav)
            self.assertEqual(2, len(c.decks))
            self.assertEqual(n, c.frames)
            self.assertEqual(0, c.ring_to_bus(0, 100))
            self.assertEqual(4 * BLOCK, c.ring_to_bus(0, 100 + 3 * BLOCK))  # block 2 had no data
            self.assertIsNone(c.ring_to_bus(0, 100 + 4 * BLOCK))
            self.assertEqual(BLOCK, c.underrun_frames(0, 0, n))


if __name__ == "__main__":
    unittest.main()
