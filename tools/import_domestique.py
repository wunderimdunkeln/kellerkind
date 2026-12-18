#!/usr/bin/env python3
"""Importiert die Workout-Bibliothek von Domestique (Apache-2.0) nach
assets/workouts/domestique.json.

    git clone --depth 1 https://github.com/platypus45/domestique /tmp/domestique
    python3 -I tools/import_domestique.py /tmp/domestique/src/workouts

Was passiert:
- .zwo-Dateien einlesen, IntervalsT in Einzelsegmente auflösen
- Kategorie aus der Struktur bestimmen (nicht aus dem Dateinamen)
- Dubletten (gleiche Kategorie, gleicher Hauptteil, gleiche Dauer) entfernen
- deutsche Namen, Beschreibungen und Texthinweise erzeugen
- FTP-Tests werden nicht übernommen: Kellerkind hat eigene (kellerkind.json)
- englische Original-Textevents werden verworfen
"""
from __future__ import annotations

import json
import re
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import workoutlib as wl  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "workouts" / "domestique.json"

SOURCE = {
    "name": "Domestique",
    "url": "https://github.com/platypus45/domestique",
    "license": "Apache-2.0",
    "attribution": "Workout-Strukturen aus der Domestique-Bibliothek, Copyright 2026 Domestique Contributors, "
                   "lizenziert unter Apache-2.0. Von Kellerkind konvertiert, umbenannt und mit deutschen "
                   "Texthinweisen versehen.",
}


def f(el: ET.Element, name: str, default: float | None = None) -> float | None:
    v = el.get(name)
    if v is None:
        # Zwift-Dateien schreiben Attribute uneinheitlich groß/klein
        for k, val in el.attrib.items():
            if k.lower() == name.lower():
                v = val
                break
    if v is None:
        return default
    try:
        return float(v)
    except ValueError:
        return default


def parse(path: Path) -> list[dict] | None:
    root = ET.parse(path).getroot()
    wk = root.find("workout")
    if wk is None:
        return None
    segs: list[dict] = []

    def seg(d, a, b, cad=None):
        if d is None or d <= 0:
            return
        segs.append({"durationSec": int(round(d)), "powerStart": a, "powerEnd": b, "cadence": cad})

    for el in wk:
        tag = el.tag
        cad = f(el, "Cadence")
        if tag in ("Warmup", "Cooldown", "Ramp"):
            seg(f(el, "Duration"), f(el, "PowerLow"), f(el, "PowerHigh"), cad)
        elif tag == "SteadyState":
            p = f(el, "Power")
            seg(f(el, "Duration"), p, p, cad)
        elif tag == "IntervalsT":
            n = int(f(el, "Repeat", 1) or 1)
            on, off = f(el, "OnDuration"), f(el, "OffDuration")
            pon, poff = f(el, "OnPower"), f(el, "OffPower")
            cad_rest = f(el, "CadenceResting")
            for _ in range(n):
                seg(on, pon, pon, cad)
                seg(off, poff, poff, cad_rest)
        elif tag == "FreeRide":
            seg(f(el, "Duration"), None, None, cad)
        else:
            return None  # unbekanntes Element: lieber weglassen
    # identische Nachbarn zusammenfassen
    merged: list[dict] = []
    for s in segs:
        if (merged and s["powerStart"] == s["powerEnd"] and merged[-1]["powerStart"] == merged[-1]["powerEnd"]
                and s["powerStart"] == merged[-1]["powerStart"] and s["cadence"] == merged[-1]["cadence"]):
            merged[-1]["durationSec"] += s["durationSec"]
        else:
            merged.append(dict(s))
    return merged


def valid(segs: list[dict]) -> bool:
    total = sum(s["durationSec"] for s in segs)
    if not 15 * 60 <= total <= 5 * 3600:
        return False
    free = sum(s["durationSec"] for s in segs if s["powerStart"] is None)
    if free > 0.3 * total:
        return False
    for s in segs:
        for p in (s["powerStart"], s["powerEnd"]):
            if p is not None and not (wl.finite(p) and 0.2 <= p <= 3.0):
                return False
        a = wl.seg_avg(s)
        if a is not None and a > 1.5 and s["durationSec"] > 120:
            return False
        if a is not None and a > 1.2 and s["durationSec"] > 600:
            return False
    return True


def classify(segs: list[dict]) -> str:
    work = [s for s in segs if s["kind"] == "work"]
    if not work:
        main = max((s for s in segs if s["powerStart"] is not None), key=lambda s: s["durationSec"])
        return "recovery" if wl.seg_avg(main) < 0.6 else "endurance"
    # Over-Under: zusammenhängende Läufe, die nur aus Segmenten knapp unter
    # (82–99 %) und knapp über (101–125 %) der Schwelle im Wechsel bestehen
    ou_time = 0
    run: list[dict] = []
    for s in segs + [{"kind": "end"}]:
        if s["kind"] == "work":
            run.append(s)
            continue
        if len(run) >= 4:
            ps = [wl.seg_avg(x) for x in run]
            sides = ["U" if 0.82 <= p < 0.99 else ("O" if 1.01 < p <= 1.25 else "X") for p in ps]
            if "X" not in sides and all(x != y for x, y in zip(sides, sides[1:])):
                ou_time += sum(x["durationSec"] for x in run)
        run = []
    if ou_time >= 0.5 * sum(s["durationSec"] for s in work):
        return "overunder"
    stress = Counter()
    for s in work:
        stress[wl.zone_of(wl.seg_avg(s))] += s["durationSec"] * wl.seg_avg(s) ** 4
    return stress.most_common(1)[0][0]


def structure(segs: list[dict], cat: str) -> tuple[str, str]:
    """(Kurzform für den Namen, Langform für die Beschreibung)"""
    work = [(i, s) for i, s in enumerate(segs) if s["kind"] == "work"]
    if not work:
        main = max((s for s in segs if s["powerStart"] is not None), key=lambda s: s["durationSec"])
        return (wl.pct(wl.seg_avg(main)), f"{wl.fmt_dur(main['durationSec'])} bei {wl.pct(wl.seg_avg(main))}")
    keys = [(s["durationSec"], round(wl.seg_avg(s), 2)) for _, s in work]
    if cat == "overunder":
        c = Counter(keys)
        (d1, p1), (d2, p2) = [k for k, _ in c.most_common(2)] if len(c) >= 2 else (keys[0], keys[0])
        hi, lo = ((d1, p1), (d2, p2)) if p1 > p2 else ((d2, p2), (d1, p1))
        n = sum(1 for k in keys if k == hi)
        short = f"{n}× {wl.fmt_dur(lo[0])}/{wl.fmt_dur(hi[0])}"
        return short, f"{n}× Wechsel {wl.fmt_dur(lo[0])} bei {wl.pct(lo[1])} / {wl.fmt_dur(hi[0])} bei {wl.pct(hi[1])}"
    if cat in ("recovery", "endurance"):
        main = max((s for _, s in work), key=lambda s: s["durationSec"])
        return (wl.pct(wl.seg_avg(main)), f"{wl.fmt_dur(sum(s['durationSec'] for _, s in work))} bei {wl.pct(wl.seg_avg(main))}")
    if len(set(keys)) == 1:
        d, p = keys[0]
        n = len(keys)
        rec = ""
        if n > 1:
            i0, i1 = work[0][0], work[1][0]
            gap = sum(segs[j]["durationSec"] for j in range(i0 + 1, i1))
            if gap:
                rec = f" mit {wl.fmt_dur(gap)} Pause"
        if n == 1:
            return f"{wl.fmt_dur(d)}", f"{wl.fmt_dur(d)} bei {wl.pct(p)}"
        return f"{n}×{wl.fmt_dur(d)}", f"{n} × {wl.fmt_dur(d)} bei {wl.pct(p)}{rec}"
    durs = [k[0] for k in keys]
    pows = [k[1] for k in keys]
    hard = sum(d for d in durs)
    lo, hi = min(pows), max(pows)
    rng = wl.pct(lo) if lo == hi else f"{round(lo * 100)}–{wl.pct(hi)}"
    peak = durs.index(max(durs))
    if len(set(durs)) >= 3 and durs[:peak + 1] == sorted(durs[:peak + 1]) \
            and durs[peak:] == sorted(durs[peak:], reverse=True) and 0 < peak < len(durs) - 1:
        return "Pyramide", f"Pyramide aus {len(durs)} Intervallen bei {rng}, zusammen {wl.fmt_dur(hard)}"
    if len(set(pows)) >= 3 and (pows == sorted(pows) or pows == sorted(pows, reverse=True)):
        return "Leiter", f"Leiter aus {len(durs)} Stufen von {wl.pct(pows[0])} bis {wl.pct(pows[-1])}, zusammen {wl.fmt_dur(hard)}"
    c = Counter(keys)
    (d, p), cnt = c.most_common(1)[0]
    if cnt >= 2 and cnt * d >= 0.6 * hard:
        return f"{cnt}×{wl.fmt_dur(d)}", f"{cnt} × {wl.fmt_dur(d)} bei {wl.pct(p)} plus weitere Intervalle, zusammen {wl.fmt_dur(hard)} bei {rng}"
    return "Mix", f"{len(durs)} Intervalle bei {rng}, zusammen {wl.fmt_dur(hard)}"


def slug(s: str) -> str:
    s = s.lower().replace("×", "x").replace("ä", "ae").replace("ö", "oe").replace("ü", "ue")
    return re.sub(r"[^a-z0-9]+", "-", s).strip("-")


def main() -> int:
    src = Path(sys.argv[1])
    files = sorted(src.glob("*.zwo"), key=lambda p: (("_v" in p.stem), p.name))
    stats = Counter()
    seen: set[str] = set()
    out = []
    for p in files:
        stats["gelesen"] += 1
        if p.stem.startswith("ftp_test") or "ramp_test" in p.stem:
            stats["FTP-Test übersprungen"] += 1
            continue
        try:
            segs = parse(p)
        except ET.ParseError:
            segs = None
        if not segs or not valid(segs):
            stats["ungültig"] += 1
            continue
        wl.label_kinds(segs)
        cat = classify(segs)
        short, long_ = structure(segs, cat)
        total = sum(s["durationSec"] for s in segs)
        mins = round(total / 60)
        name = f"{wl.CATEGORIES[cat]} {short} ({mins} min)"
        key = f"{cat}|{short}|{round(total / 300)}"
        if key in seen:
            stats["Dublette"] += 1
            continue
        seen.add(key)
        tss, if_ = wl.load_metrics(segs)
        w = {
            "id": "dq-" + slug(f"{cat} {short} {mins}"),
            "name": name,
            "category": cat,
            "structure": long_,
            "durationSec": total,
            "tss": tss,
            "intensityFactor": if_,
            "segments": [wl.round_seg(s) for s in segs],
            "sourceFile": p.name,
        }
        w["description"] = wl.describe(w)
        w["cues"] = wl.make_cues(w)
        del w["structure"]
        out.append(w)
        stats["übernommen"] += 1
    ids = Counter(w["id"] for w in out)
    assert max(ids.values()) == 1, [k for k, v in ids.items() if v > 1][:5]
    order = list(wl.CATEGORIES)
    out.sort(key=lambda w: (order.index(w["category"]), w["durationSec"], w["name"]))
    doc = {"formatVersion": 1, "source": SOURCE, "workouts": out}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    for k, v in stats.items():
        print(f"{k:24s} {v}")
    print("Kategorien:", dict(Counter(w["category"] for w in out)))
    print(f"{OUT}: {OUT.stat().st_size / 1e6:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
