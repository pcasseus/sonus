"""Markdown and JSON reports. They hold measurements only: no audio, no lyrics."""

from __future__ import annotations

import json
from pathlib import Path

from .capture import Capture
from .checks import Finding

ORDER = {"fail": 0, "review": 1, "pass": 2, "info": 3, "skip": 4}

SUBJECTIVE = [
    "Whether a transition sounds musical (phrase fit, key/energy match, taste).",
    "Whether a silence between songs is artistically intended (album pauses, hidden tracks).",
    "Whether vocal overlap flagged by the heuristic actually clashes.",
    "Whether a loudness change between songs is the music's own dynamics or a leveling fault.",
    "Perceived smoothness of fades on real speakers/headphones, and anything after the AudioTrack "
    "(system effects, Bluetooth codec, device DSP), which this capture cannot hear.",
]


def overall(findings: list[Finding]) -> str:
    verdicts = {f.verdict for f in findings}
    if "fail" in verdicts:
        return "fail"
    if "review" in verdicts:
        return "review"
    return "pass"


def to_json(c: Capture, findings: list[Finding], extra: dict | None = None) -> dict:
    return {
        "capture": c.name,
        "sampleRate": c.fs,
        "seconds": round(c.frames / c.fs, 3),
        "channels": 2 + 2 * len(c.decks),
        "label": c.meta.get("label"),
        "stopReason": c.meta.get("stopReason"),
        "synthetic": bool(c.meta.get("synthetic", False)),
        "overall": overall(findings),
        "counts": {v: sum(1 for f in findings if f.verdict == v) for v in ORDER},
        "findings": [f.as_dict() for f in sorted(findings, key=lambda f: (ORDER[f.verdict], f.at_s or 0))],
        "notMeasured": SUBJECTIVE,
        **(extra or {}),
    }


def to_markdown(report: dict) -> str:
    lines = [
        f"# Sonus audio QA: {report['capture']}",
        "",
        f"- Overall (objective checks only): **{report['overall'].upper()}**",
        f"- {report['seconds']} s at {report['sampleRate']} Hz, {report['channels']} channels"
        + (", synthetic fixture" if report.get("synthetic") else ""),
        f"- Label: {report.get('label')}; stop reason: {report.get('stopReason')}",
        "",
        "## Measured (objective)",
        "",
        "| Verdict | Check | At (s) | Result |",
        "|---|---|---|---|",
    ]
    for f in report["findings"]:
        tag = " (heuristic)" if f.get("heuristic") else ""
        at = "" if f.get("atSeconds") is None else f"{f['atSeconds']:.3f}"
        lines.append(f"| {f['verdict']} | {f['check']}{tag} | {at} | {f['summary']} |")
    lines += ["", "## Not measured here (needs human listening)", ""]
    lines += [f"- {s}" for s in report["notMeasured"]]
    lines += ["", "Waveform measurements cannot show that a mix sounds musically good; they show the "
                  "absence (or presence) of the defects listed above.", ""]
    return "\n".join(lines)


def write(report: dict, out_dir: Path, stem: str) -> tuple[Path, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    j = out_dir / f"{stem}.report.json"
    m = out_dir / f"{stem}.report.md"
    j.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    m.write_text(to_markdown(report), encoding="utf-8")
    return j, m
