"""Decoding source songs (read-only) for comparison with a capture.

Files are only opened for reading. Use a local copy of the test song, never
the original in the library; nothing decoded here is written anywhere.
"""

from __future__ import annotations

from pathlib import Path

import av
import numpy as np


def decode(path: str | Path, rate: int) -> np.ndarray:
    """The file's audio as (N, 2) float32 at [rate] (FFmpeg's decoder and resampler)."""
    chunks = []
    with av.open(str(path), mode="r") as container:
        stream = container.streams.audio[0]
        resampler = av.AudioResampler(format="fltp", layout="stereo", rate=rate)
        for frame in container.decode(stream):
            for f in resampler.resample(frame):
                chunks.append(f.to_ndarray())
        for f in resampler.resample(None):
            chunks.append(f.to_ndarray())
    if not chunks:
        return np.zeros((0, 2), dtype=np.float32)
    return np.concatenate(chunks, axis=1).T.astype(np.float32)


def has_gapless_metadata(path: str | Path) -> bool:
    """Whether an MP3 carries a Xing/Info (LAME) header, i.e. encoder delay and padding are known."""
    p = Path(path)
    if p.suffix.lower() != ".mp3":
        return True  # other containers carry exact durations
    head = p.read_bytes()[: 64 * 1024]
    return b"Xing" in head or b"Info" in head or b"LAME" in head
