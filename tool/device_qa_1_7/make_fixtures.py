"""Sonus 1.7 device QA: deterministic test-audio fixtures.

Writes 16-bit stereo 44.1 kHz WAV files with exactly known structure
(silence edges, tempo, an internal pause, a fade, levels) and a manifest
with each file's SHA-256 and the analysis results Sonus should report.

IMPORTANT: Sonus imports only `.mp3` files today
(lib/features/import/data/services/file_system_import_candidate_discovery.dart
and saf_import_candidate_discovery.dart, `supportedExtension = '.mp3'`), and
only MP3 files get a cached, identity-verified analysis
(lib/core/audio/analysis_cache/audio_content_identity.dart). Skip silence
and Fusion trim only on verified analysis. These WAV files therefore have
to be converted to MP3 (with the tags listed in the manifest) before they
can be used on the phone; no MP3 encoder is installed on this computer.
See README.md "Fixtures".

Usage:
  python -I make_fixtures.py --out C:\\Projects\\Sonus\\qa_fixtures\\1.7\\<new dir>
  python -I make_fixtures.py --verify <dir>     # compare SHA-256 with the manifest
"""

from __future__ import annotations

import argparse
import array
import hashlib
import json
import math
import pathlib
import sys
import wave
from dataclasses import dataclass, field
from typing import Callable

RATE = 44_100
GENERATOR_VERSION = 1
MANIFEST_NAME = "fixtures_manifest.json"

# The silence model mirrors detectSilence (lib/core/audio/analysis/
# analysis_computations.dart) with the default SilenceParameters: 10 ms
# windows; threshold = clamp(reference - 45 dB, -90, -60) dBFS; a window
# is sound when its RMS >= threshold or its peak >= threshold + 20 dB.
WINDOW = RATE // 100
CEILING_DBFS, FLOOR_DBFS, RELATIVE_DB, PEAK_MARGIN_DB = -60.0, -90.0, 45.0, 20.0
MINIMUM_GAP_MS = 1_000

# Chord partials are multiples of 10 Hz, so every chord repeats exactly
# every 4,410 samples (100 ms): at 120 BPM a beat (22,050 samples) is five
# whole periods, so beats built once join without a phase jump.
CHORDS = (
    (220, 280, 330),
    (200, 250, 290),
    (170, 220, 260),
    (160, 210, 250),
)


def _db_to_amp(db: float) -> float:
    return 10 ** (db / 20)


# --------------------------------------------------------------- synthesis


def _beat(samples: int, chord: tuple[int, ...], level_db: float | None, accent: bool, click: bool) -> array.array:
    """One beat: a sustained chord (none when [level_db] is None) with a
    soft attack and decay, and optionally a 30 ms click at its start
    (higher on the accent)."""
    amp = 0.0 if level_db is None else _db_to_amp(level_db)
    freqs = chord
    out = array.array("h", bytes(2 * samples))
    click_len = int(0.030 * RATE)
    click_freq = 2_000 if accent else 1_000
    for i in range(samples):
        t = i / RATE
        env = min(1.0, i / 441) * (0.75 + 0.25 * math.cos(math.pi * i / samples))
        value = sum(math.sin(2 * math.pi * f * t) for f in freqs) / len(freqs) * amp * env if amp > 0 else 0.0
        if click and i < click_len:
            value += 0.5 * math.sin(2 * math.pi * click_freq * t) * (1 - i / click_len)
        out[i] = max(-32767, min(32767, int(round(value * 32767))))
    return out


@dataclass
class Track:
    """Mono samples being assembled."""

    data: array.array = field(default_factory=lambda: array.array("h"))

    def silence(self, ms: int) -> "Track":
        self.data.extend(array.array("h", bytes(2 * (RATE * ms // 1000))))
        return self

    def music(self, ms: int, level_db: float = -12.0, chord_shift: int = 0) -> "Track":
        """[ms] of 120 BPM beat-structured chords (a new chord every bar)."""
        total = RATE * ms // 1000
        beat = RATE // 2
        cache: dict[tuple[int, int], array.array] = {}
        written, beat_index = 0, 0
        while written < total:
            length = min(beat, total - written)
            chord_no = (beat_index // 4 + chord_shift) % len(CHORDS)
            accent = beat_index % 4 == 0
            key = (length, chord_no * 2 + int(accent))
            if key not in cache:
                cache[key] = _beat(length, CHORDS[chord_no], level_db, accent, False)
            self.data.extend(cache[key])
            written, beat_index = written + length, beat_index + 1
        return self

    def clicks_over_bed(self, ms: int, bpm: float, bed_db: float) -> "Track":
        """Clicks at [bpm] over a continuous 110 Hz tone (no silence)."""
        total = RATE * ms // 1000
        amp = _db_to_amp(bed_db)
        start = len(self.data)
        self.data.extend(
            int(round(amp * 32767 * math.sin(2 * math.pi * 110 * i / RATE))) for i in range(total)
        )
        beat_exact = RATE * 60 / bpm
        click_len = int(0.030 * RATE)
        beat_index = 0
        while True:
            at = int(round(beat_index * beat_exact))
            if at >= total:
                break
            freq = 2_000 if beat_index % 4 == 0 else 1_000
            for i in range(min(click_len, total - at)):
                value = self.data[start + at + i] + 0.5 * 32767 * math.sin(2 * math.pi * freq * i / RATE) * (1 - i / click_len)
                self.data[start + at + i] = max(-32767, min(32767, int(round(value))))
            beat_index += 1
        return self

    def clicks(self, ms: int, bpm: float) -> "Track":
        """Clicks only, digital silence between them."""
        total = RATE * ms // 1000
        beat_exact = RATE * 60 / bpm
        written, beat_index = 0, 0
        while written < total:
            end = min(total, int(round((beat_index + 1) * beat_exact)))
            self.data.extend(_beat(end - written, CHORDS[0], None, beat_index % 4 == 0, True))
            written, beat_index = end, beat_index + 1
        return self

    def fade_out(self, ms: int) -> "Track":
        """Linear fade to zero over the last [ms]."""
        n = RATE * ms // 1000
        start = len(self.data) - n
        for i in range(n):
            self.data[start + i] = int(round(self.data[start + i] * (1 - (i + 1) / n)))
        return self


# --------------------------------------------------------------- analysis model


def _power_db(mean_square: float) -> float:
    return -math.inf if mean_square <= 0 else 10 * math.log10(mean_square)


def _amp_db(peak: float) -> float:
    return -math.inf if peak <= 0 else 20 * math.log10(peak)


def expected_silence(samples: array.array) -> dict[str, object]:
    """Leading/trailing silence and internal gaps (>= 1 s) as the default
    detectSilence would report them on this audio (before any MP3 coding)."""
    windows = []
    for start in range(0, len(samples), WINDOW):
        chunk = samples[start:start + WINDOW]
        if not chunk:
            break
        ms = sum((v / 32768) ** 2 for v in chunk) / len(chunk)
        peak = max(abs(v) for v in chunk) / 32768
        windows.append((start, len(chunk), ms, peak))
    energy = sum(ms * n for _, n, ms, _ in windows if _power_db(ms) > FLOOR_DBFS)
    frames = sum(n for _, n, ms, _ in windows if _power_db(ms) > FLOOR_DBFS)
    reference = None if frames == 0 else _power_db(energy / frames)
    threshold = FLOOR_DBFS if reference is None else max(FLOOR_DBFS, min(CEILING_DBFS, reference - RELATIVE_DB))

    def sound(w: tuple[int, int, float, float]) -> bool:
        return _power_db(w[2]) >= threshold or _amp_db(w[3]) >= threshold + PEAK_MARGIN_DB

    flags = [sound(w) for w in windows]
    total_ms = round(len(samples) * 1000 / RATE)
    if not any(flags):
        return {"leading_silence_ms": total_ms, "trailing_silence_ms": total_ms, "internal_gaps_ms": [], "threshold_dbfs": threshold}
    first = flags.index(True)
    last = len(flags) - 1 - flags[::-1].index(True)
    leading = round(windows[first][0] * 1000 / RATE)
    end_of_last = windows[last][0] + windows[last][1]
    trailing = round((len(samples) - end_of_last) * 1000 / RATE)
    gaps, k = [], first
    while k <= last:
        if flags[k]:
            k += 1
            continue
        start = k
        while k <= last and not flags[k]:
            k += 1
        a, b = windows[start][0], windows[k][0]
        if (b - a) * 1000 / RATE >= MINIMUM_GAP_MS:
            gaps.append([round(a * 1000 / RATE), round(b * 1000 / RATE)])
    return {
        "leading_silence_ms": leading,
        "trailing_silence_ms": trailing,
        "internal_gaps_ms": gaps,
        "threshold_dbfs": round(threshold, 2),
        "reference_dbfs": None if reference is None else round(reference, 2),
    }


# --------------------------------------------------------------- fixtures


@dataclass
class Fixture:
    id: str
    purpose: str
    blocks: list[str]
    build: Callable[[], Track]
    tags: dict[str, object]
    tempo_bpm: float | None = None
    behaviour: dict[str, str] = field(default_factory=dict)


ALBUM_CONTINUOUS = "Sonus QA Fixtures - Continuous"
ALBUM_SINGLES = "Sonus QA Fixtures"


def _continuous_pair() -> tuple[Track, Track]:
    """One 120 s piece cut in two at a beat boundary, with no silence and
    no fade at the cut (a continuous album)."""
    whole = Track().music(120_000, level_db=-12)
    cut = RATE * 60
    return Track(whole.data[:cut]), Track(whole.data[cut:])


_pair_cache: dict[str, tuple[Track, Track]] = {}


def _pair_part(n: int) -> Track:
    if "pair" not in _pair_cache:
        _pair_cache["pair"] = _continuous_pair()
    return _pair_cache["pair"][n]


FIXTURES: list[Fixture] = [
    Fixture(
        "click-120bpm",
        "Click track, 120 BPM, accent every 4 beats, digital silence between clicks (tempo, beat grid; trailing silence below the 1 s gap rule).",
        ["3", "F6 rhythm"],
        lambda: Track().clicks(90_000, 120),
        {"title": "SonusQA click 120bpm", "album": ALBUM_SINGLES, "track": 1},
        tempo_bpm=120.0,
        behaviour={"skip_silence": "may trim the short tail after the last click only (trusted digital silence)"},
    ),
    Fixture(
        "click-128bpm-bed",
        "Click track, 128 BPM over a constant -30 dBFS bed (no silence anywhere); tempo mismatch partner for click-120bpm.",
        ["3", "F6 rhythm"],
        lambda: Track().clicks_over_bed(90_000, 128, -30),
        {"title": "SonusQA click 128bpm bed", "album": ALBUM_SINGLES, "track": 2},
        tempo_bpm=128.0,
        behaviour={"skip_silence": "nothing to trim"},
    ),
    Fixture(
        "silence-lead2000-trail8000",
        "2.000 s digital silence, 60 s of music, 8.000 s digital silence.",
        ["3", "4"],
        lambda: Track().silence(2_000).music(60_000, level_db=-12).silence(8_000),
        {"title": "SonusQA silence lead 2s trail 8s", "album": ALBUM_SINGLES, "track": 3},
        behaviour={
            "skip_silence": "starts at ~2.0 s and ends at ~62.0 s (window start ~2000 ms, end ~62000 ms)",
            "fusion_subtle": "may skip the 8 s trailing silence (trimTrailMs ~8000), droppedMs must be 0",
        },
    ),
    Fixture(
        "album-continuous-01",
        "First half of one continuous 120 s piece; ends at full level with no silence or fade.",
        ["1", "2", "3", "4"],
        lambda: _pair_part(0),
        {"title": "SonusQA continuous part 1", "album": ALBUM_CONTINUOUS, "track": 1, "album_artist": "Sonus QA"},
        behaviour={
            "all_settings": "gapless into album-continuous-02 (continuous album protection): no crossfade, no Fusion overlap, no trim",
        },
    ),
    Fixture(
        "album-continuous-02",
        "Second half of the same piece; starts at full level with no silence.",
        ["1", "2", "3", "4"],
        lambda: _pair_part(1),
        {"title": "SonusQA continuous part 2", "album": ALBUM_CONTINUOUS, "track": 2, "album_artist": "Sonus QA"},
        behaviour={"all_settings": "follows part 1 gaplessly, no audible seam"},
    ),
    Fixture(
        "fade-out-ending",
        "75 s of music whose last 12 s fade linearly to zero, then 0.5 s of digital silence.",
        ["3"],
        lambda: Track().music(75_000, level_db=-12).fade_out(12_000).silence(500),
        {"title": "SonusQA fade-out ending", "album": ALBUM_SINGLES, "track": 4},
        behaviour={"fusion": "the fade is musical content: Subtle drops none of it; Balanced/Bold within their ceilings"},
    ),
    Fixture(
        "hard-ending",
        "60 s of music that stops abruptly at full level (no fade, no silence).",
        ["2", "3"],
        lambda: Track().music(60_000, level_db=-12),
        {"title": "SonusQA hard ending", "album": ALBUM_SINGLES, "track": 5},
        behaviour={"fusion": "no content to skip; any overlap ends at the song's end unless content is dropped within the ceiling"},
    ),
    Fixture(
        "internal-pause",
        "30 s music, 4.000 s digital silence, 30 s music (an intentional pause).",
        ["4"],
        lambda: Track().music(30_000, level_db=-12).silence(4_000).music(30_000, level_db=-12, chord_shift=2),
        {"title": "SonusQA internal pause", "album": ALBUM_SINGLES, "track": 6},
        behaviour={"skip_silence": "the internal pause is played in full (only edges are ever trimmed)"},
    ),
    Fixture(
        "near-silent",
        "60 s of a quiet chord at about -50 dBFS throughout (quiet is not silence).",
        ["4", "5"],
        lambda: Track().music(60_000, level_db=-50),
        {"title": "SonusQA near silent", "album": ALBUM_SINGLES, "track": 7},
        behaviour={"skip_silence": "nothing trimmed: the threshold follows the recording's own level"},
    ),
    Fixture(
        "loud",
        "60 s of music with chords peaking near -4 dBFS.",
        ["3", "5"],
        lambda: Track().music(60_000, level_db=-4),
        {"title": "SonusQA loud", "album": ALBUM_SINGLES, "track": 8},
        behaviour={"levelling": "after 'quiet', no audible level step with loudness levelling on"},
    ),
    Fixture(
        "quiet",
        "60 s of music about 26 dB below 'loud'.",
        ["3", "5"],
        lambda: Track().music(60_000, level_db=-30, chord_shift=1),
        {"title": "SonusQA quiet", "album": ALBUM_SINGLES, "track": 9},
        behaviour={"fusion": "quiet-into-loud pair (quiet then loud)"},
    ),
    Fixture(
        "short-20s",
        "20 s of music (shorter than 30 s: never overlapped, R-13; short-track qualification rule).",
        ["2", "3", "4"],
        lambda: Track().music(20_000, level_db=-12),
        {"title": "SonusQA short 20s", "album": ALBUM_SINGLES, "track": 10},
        behaviour={"transitions": "no overlap into or out of it (gapless or cut only)", "accounting": "qualifies after 10 s credited (half of 20 s)"},
    ),
]


def write_wav(path: pathlib.Path, mono: array.array) -> None:
    stereo = array.array("h", bytes(4 * len(mono)))
    stereo[0::2] = mono
    stereo[1::2] = mono
    if sys.byteorder != "little":
        stereo.byteswap()
    with wave.open(str(path), "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(stereo.tobytes())


def _sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def manifest_entry(fixture: Fixture, samples: array.array, sha256: str | None) -> dict[str, object]:
    silence = expected_silence(samples)
    return {
        "id": fixture.id,
        "file": f"{fixture.id}.wav",
        "title": fixture.tags["title"],
        "tags": fixture.tags,
        "purpose": fixture.purpose,
        "qa_blocks": fixture.blocks,
        "duration_ms": round(len(samples) * 1000 / RATE),
        "sha256_wav": sha256,
        "expected_analysis": {
            "leading_silence_ms": silence["leading_silence_ms"],
            "trailing_silence_ms": silence["trailing_silence_ms"],
            "internal_gaps_ms": silence["internal_gaps_ms"],
            "tempo_bpm": fixture.tempo_bpm,
            "model_threshold_dbfs": silence["threshold_dbfs"],
        },
        "expected_behaviour": fixture.behaviour,
    }


def build_manifest(entries: list[dict[str, object]]) -> dict[str, object]:
    return {
        "generator": "tool/device_qa_1_7/make_fixtures.py",
        "generator_version": GENERATOR_VERSION,
        "format": "WAV PCM 16-bit stereo 44100 Hz (identical channels)",
        "import_note": (
            "Sonus imports only .mp3; convert each WAV to MP3 (CBR 192 kbps or better, with a LAME/Xing "
            "gapless header) and set the listed tags before copying to the phone. MP3 coding adds encoder "
            "delay/padding; gapless-aware decoders remove it, and the silence tolerances allow for the rest."
        ),
        "tolerances_ms": {"silence_edge": 60},
        "tolerances_bpm": 1.0,
        "fixtures": entries,
    }


def generate(out: pathlib.Path, only: set[str] | None = None) -> dict[str, object]:
    out.mkdir(parents=True, exist_ok=False)
    entries = []
    for fixture in FIXTURES:
        if only and fixture.id not in only:
            continue
        samples = fixture.build().data
        path = out / f"{fixture.id}.wav"
        write_wav(path, samples)
        entries.append(manifest_entry(fixture, samples, _sha256(path)))
        print(f"{path.name}: {len(samples) / RATE:.3f} s")
    manifest = build_manifest(entries)
    with open(out / MANIFEST_NAME, "x", encoding="utf-8") as handle:
        handle.write(json.dumps(manifest, indent=2) + "\n")
    return manifest


def verify(folder: pathlib.Path, manifest_path: pathlib.Path) -> list[str]:
    """Problems found comparing [folder]'s WAVs with the manifest."""
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    problems = []
    for entry in manifest["fixtures"]:
        path = folder / entry["file"]
        if not path.is_file():
            problems.append(f"{entry['file']} missing")
        elif _sha256(path) != entry["sha256_wav"]:
            problems.append(f"{entry['file']} SHA-256 differs")
    return problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--out", type=pathlib.Path, help="new folder for the WAVs and manifest (must not exist)")
    group.add_argument("--verify", type=pathlib.Path, help="folder of generated WAVs to check against --manifest")
    parser.add_argument("--manifest", type=pathlib.Path, default=pathlib.Path(__file__).with_name(MANIFEST_NAME))
    parser.add_argument("--only", action="append", help="generate only this fixture id (repeatable)")
    args = parser.parse_args(argv)
    if args.out:
        generate(args.out, set(args.only) if args.only else None)
        return 0
    problems = verify(args.verify, args.manifest)
    for problem in problems:
        print(problem)
    print("verified" if not problems else f"{len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
