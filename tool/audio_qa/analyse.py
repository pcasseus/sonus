"""Sonus 1.7 audio QA: analyse a QA-only PCM capture of the native mixer.

Usage (research venv; numpy, scipy, soundfile and PyAV only):

    C:\\Projects\\Sonus\\research\\autolyrics-al0\\venv\\Scripts\\python.exe tool\\audio_qa\\analyse.py \\
        CAPTURE.wav [--source FIRST.mp3 --source SECOND.mp3 ...] \\
        [--personality subtle|balanced|bold] [--leveling on|off] [--oversample 4|16] [--out-dir DIR]

``--source`` files are local read-only copies of the songs, in the order the
capture plays them. Writes ``<capture>.report.json`` and ``.report.md`` (no
audio) to --out-dir (default: next to the capture). Exit code: 0 pass,
1 review, 2 fail.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from sonus_audio_qa import checks, report  # noqa: E402
from sonus_audio_qa.capture import load_capture  # noqa: E402
from sonus_audio_qa.source import decode, has_gapless_metadata  # noqa: E402


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("capture", type=Path)
    ap.add_argument("--source", type=Path, action="append", default=[], help="song file, in playing order")
    ap.add_argument("--personality", choices=sorted(checks.MUSIC_DROP_LIMITS))
    ap.add_argument("--leveling", choices=["on", "off"])
    ap.add_argument("--oversample", type=int, default=4, choices=[4, 8, 16])
    ap.add_argument("--out-dir", type=Path)
    args = ap.parse_args(argv)

    c = load_capture(args.capture)
    leveling = None if args.leveling is None else args.leveling == "on"
    findings = checks.run_all(c, leveling=leveling, oversample=args.oversample)

    segments = checks.item_segments(c)
    if args.source:
        exits = {(int(t.get("outDeck", 0)), int(t["exitFrame"])) for t in checks.transitions(c)}
        block = 8192
        for seg, path in zip(segments, args.source):
            outgoing = any(d == seg["deck"] and abs(seg["end"] - x) <= block for d, x in exits)
            src = decode(path, c.fs)
            findings += checks.compare_with_source(
                c, seg, src, has_gapless_metadata(path), args.personality, outgoing
            )
        if len(args.source) != len(segments):
            findings.append(checks.Finding(
                "source_alignment", "review",
                f"{len(args.source)} source file(s) given for {len(segments)} played item segment(s); "
                "only the first pairs were compared.", {"segments": len(segments)}))

    extra = {"segments": [{"deck": s["deck"], "startS": round((s["start"] - c.bus_start) / c.fs, 3),
                           "endS": round((s["end"] - c.bus_start) / c.fs, 3)} for s in segments]}
    rep = report.to_json(c, findings, extra)
    out_dir = args.out_dir or args.capture.parent
    j, m = report.write(rep, out_dir, c.name)
    print(report.to_markdown(rep))
    print(f"Wrote {j} and {m}")
    return {"pass": 0, "review": 1, "fail": 2}[rep["overall"]]


if __name__ == "__main__":
    sys.exit(main())
