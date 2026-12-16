"""Loading a capture: the multichannel WAV, its JSON sidecar and block records.

Channel layout (sidecar ``channelLayout``): ``out.L, out.R`` (the mixer's final
output, after master gain and limiter) then ``deckN.L, deckN.R`` per deck (each
deck's ring audio before EQ and gains: decoded, gapless-trimmed, resampled).
Frame ``i`` of the WAV is bus frame ``busStartFrame + i``.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
import soundfile as sf

# Block-record deck states (PcmCaptureSession).
STATE_IDLE, STATE_PLAYING, STATE_UNDERRUN, STATE_FINISHED = 0, 1, 2, 3


@dataclass
class Capture:
    fs: int
    out: np.ndarray  # (N, 2) float32
    decks: list[np.ndarray]  # each (N, 2) float32; empty list for output-only captures
    meta: dict = field(default_factory=dict)
    events: list[dict] = field(default_factory=list)
    blocks: np.ndarray | None = None  # (B, 3 + 5 * decks) int64
    name: str = "capture"

    @property
    def frames(self) -> int:
        return int(self.out.shape[0])

    @property
    def bus_start(self) -> int:
        return int(self.meta.get("busStartFrame", 0) or 0)

    @property
    def mix_latency(self) -> int:
        """Frames between a deck frame and the same frame in the output (limiter lookahead)."""
        return int(self.meta.get("mixLatencyFrames", 0) or 0)

    def index(self, bus_frame: int) -> int:
        """WAV frame index of a bus frame."""
        return int(bus_frame) - self.bus_start

    def events_of(self, *kinds: str) -> list[dict]:
        return [e for e in self.events if e.get("kind") in kinds]

    # ---- Block records ---------------------------------------------------------

    def deck_rows(self, deck: int) -> np.ndarray:
        """Rows (bus_at, count, got, read_start, state) for blocks in which [deck] took part."""
        if self.blocks is None or len(self.blocks) == 0:
            return np.zeros((0, 5), dtype=np.int64)
        base = 3 + deck * 5
        b = self.blocks
        rows = np.stack(
            [b[:, 0] + b[:, base], b[:, base + 1], b[:, base + 2], b[:, base + 3], b[:, base + 4]], axis=1
        )
        return rows[rows[:, 4] != STATE_IDLE]

    def ring_to_bus(self, deck: int, ring_index: int) -> int | None:
        """The bus frame at which [deck] read ring frame [ring_index], if it was read in the capture."""
        rows = self.deck_rows(deck)
        rows = rows[rows[:, 2] > 0]
        if len(rows) == 0:
            return None
        starts = rows[:, 3]
        i = int(np.searchsorted(starts, ring_index, side="right")) - 1
        if i < 0:
            return None
        bus_at, _, got, read_start, _ = (int(v) for v in rows[i])
        if read_start <= ring_index < read_start + got:
            return bus_at + (ring_index - read_start)
        return None

    def deck_active_runs(self, deck: int) -> list[tuple[int, int]]:
        """Contiguous bus ranges [start, end) in which the deck delivered audio."""
        rows = self.deck_rows(deck)
        rows = rows[rows[:, 2] > 0]
        runs: list[tuple[int, int]] = []
        for bus_at, _, got, _, _ in rows:
            s, e = int(bus_at), int(bus_at + got)
            if runs and runs[-1][1] == s:
                runs[-1] = (runs[-1][0], e)
            else:
                runs.append((s, e))
        return runs

    def underrun_frames(self, deck: int, start: int, end: int) -> int:
        """Frames the deck should have played but its ring was empty, in bus range [start, end)."""
        rows = self.deck_rows(deck)
        total = 0
        for bus_at, count, got, _, state in rows:
            if state != STATE_UNDERRUN:
                continue
            s, e = int(bus_at + got), int(bus_at + count)
            total += max(0, min(e, end) - max(s, start))
        return total


def load_capture(wav_path: str | Path) -> Capture:
    """Loads ``<base>.wav`` and, when present, ``<base>.json`` and ``<base>.blocks.csv``."""
    wav_path = Path(wav_path)
    data, fs = sf.read(str(wav_path), dtype="float32", always_2d=True)
    sidecar = wav_path.with_suffix(".json")
    meta: dict = {}
    if sidecar.exists():
        meta = json.loads(sidecar.read_text(encoding="utf-8"))
    events = meta.pop("events", []) if meta else []
    blocks = None
    csv = wav_path.with_name(wav_path.stem + ".blocks.csv")
    if csv.exists():
        rows = np.loadtxt(str(csv), delimiter=",", skiprows=1, dtype=np.int64, ndmin=2)
        blocks = rows
    channels = data.shape[1]
    out = data[:, 0:2] if channels >= 2 else np.repeat(data, 2, axis=1)
    decks = [data[:, c : c + 2] for c in range(2, channels - 1, 2)]
    return Capture(
        fs=int(fs), out=out, decks=decks, meta=meta, events=events, blocks=blocks, name=wav_path.stem
    )
