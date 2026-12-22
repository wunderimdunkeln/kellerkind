"""Gemeinsame Bausteine für die Workout-Bibliothek von Kellerkind.

Format (Version 1), eine Datei pro Quelle unter assets/workouts/:

{
  "formatVersion": 1,
  "source": {"name", "url", "license", "attribution"},
  "workouts": [
    {
      "id": "dq-threshold-3x12-65",
      "name": "Schwelle 3×12 min",
      "category": "threshold",        # siehe CATEGORIES
      "description": "…",             # deutscher Fließtext
      "durationSec": 3900,
      "tss": 72, "intensityFactor": 0.83,
      "segments": [
        {"durationSec": 720, "powerStart": 0.5, "powerEnd": 0.75,
         "kind": "warmup", "cadence": 90}
      ],
      "cues": [ {"atSec": 0, "text": "…", "durationSec": 10} ]
    }
  ]
}

Leistung ist immer ein Anteil der FTP (1.0 = 100 %). powerStart == powerEnd
heißt konstante Leistung, sonst lineare Rampe. powerStart null heißt freie
Fahrt (kein ERG). kind: warmup, work, recovery, cooldown, free.
"""
from __future__ import annotations

import hashlib
import math

CATEGORIES = {
    "recovery": "Regeneration",
    "endurance": "Grundlage",
    "tempo": "Tempo",
    "sweetspot": "Sweet Spot",
    "threshold": "Schwelle",
    "overunder": "Over-Under",
    "vo2max": "VO2max",
    "anaerobic": "Anaerob",
    "sprint": "Sprint",
    "test": "FTP-Test",
}

PURPOSE = {
    "recovery": "Lockeres Kurbeln fördert die Durchblutung und beschleunigt die Erholung, ohne neue Ermüdung zu erzeugen.",
    "endurance": "Grundlagenausdauer: baut Mitochondrien und Kapillaren auf und verbessert den Fettstoffwechsel. Das Fundament für alles andere.",
    "tempo": "Tempo trainiert die muskuläre Ausdauer knapp unterhalb des Sweet Spots. Zügig, aber gut kontrollierbar.",
    "sweetspot": "Sweet Spot liegt bei etwa 88–94 % FTP: viel Trainingsreiz für die Schwelle bei überschaubarer Ermüdung.",
    "threshold": "Schwellentraining hebt direkt deine FTP an. Gleichmäßig fahren ist hier wichtiger als Heldentaten.",
    "overunder": "Over-Unders wechseln knapp über und unter der Schwelle. Du lernst, Laktat unter Last wieder abzubauen, wie bei Tempowechseln im Rennen.",
    "vo2max": "VO2max-Intervalle steigern deine maximale Sauerstoffaufnahme, den Motor hinter allen Leistungen über der Schwelle.",
    "anaerobic": "Anaerobe Intervalle verbessern deine Kapazität für kurze, sehr harte Antritte und Attacken.",
    "sprint": "Sprinttraining schult die neuromuskuläre Kraft und Explosivität. Volle Erholung zwischen den Sprints ist Pflicht.",
    "test": "Ein FTP-Test zeigt, wo du gerade stehst. Danach passen alle Trainingsbereiche wieder zu dir.",
}

WORK_TIPS = {
    "tempo": [
        "Gleichmäßig treten, Oberkörper ruhig halten.",
        "Atme tief in den Bauch, das Tempo soll sich zügig, aber kontrolliert anfühlen.",
        "Trittfrequenz um 85–95 U/min, runder Tritt.",
        "Guter Moment, um einen Schluck zu trinken.",
    ],
    "sweetspot": [
        "Unangenehm, aber machbar: genau so soll es sich anfühlen.",
        "Schultern locker lassen, Hände entspannt am Lenker.",
        "Konzentrier dich auf einen gleichmäßigen Druck über die ganze Kurbelumdrehung.",
        "Trittfrequenz 85–95 U/min, kleine Schlucke trinken.",
    ],
    "threshold": [
        "Ruhig und rhythmisch atmen. Nicht über-pacen, der ERG-Modus hält die Leistung.",
        "Das ist deine Stundenleistung. Fokus nach innen, Minute für Minute.",
        "Kopf runter, Blick auf die nächste Minute, nicht auf das Ende.",
        "Halte die Trittfrequenz stabil, das macht die Last erträglicher.",
    ],
    "overunder": [
        "Over-Phase: die Beine brennen, bleib trotzdem sitzen und rund.",
        "Under-Phase: nicht ausruhen, sondern Laktat abbauen, während du weiter Druck machst.",
        "Die Wechsel sind der Trainingsreiz. Bleib bei jedem Wechsel konzentriert.",
    ],
    "vo2max": [
        "Hohe Trittfrequenz, 95–105 U/min, das schont die Muskeln.",
        "Atmung darf jetzt schwer werden. Durchziehen!",
        "Die zweite Hälfte ist der eigentliche Reiz. Bleib dran!",
        "Lockere Schultern, die Kraft kommt aus den Beinen.",
    ],
    "anaerobic": [
        "Kurz und knackig: volle Konzentration auf diese Sekunden.",
        "Hohe Trittfrequenz, explosiv, aber sitzend.",
        "Beißen! Gleich ist Pause.",
    ],
    "sprint": [
        "Volle Power! Raus aus dem Sattel, wenn du magst.",
        "Explosiv antreten, Oberkörper stabil.",
        "Maximal! Jede Umdrehung zählt.",
    ],
    "endurance": [
        "Locker im Grundlagenbereich: du solltest dich noch unterhalten können.",
        "Gute Phase für das Video im Hintergrund. Einfach rollen lassen.",
        "Regelmäßig trinken, bei längeren Einheiten auch essen.",
        "Runder Tritt, 85–95 U/min.",
    ],
}
WORK_TIPS["test"] = [
    "Teil dir die Kraft ein: lieber vorsichtig beginnen und am Ende steigern.",
    "Fokus! Atmung kontrollieren, Oberkörper ruhig.",
    "Nicht aufgeben, auch wenn es weh tut. Das Ergebnis lohnt sich.",
]
WORK_TIPS["recovery"] = WORK_TIPS["endurance"]

HALFWAY = [
    "Halbzeit! Du hast schon die Hälfte geschafft.",
    "Die Hälfte ist rum. Weiter so gleichmäßig!",
    "Halbzeit: kurz Haltung checken, Schultern runter, weiter.",
]
RECOVERY_TIPS = [
    "Erholung: locker kurbeln und trinken.",
    "Durchatmen, Beine lockern, kurz die Hände ausschütteln.",
    "Pause aktiv nutzen: leicht weitertreten, Puls sinken lassen.",
    "Gut gemacht. Schluck trinken und für das nächste Intervall sammeln.",
]
LAST_REP = [
    "Letztes Intervall! Jetzt noch einmal alles, was sauber geht.",
    "Das letzte! Danach ist der harte Teil geschafft.",
    "Endspurt: das ist das letzte Intervall.",
]


def pick(pool: list[str], *seed: object) -> str:
    h = hashlib.sha1("|".join(map(str, seed)).encode()).digest()
    return pool[h[0] % len(pool)]


def fmt_dur(sec: int) -> str:
    if sec < 60:
        return f"{sec} s"
    if sec % 60 == 0:
        m = sec // 60
        if m >= 60 and m % 60 == 0:
            return f"{m // 60} h"
        return f"{m} min"
    m, s = divmod(sec, 60)
    if s == 30:
        return f"{m},5 min"
    return f"{m}:{s:02d} min"


def pct(p: float) -> str:
    return f"{round(p * 100)} %"


def zone_of(p: float) -> str:
    if p < 0.56:
        return "recovery"
    if p < 0.76:
        return "endurance"
    if p < 0.88:
        return "tempo"
    if p < 0.95:
        return "sweetspot"
    if p < 1.06:
        return "threshold"
    if p < 1.21:
        return "vo2max"
    if p < 1.6:
        return "anaerobic"
    return "sprint"


def seg_avg(s: dict) -> float | None:
    if s["powerStart"] is None:
        return None
    return (s["powerStart"] + s["powerEnd"]) / 2


def power_series(segments: list[dict]) -> list[float]:
    out: list[float] = []
    for s in segments:
        d = s["durationSec"]
        a = s["powerStart"] if s["powerStart"] is not None else 0.6
        b = s["powerEnd"] if s["powerEnd"] is not None else 0.6
        for i in range(d):
            out.append(a + (b - a) * (i + 0.5) / d)
    return out


def load_metrics(segments: list[dict]) -> tuple[int, float]:
    """TSS und IF nach Coggan (normierte Leistung über 30-s-Mittel)."""
    ps = power_series(segments)
    n = len(ps)
    if n == 0:
        return 0, 0.0
    win = 30
    acc = 0.0
    run = sum(ps[:win])
    vals = []
    for i in range(win, n + 1):
        vals.append((run / win) ** 4)
        if i < n:
            run += ps[i] - ps[i - win]
    if not vals:
        vals = [(sum(ps) / n) ** 4]
    acc = sum(vals) / len(vals)
    np_ = acc ** 0.25
    tss = n / 3600 * np_ * np_ * 100
    return round(tss), round(np_, 2)


def profile(w: dict, step: int = 15) -> list[float]:
    """Leistungsverlauf in 15-s-Schritten, freie Fahrt als 60 %."""
    out: list[float] = []
    for s in w["segments"]:
        a = s["powerStart"] if s["powerStart"] is not None else 0.6
        b = s["powerEnd"] if s["powerEnd"] is not None else 0.6
        n = max(1, round(s["durationSec"] / step))
        out += [a + (b - a) * (i + 0.5) / n for i in range(n)]
    return out


def core(w: dict) -> list[tuple[int, float | None]]:
    """Hauptteil: alles vom ersten bis zum letzten Arbeits- oder Freifahrt-Segment."""
    segs = w["segments"]
    idx = [i for i, x in enumerate(segs) if x["kind"] in ("work", "free")]
    if not idx:
        return []
    return [(x["durationSec"], seg_avg(x)) for x in segs[idx[0]:idx[-1] + 1]]


def same_core(a: list, b: list) -> bool:
    if not a or len(a) != len(b):
        return False
    for (da, pa), (db, pb) in zip(a, b):
        if abs(da - db) > max(15, 0.1 * max(da, db)):
            return False
        if (pa is None) != (pb is None) or (pa is not None and abs(pa - pb) > 0.03):
            return False
    return True


# Dublette heißt: für Fahrerinnen und Fahrer praktisch dasselbe Workout.
# Entweder gleicher Hauptteil (Dauer je Segment ±10 %, Leistung ±3 % FTP)
# bei höchstens 10 Minuten Unterschied in der Gesamtdauer, oder ein fast
# gleicher Leistungsverlauf (im Mittel unter 2,5 % FTP Abstand, höchstens
# 5 Minuten Unterschied), was vor allem gleichmäßige Grundlagenfahrten trifft.
DUP_CORE_DIFF_SEC = 600
DUP_PROFILE_DIFF_SEC = 300
DUP_MAX_DIST = 0.025


def is_duplicate(a: dict, b: dict) -> bool:
    diff = abs(a["durationSec"] - b["durationSec"])
    if diff > DUP_CORE_DIFF_SEC:
        return False
    ca = a.get("_core") if "_core" in a else core(a)
    cb = b.get("_core") if "_core" in b else core(b)
    if len(ca) > 1 and same_core(ca, cb):
        return True
    if diff > DUP_PROFILE_DIFF_SEC:
        return False
    x = a.get("_profile") or profile(a)
    y = b.get("_profile") or profile(b)
    n = max(len(x), len(y))
    x = x + [0.45] * (n - len(x))
    y = y + [0.45] * (n - len(y))
    return sum(abs(p - q) for p, q in zip(x, y)) / n < DUP_MAX_DIST


class DupIndex:
    """Sammelt behaltene Workouts und findet Dubletten neuer Kandidaten."""

    def __init__(self, workouts: list[dict] = ()):
        self.items: list[dict] = []
        for w in workouts:
            self.add(w)

    def add(self, w: dict) -> None:
        self.items.append({"id": w["id"], "name": w["name"], "durationSec": w["durationSec"],
                           "_core": core(w), "_profile": profile(w)})

    def find(self, w: dict) -> dict | None:
        probe = {**w, "_core": core(w), "_profile": profile(w)}
        for k in self.items:
            if is_duplicate(probe, k):
                return k
        return None


def is_hard(s: dict) -> bool:
    a = seg_avg(s)
    return a is not None and a >= 0.76 and s["kind"] not in ("warmup", "cooldown")


def label_kinds(segments: list[dict]) -> None:
    """Markiert Aufwärmen/Ausrollen/Arbeit/Erholung anhand der Struktur."""
    hard_idx = [i for i, s in enumerate(segments)
                if seg_avg(s) is not None and seg_avg(s) >= 0.76 and s["powerStart"] == s["powerEnd"]]
    # Rampen dürfen auch harte Arbeit sein (z. B. Rampentest), wenn sie hoch enden
    hard_idx += [i for i, s in enumerate(segments)
                 if s["powerStart"] is not None and s["powerStart"] != s["powerEnd"]
                 and min(s["powerStart"], s["powerEnd"]) >= 0.76]
    hard_idx.sort()
    first = hard_idx[0] if hard_idx else len(segments)
    last = hard_idx[-1] if hard_idx else -1
    for i, s in enumerate(segments):
        if s["powerStart"] is None:
            s["kind"] = "free"
        elif i in hard_idx:
            s["kind"] = "work"
        elif i < first:
            s["kind"] = "warmup"
        elif i > last:
            s["kind"] = "cooldown"
        else:
            s["kind"] = "recovery"
    if not hard_idx:
        # reine Grundlagen-/Regenerationsfahrt: längster Block ist die Arbeit
        cands = [i for i, s in enumerate(segments) if s["powerStart"] is not None]
        if cands:
            # konstante Blöcke vor Rampen, sonst gewinnt eine lange Aufwärmrampe
            steady = [i for i in cands if segments[i]["powerStart"] == segments[i]["powerEnd"]] or cands
            main = max(steady, key=lambda i: segments[i]["durationSec"])
            for i in cands:
                segments[i]["kind"] = "warmup" if i < main else ("cooldown" if i > main else "work")
            # gleich hohe Nachbarn gehören zur Arbeit
            mp = seg_avg(segments[main])
            for i in cands:
                if abs(seg_avg(segments[i]) - mp) < 0.03 and segments[i]["powerStart"] == segments[i]["powerEnd"]:
                    segments[i]["kind"] = "work"


def make_cues(w: dict) -> list[dict]:
    """Deutsche Texthinweise aus der Struktur erzeugen."""
    segs = w["segments"]
    cat = w["category"]
    wid = w["id"]
    cues: list[dict] = []

    def add(at: int, text: str, dur: int = 10) -> None:
        cues.append({"atSec": max(0, at), "text": text, "durationSec": dur})

    starts = []
    t = 0
    for s in segs:
        starts.append(t)
        t += s["durationSec"]
    total = t

    work = [i for i, s in enumerate(segs) if s["kind"] == "work"]
    # Blöcke: direkt aufeinanderfolgende harte Segmente (Over-Under) sowie kurze
    # Wiederholungen (< 60 s) mit kurzer Pause werden zu einem Block zusammengefasst
    blocks: list[list[int]] = []
    cur: list[int] = []
    for i in work:
        if cur:
            gap = sum(segs[j]["durationSec"] for j in range(cur[-1] + 1, i))
            short = segs[i]["durationSec"] < 60 and segs[cur[-1]]["durationSec"] < 60
            if gap == 0 or (short and gap < 120):
                cur.append(i)
                continue
            blocks.append(cur)
        cur = [i]
    if cur:
        blocks.append(cur)

    intro = f"Willkommen zu „{w['name']}“. {PURPOSE.get(cat, '')}"
    add(0, intro, 15)
    if segs and segs[0]["kind"] == "warmup":
        add(20, f"Ruhig einrollen. Das Aufwärmen dauert {fmt_dur(sum(s['durationSec'] for s in segs if s['kind'] == 'warmup'))}.", 10)

    nblocks = len(blocks)
    for bi, blk in enumerate(blocks):
        first = blk[0]
        s0 = segs[first]
        st = starts[first]
        zone = zone_of(seg_avg(s0))
        if cat in ("overunder", "test"):
            zone = cat
        tips = WORK_TIPS.get(zone, WORK_TIPS["threshold"])
        label = f"{bi + 1}/{nblocks}" if nblocks > 1 else ""
        if st >= 15:
            if len(blk) > 1:
                add(st - 10, f"In 10 Sekunden geht's los: {block_desc(segs, blk)}.", 8)
            else:
                add(st - 10, f"In 10 Sekunden: {fmt_dur(s0['durationSec'])} bei {pct(seg_avg(s0))}.", 8)
        last = bi == nblocks - 1 and nblocks > 2
        head = pick(LAST_REP, wid, bi) if last else (f"Intervall {label}: " if label else "Los geht's: ")
        if last:
            add(st, head, 8)
            if s0["durationSec"] >= 30:
                add(st + 8, pick(tips, wid, bi, "t"), 10)
        else:
            if len(blk) > 1:
                add(st, f"{head}{block_desc(segs, blk)}. {pick(tips, wid, bi)}", 12)
            else:
                add(st, f"{head}{pct(seg_avg(s0))} für {fmt_dur(s0['durationSec'])}. {pick(tips, wid, bi)}", 12)
        contiguous = all(b == a + 1 for a, b in zip(blk, blk[1:]))
        if contiguous and len(blk) > 1:
            for j in blk[1:]:
                p = seg_avg(segs[j])
                if segs[j]["durationSec"] < 15:
                    continue
                if cat == "overunder":
                    word = "Über der Schwelle" if p > 1.0 else "Unter der Schwelle"
                    add(starts[j], f"{word}: {pct(p)} für {fmt_dur(segs[j]['durationSec'])}.", 5)
                else:
                    add(starts[j], f"Weiter mit {pct(p)} für {fmt_dur(segs[j]['durationSec'])}.", 5)
        elif len(blk) > 3:
            mid = blk[len(blk) // 2]
            add(starts[mid], f"Halbzeit im Block, noch {len(blk) - len(blk) // 2} Wiederholungen.", 6)
            add(starts[blk[-1]], "Letzte Wiederholung in diesem Block!", 6)
        if len(blk) == 1 and s0["durationSec"] >= 240:
            add(st + s0["durationSec"] // 2, pick(HALFWAY, wid, bi), 8)
        if len(blk) == 1 and s0["durationSec"] >= 600:
            add(st + s0["durationSec"] - 60, "Noch eine Minute! Halte die Leistung bis zum Schluss.", 8)
        # Erholung nach dem Block
        after = blk[-1] + 1
        if after < len(segs) and segs[after]["kind"] == "recovery" and segs[after]["durationSec"] >= 90:
            add(starts[after] + 3, pick(RECOVERY_TIPS, wid, bi, "r"), 10)

    for i, s in enumerate(segs):
        if s["kind"] == "free":
            add(starts[i], f"Freie Fahrt für {fmt_dur(s['durationSec'])}: der Trainer gibt keine Leistung vor, fahr nach Gefühl.", 12)

    cd = [i for i, s in enumerate(segs) if s["kind"] == "cooldown"]
    if cd and work:
        add(starts[cd[0]], "Geschafft! Jetzt locker ausrollen und die Beine lockern.", 12)
    if total > 90:
        add(total - 30, "Noch 30 Sekunden. Starke Leistung heute!", 10)

    cues.sort(key=lambda c: c["atSec"])
    # Überlappungen vermeiden: ein Hinweis endet spätestens, wenn der nächste beginnt
    dedup: list[dict] = []
    for c in cues:
        if dedup and c["atSec"] <= dedup[-1]["atSec"]:
            c["atSec"] = dedup[-1]["atSec"] + 2
        dedup.append(c)
    for a, b in zip(dedup, dedup[1:]):
        a["durationSec"] = max(2, min(a["durationSec"], b["atSec"] - a["atSec"]))
    return [c for c in dedup if c["atSec"] < total]


def block_desc(segs: list[dict], blk: list[int]) -> str:
    s0 = segs[blk[0]]
    if all(b == a + 1 for a, b in zip(blk, blk[1:])):
        tot = sum(segs[j]["durationSec"] for j in blk)
        lo = min(seg_avg(segs[j]) for j in blk)
        hi = max(seg_avg(segs[j]) for j in blk)
        return f"{fmt_dur(tot)} im Wechsel zwischen {pct(lo)} und {pct(hi)}"
    return f"{len(blk)} × {fmt_dur(s0['durationSec'])} bei {pct(seg_avg(s0))}"


def describe(w: dict) -> str:
    segs = w["segments"]
    parts = []
    wu = sum(s["durationSec"] for s in segs if s["kind"] == "warmup")
    cd = sum(s["durationSec"] for s in segs if s["kind"] == "cooldown")
    if wu:
        parts.append(f"{fmt_dur(wu)} Aufwärmen")
    main = w.get("structure")
    if main:
        parts.append(f"Hauptteil {main}")
    if cd:
        parts.append(f"{fmt_dur(cd)} Ausrollen")
    s = ", ".join(parts)
    return f"{PURPOSE.get(w['category'], '')} Ablauf: {s}." if s else PURPOSE.get(w["category"], "")


def round_seg(s: dict) -> dict:
    out = {"durationSec": int(s["durationSec"]),
           "powerStart": None if s["powerStart"] is None else round(s["powerStart"], 3),
           "powerEnd": None if s["powerEnd"] is None else round(s["powerEnd"], 3),
           "kind": s["kind"]}
    if s.get("cadence"):
        out["cadence"] = int(s["cadence"])
    return out


def finite(x: float) -> bool:
    return isinstance(x, (int, float)) and math.isfinite(x)
