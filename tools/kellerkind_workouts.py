#!/usr/bin/env python3
"""Eigene Klassiker von Kellerkind mit handgeschriebenen Texthinweisen.

    python3 -I tools/kellerkind_workouts.py

Schreibt assets/workouts/kellerkind.json. Die Intervallstrukturen sind
bekannte Trainingsprotokolle aus der Sportwissenschaft (Coggan-Zonen,
Helgerud 4×4, Rønnestad 30/15, Billat 30/30, Tabata). Namen, Texte und
Hinweise sind eigene Arbeit des Kellerkind-Projekts.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import workoutlib as wl  # noqa: E402

OUT = Path(__file__).resolve().parents[1] / "assets" / "workouts" / "kellerkind.json"

SOURCE = {
    "name": "Kellerkind",
    "url": "https://github.com/wunderimdunkeln/kellerkind",
    "license": "Projektlizenz",
    "attribution": "Eigene Workouts des Kellerkind-Projekts.",
}


class W:
    def __init__(self, id_: str, name: str, category: str, description: str):
        self.w = {"id": "kk-" + id_, "name": name, "category": category, "description": description}
        self.segs: list[dict] = []
        self.cues: list[dict] = []
        self.t = 0

    def seg(self, dur, a, b=None, kind="work", cad=None, cues=()):
        b = a if b is None else b
        s = {"durationSec": dur, "powerStart": a, "powerEnd": b, "kind": kind}
        if cad:
            s["cadence"] = cad
        self.segs.append(s)
        for off, text, *d in cues:
            at = self.t + (off if off >= 0 else dur + off)
            self.cues.append({"atSec": at, "text": text, "durationSec": d[0] if d else 10})
        self.t += dur
        return self

    def warmup(self, dur=600, lo=0.45, hi=0.75, cues=()):
        return self.seg(dur, lo, hi, "warmup", cues=cues)

    def cooldown(self, dur=600, hi=0.6, lo=0.4, cues=()):
        return self.seg(dur, hi, lo, "cooldown", cues=cues)

    def rec(self, dur, p=0.5, cues=()):
        return self.seg(dur, p, p, "recovery", cues=cues)

    def free(self, dur, cues=()):
        self.segs.append({"durationSec": dur, "powerStart": None, "powerEnd": None, "kind": "free"})
        for off, text, *d in cues:
            self.cues.append({"atSec": self.t + (off if off >= 0 else dur + off), "text": text,
                              "durationSec": d[0] if d else 10})
        self.t += dur
        return self

    def build(self) -> dict:
        self.cues.sort(key=lambda c: c["atSec"])
        for a, b in zip(self.cues, self.cues[1:]):
            assert b["atSec"] > a["atSec"], (self.w["id"], a, b)
            a["durationSec"] = max(2, min(a["durationSec"], b["atSec"] - a["atSec"]))
        tss, if_ = wl.load_metrics(self.segs)
        return {**self.w, "durationSec": self.t, "tss": tss, "intensityFactor": if_,
                "segments": self.segs, "cues": self.cues}


STD_WARMUP = [
    (0, "Willkommen im Keller! Ruhig einrollen, die ersten Minuten sind zum Ankommen da.", 12),
    (180, "Trinkflasche griffbereit? Handtuch da? Ventilator an? Dann kann's gleich richtig losgehen.", 12),
    (-60, "Noch eine Minute Aufwärmen. Setz dich gut hin und lockere die Schultern.", 10),
]


def workouts() -> list[dict]:
    out = []

    # --- Tests -----------------------------------------------------------
    w = W("rampentest", "Rampentest", "test",
          "Der schnellste Weg zu deiner FTP: jede Minute steigt die Leistung um etwa 6 % deiner aktuellen FTP, "
          "bis du die Trittfrequenz nicht mehr halten kannst. Deine neue FTP liegt bei rund 75 % der höchsten "
          "Minutenleistung. Du beendest den Test selbst, wenn nichts mehr geht.")
    w.warmup(300, 0.4, 0.5, cues=[
        (0, "Rampentest: Heute gibt es keine Strategie, nur durchhalten. Fahr dich in den ersten 5 Minuten locker ein.", 12),
        (-30, "Gleich startet die Rampe. Ab jetzt wird es jede Minute etwas schwerer.", 10)])
    p = 0.5
    i = 1
    while p <= 1.75:
        cues = [(0, f"Stufe {i}: {wl.pct(p)}.", 5)]
        if i == 1:
            cues = [(0, "Stufe 1. Die ersten Stufen sind locker, spar dir die Kraft.", 8)]
        elif p >= 1.0 and p < 1.06:
            cues = [(0, f"Stufe {i}: {wl.pct(p)}, du bist jetzt an deiner alten FTP. Ab hier zählt jede Minute!", 8)]
        elif p >= 1.2:
            cues = [(0, f"Stufe {i}: {wl.pct(p)}! Trittfrequenz hoch halten, jede Stufe zählt.", 6)]
        w.seg(60, round(p, 3), kind="work", cues=cues)
        p += 0.0625
        i += 1
    w.cooldown(300, 0.45, 0.35, cues=[(0, "Fertig! Wenn du hier bist, hast du die Rampe ausgereizt. Locker ausrollen.", 12)])
    out.append(w.build())

    w = W("ftp-test-20", "20-Minuten-FTP-Test", "test",
          "Der klassische Test: nach gründlichem Aufwärmen und einem kurzen Vorbelastungsblock fährst du 20 Minuten "
          "so hart, wie du es gleichmäßig durchhalten kannst. Der Trainer gibt dabei keine Leistung vor. "
          "Deine FTP liegt bei etwa 95 % der 20-Minuten-Durchschnittsleistung.")
    w.warmup(600, 0.45, 0.7, cues=STD_WARMUP[:2])
    w.seg(180, 0.9, kind="work", cues=[(0, "Drei Minuten zügig, um den Motor auf Betriebstemperatur zu bringen.", 10)])
    w.rec(180, 0.5)
    w.seg(300, 1.1, kind="work", cues=[
        (0, "5 Minuten Vorbelastung bei 110 %: leert die schnellen Speicher, damit der Test ehrlich wird.", 12),
        (-30, "Noch 30 Sekunden, dann gibt's Erholung.", 8)])
    w.rec(600, 0.5, cues=[(5, "10 Minuten locker. Trinken, durchatmen, Kopf frei machen.", 12),
                          (-60, "Noch eine Minute bis zum Test. Konzentrier dich.", 10),
                          (-10, "Gleich geht's los. Der Trainer lässt dich jetzt frei fahren.", 8)])
    w.free(1200, cues=[
        (0, "Test läuft! Starte kontrolliert, etwas unter deinem Ziel. Die ersten 5 Minuten fühlen sich zu leicht an, das ist richtig.", 15),
        (300, "5 Minuten geschafft. Finde deinen Rhythmus und halte ihn.", 10),
        (600, "Halbzeit! Wenn du dich gut fühlst, leg ein paar Watt drauf.", 10),
        (900, "Noch 5 Minuten. Jetzt wird es hart, genau dafür bist du hier.", 10),
        (1080, "Zwei Minuten! Langsam steigern.", 8),
        (1140, "Letzte Minute: alles raus!", 8),
        (1170, "30 Sekunden! Volle Kraft!", 8)])
    w.cooldown(600, 0.5, 0.35, cues=[(0, "Geschafft! Merk dir deine 20-Minuten-Leistung: 95 % davon sind deine FTP.", 15)])
    out.append(w.build())

    # --- Regeneration und Grundlage -----------------------------------------
    w = W("regeneration-30", "Lockeres Ausrollen", "recovery",
          "30 Minuten ganz locker. Ideal am Tag nach einer harten Einheit oder einfach, um die Beine zu bewegen, "
          "während eine Serienfolge läuft.")
    w.seg(300, 0.4, 0.5, "warmup", cues=[(0, "Heute ist Erholung angesagt. Nichts beweisen, einfach rollen.", 12)])
    w.seg(1200, 0.5, kind="work", cad=90, cues=[
        (0, "Ganz locker bei 50 %. Wenn du schwitzt, ist es fast schon zu viel.", 12),
        (600, "Halbzeit. Lockere Beine, lockerer Kopf.", 8)])
    w.cooldown(300, 0.45, 0.35, cues=[(0, "Fast fertig. Morgen bist du wieder frisch.", 10)])
    out.append(w.build())

    for mins in (60, 90, 120, 180):
        main = mins * 60 - 900
        w = W(f"grundlage-{mins}", f"Grundlage mit Tritt-Drills ({mins} min)", "endurance",
              f"{mins} Minuten im Grundlagenbereich (65–72 %). Damit es nicht langweilig wird, kommen alle "
              "10 Minuten kurze Trittfrequenz-Übungen. Perfekt für ein Video nebenbei.")
        w.warmup(600, 0.45, 0.65, cues=[(0, "Grundlage heute: lang, ruhig, effektiv. Rein ins Video, wir melden uns zwischendurch.", 12)])
        blocks = main // 600
        rest = main - blocks * 600
        drills = [
            ("Drill: 1 Minute hohe Trittfrequenz, 100–110 U/min. Oberkörper ruhig!", 105),
            ("Drill: 1 Minute einbeinig betonen: konzentrier dich auf den rechten Fuß, dann wechseln.", 85),
            ("Drill: 1 Minute niedrige Trittfrequenz, 60–65 U/min. Kraftausdauer, sitzend.", 62),
            ("Drill: 1 Minute rund treten: denk an das Abstreifen von Schlamm am unteren Totpunkt.", 90),
        ]
        for b in range(blocks):
            text, cad = drills[b % len(drills)]
            w.seg(540, 0.7, kind="work", cues=[(0, wl.pick(wl.WORK_TIPS["endurance"], "gl", mins, b), 10)] if b else [
                (0, "Jetzt 70 %. Du solltest dich noch locker unterhalten können.", 10)])
            w.seg(60, 0.72, kind="work", cad=cad, cues=[(0, text, 12), (-5, "Und wieder normal treten.", 5)])
        if rest:
            w.seg(rest, 0.68, kind="work")
        w.cooldown(300, 0.55, 0.4, cues=[(0, "Stark! Grundlage ist das Fundament, heute hast du einen Stein draufgelegt.", 12)])
        out.append(w.build())

    # --- Tempo / Sweet Spot / Schwelle --------------------------------------
    w = W("tempo-2x20", "Tempo 2×20", "tempo",
          "Zwei lange Tempoblöcke bei 85 % FTP. Fordert die muskuläre Ausdauer, ohne dich zu zerstören.")
    w.warmup(600, cues=STD_WARMUP)
    for i in (1, 2):
        w.seg(1200, 0.85, kind="work", cad=90, cues=[
            (0, f"Block {i} von 2: 20 Minuten Tempo bei 85 %. Gleichmäßig und ruhig.", 12),
            (600, "Halbzeit im Block. Kurz trinken, Haltung checken.", 8),
            (-60, "Noch eine Minute!", 6)])
        if i == 1:
            w.rec(300, 0.55, cues=[(3, "5 Minuten locker. Gut gemacht!", 8)])
    w.cooldown(600, cues=[(0, "Fertig! 40 Minuten Tempo im Sack.", 10)])
    out.append(w.build())

    w = W("sweetspot-3x12", "Sweet Spot 3×12", "sweetspot",
          "Drei Blöcke à 12 Minuten bei 90 % FTP. Der effizienteste Weg, mit wenig Zeit die Schwelle zu heben.")
    w.warmup(600, cues=STD_WARMUP)
    for i in (1, 2, 3):
        cues = [(0, f"Block {i} von 3: 12 Minuten bei 90 %. " + ["Finde einen ruhigen Rhythmus.",
                                                                "Gleiches Spiel, du weißt jetzt, wie es sich anfühlt.",
                                                                "Der letzte! Den holst du dir."][i - 1], 12),
                (360, wl.pick(wl.HALFWAY, "ss", i), 8),
                (-30, "Noch 30 Sekunden.", 6)]
        w.seg(720, 0.9, kind="work", cad=90, cues=cues)
        if i < 3:
            w.rec(240, 0.55, cues=[(3, wl.RECOVERY_TIPS[i], 10)])
    w.cooldown(600, cues=[(0, "Sweet Spot erledigt! Locker ausrollen.", 10)])
    out.append(w.build())

    w = W("schwelle-2x20", "Schwelle 2×20", "threshold",
          "Der Klassiker schlechthin: zweimal 20 Minuten an der Schwelle (95–100 %). Hart, ehrlich, wirksam.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    for i in (1, 2):
        w.seg(1200, 0.97, kind="work", cad=92, cues=[
            (0, f"Block {i} von 2: 20 Minuten bei 97 %. " + ("Die ersten Minuten fühlen sich leicht an. Lass dich nicht täuschen."
                                                              if i == 1 else "Zweiter Durchgang. Jetzt zeigt sich, was du kannst."), 12),
            (300, "Ein Viertel geschafft. Ruhig atmen.", 8),
            (600, "Halbzeit! Lockere die Hände und den Kiefer.", 8),
            (900, "Noch 5 Minuten. Zähl die Minuten rückwärts.", 8),
            (-60, "Letzte Minute! Bring es nach Hause.", 8)])
        if i == 1:
            w.rec(300, 0.5, cues=[(3, "5 Minuten Pause. Trinken! Der zweite Block wird härter.", 10)])
    w.cooldown(600, cues=[(0, "2×20 geschafft! Respekt.", 10)])
    out.append(w.build())

    w = W("overunder-3x9", "Over-Under 3×9", "overunder",
          "Drei Blöcke à 9 Minuten im Wechsel aus 2 Minuten bei 95 % und 1 Minute bei 108 %. "
          "Trainiert den Laktatabbau unter Last, wie bei Attacken am Berg.")
    w.warmup(600, cues=STD_WARMUP)
    for i in (1, 2, 3):
        for j in range(3):
            w.seg(120, 0.95, kind="work", cues=[(0, f"Block {i}/3: Under, 95 %. Ruhig weiterdrücken." if j == 0
                                                 else "Under: 95 %. Nicht ausruhen, das Laktat abbauen, während du drückst.", 8)])
            w.seg(60, 1.08, kind="work", cad=95, cues=[(0, "Over: 108 %! Etwas schneller kurbeln.", 6)])
        if i < 3:
            w.rec(300, 0.5, cues=[(3, "5 Minuten Erholung. Gut gemacht!", 8)])
    w.cooldown(600, cues=[(0, "Over-Unders erledigt! Locker ausrollen.", 10)])
    out.append(w.build())

    # --- VO2max -------------------------------------------------------------
    w = W("helgerud-4x4", "4×4 nach Helgerud", "vo2max",
          "Vier Intervalle à 4 Minuten bei etwa 115 % FTP mit 3 Minuten aktiver Pause. Eines der am besten "
          "untersuchten Protokolle zur Steigerung der VO2max (Helgerud et al. 2007).")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    for i in range(1, 5):
        cues = [(0, f"Intervall {i} von 4: 4 Minuten bei 115 %. " + ["Hohe Trittfrequenz, 95–105 U/min.",
                                                                    "Die Atmung wird schnell schwer. Das ist gewollt.",
                                                                    "Mehr als die Hälfte geschafft. Durchziehen!",
                                                                    "Das letzte! Alles rein!"][i - 1], 12),
                (120, "Halbzeit im Intervall!", 6),
                (-30, "30 Sekunden!", 5)]
        w.seg(240, 1.15, kind="work", cad=100, cues=cues)
        if i < 4:
            w.rec(180, 0.5, cues=[(3, "Drei Minuten aktive Pause. Locker weiterkurbeln, nicht aufhören.", 10)])
    w.cooldown(600, cues=[(0, "4×4 geschafft! Dein Herz-Kreislauf-System sagt danke.", 12)])
    out.append(w.build())

    w = W("ronnestad-30-15", "Rønnestad 30/15", "vo2max",
          "Drei Serien à 13 × (30 s bei 120 % / 15 s bei 50 %). Die kurzen Pausen halten die Sauerstoffaufnahme "
          "hoch, so sammelst du viel Zeit nahe der VO2max (Rønnestad et al.).")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    for s in (1, 2, 3):
        for r in range(1, 14):
            cues = []
            if r == 1:
                cues.append((0, f"Serie {s} von 3: 13 × 30/15. Die ersten Wiederholungen fühlen sich leicht an.", 10))
            elif r == 7:
                cues.append((0, "Halbzeit in der Serie! Weiter so.", 6))
            elif r == 13:
                cues.append((0, "Letzte Wiederholung dieser Serie!", 6))
            w.seg(30, 1.2, kind="work", cad=100, cues=cues)
            w.rec(15, 0.5)
        if s < 3:
            w.rec(180, 0.5, cues=[(3, "3 Minuten Pause zwischen den Serien. Durchatmen, trinken.", 10)])
    w.cooldown(600, cues=[(0, "39 Wiederholungen! Locker ausrollen.", 10)])
    out.append(w.build())

    w = W("billat-30-30", "Billat 30/30", "vo2max",
          "Zwei Serien à 10 × (30 s bei 125 % / 30 s bei 55 %). Kurz und intensiv, ideal wenn wenig Zeit ist.")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    for s in (1, 2):
        for r in range(1, 11):
            cues = [(0, f"Serie {s}: 10 × 30/30 bei 125 %. Los!", 8)] if r == 1 else (
                [(0, "Letzte Wiederholung!", 5)] if r == 10 else [(0, f"{r}/10", 3)])
            w.seg(30, 1.25, kind="work", cad=100, cues=cues)
            w.rec(30, 0.55)
        if s == 1:
            w.rec(300, 0.5, cues=[(3, "5 Minuten Erholung. Gut gemacht!", 8)])
    w.cooldown(600, cues=[(0, "Fertig! Kurz, aber wirksam.", 10)])
    out.append(w.build())

    # --- Anaerob / Sprint -----------------------------------------------------
    w = W("tabata", "Tabata", "anaerobic",
          "Zwei Runden à 8 × (20 s bei 170 % / 10 s locker). Vier Minuten, die sich wie vierzig anfühlen.")
    w.warmup(720, 0.45, 0.8, cues=STD_WARMUP)
    w.seg(10, 1.3, kind="work", cues=[(0, "Kurzer Antritt zum Wachwerden.", 5)])
    w.rec(170, 0.5)
    for s in (1, 2):
        for r in range(1, 9):
            cues = [(0, f"Runde {s}: Tabata! 8 × 20 Sekunden. Vollgas!", 6)] if r == 1 else (
                [(0, "Die letzte! Alles!", 5)] if r == 8 else [(0, f"{r}/8", 3)])
            w.seg(20, 1.7, kind="work", cad=110, cues=cues)
            w.rec(10, 0.45)
        if s == 1:
            w.rec(360, 0.5, cues=[(3, "6 Minuten Pause. Du hast sie dir verdient.", 10)])
    w.cooldown(600, cues=[(0, "Überlebt! Locker ausrollen.", 10)])
    out.append(w.build())

    w = W("sprints-8x15", "Sprints 8×15 s", "sprint",
          "Acht maximale Sprints à 15 Sekunden mit vollständiger Erholung. Für Antritt und Spritzigkeit. "
          "Tipp: Im ERG-Modus ist die Zielleistung sehr hoch angesetzt, sprinte einfach so hart du kannst.")
    w.warmup(720, 0.45, 0.75, cues=STD_WARMUP)
    for i in range(1, 9):
        w.seg(15, 2.0, kind="work", cad=110, cues=[(0, f"Sprint {i} von 8! Maximal!", 6)])
        w.rec(225 if i < 8 else 120, 0.5, cues=[(3, "Voll erholen. Locker kurbeln.", 6), (-10, "Bereit machen!", 6)] if i < 8 else [])
    w.cooldown(600, cues=[(0, "Acht Sprints erledigt! Ausrollen.", 10)])
    out.append(w.build())

    w = W("openers", "Openers vor dem Rennen", "vo2max",
          "Kurze Aktivierung am Tag vor einem Rennen oder einer harten Ausfahrt: ein paar knackige Intervalle, "
          "aber ohne Ermüdung. Danach fühlst du dich frisch und spritzig.")
    w.warmup(600, 0.45, 0.7, cues=[(0, "Openers: heute geht's nicht ums Training, sondern ums Wachwerden.", 12)])
    w.seg(180, 0.9, kind="work", cues=[(0, "3 Minuten Sweet Spot zum Einstimmen.", 8)])
    w.rec(120, 0.5)
    for i in range(1, 4):
        w.seg(60, 1.2, kind="work", cad=100, cues=[(0, f"Intervall {i}/3: 1 Minute bei 120 %. Spritzig, nicht verbissen.", 8)])
        w.rec(120, 0.5)
    for i in range(1, 4):
        w.seg(10, 1.8, kind="work", cad=110, cues=[(0, f"Antritt {i}/3: 10 Sekunden!", 5)])
        w.rec(110, 0.5)
    w.cooldown(300, 0.55, 0.4, cues=[(0, "Die Beine sind wach. Viel Erfolg morgen!", 10)])
    out.append(w.build())

    # =====================================================================
    # Erweiterung Dezember 2026: weitere Standard-Workouts. Strukturen sind
    # allgemein bekannte Trainingsformen (Coggan-Zonen, Seiler 4×8, CTS,
    # Rønnestad, Billat), Namen und Texte eigene Arbeit.
    # =====================================================================
    out += more_workouts()
    return out


def reps(w: W, n: int, dur: int, p: float, rec: int, prec: float = 0.5, *, label: str = "Intervall",
         cad=None, tips=(), mid=None, last=None, rec_tips=None, end_rec=False):
    """n gleiche Intervalle mit Pausen und Standardhinweisen."""
    for i in range(1, n + 1):
        head = f"{label} {i} von {n}: {wl.fmt_dur(dur)} bei {wl.pct(p)}."
        tip = tips[(i - 1) % len(tips)] if tips else ""
        if i == n:
            tip = last or wl.pick(wl.LAST_REP, w.w["id"], i)
        cues = [(0, f"{head} {tip}".strip(), 12 if dur >= 120 else 6)]
        if dur >= 480:
            cues.append((dur // 2, mid or wl.pick(wl.HALFWAY, w.w["id"], i), 8))
        if dur >= 180:
            cues.append((-30, "Noch 30 Sekunden.", 6))
        w.seg(dur, p, kind="work", cad=cad, cues=cues)
        if i < n or end_rec:
            rt = (rec_tips or wl.RECOVERY_TIPS)[(i - 1) % len(rec_tips or wl.RECOVERY_TIPS)]
            w.rec(rec, prec, cues=[(3, f"{wl.fmt_dur(rec)} Pause. {rt}", 10)] if rec >= 60 else [])
    return w


def more_workouts() -> list[dict]:
    out = []

    # --- Tests -----------------------------------------------------------
    w = W("ftp-test-2x8", "8-Minuten-FTP-Test (2×8)", "test",
          "Zwei Mal 8 Minuten so hart, wie du es gleichmäßig durchhältst, dazwischen 10 Minuten locker. "
          "Kürzer und für den Kopf leichter als der 20-Minuten-Test. Deine FTP liegt bei etwa 90 % "
          "des besseren der beiden 8-Minuten-Werte. Der Trainer gibt in den Testblöcken keine Leistung vor.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    w.seg(60, 1.05, kind="work", cues=[(0, "Eine Minute zügig, damit der Körper weiß, was gleich kommt.", 8)])
    w.rec(240, 0.5, cues=[(5, "Locker kurbeln. In vier Minuten startet der erste Testblock.", 10),
                          (-10, "Gleich geht's los, der Trainer lässt dich jetzt frei fahren.", 8)])
    for i in (1, 2):
        w.free(480, cues=[
            (0, f"Testblock {i} von 2: 8 Minuten volle Kraft, aber gleichmäßig. "
                + ("Starte etwas vorsichtig." if i == 1 else "Versuch, den ersten Block zu schlagen."), 12),
            (240, "Halbzeit! Jetzt nicht nachlassen.", 8),
            (420, "Letzte Minute, alles raus!", 8)])
        if i == 1:
            w.rec(600, 0.5, cues=[(5, "10 Minuten locker. Trinken, Puls runter, Kopf frei.", 12),
                                  (-10, "Zweiter Block gleich. Frei fahren!", 8)])
    w.cooldown(600, 0.5, 0.35, cues=[(0, "Geschafft! Nimm den besseren 8-Minuten-Schnitt mal 0,9: das ist deine FTP.", 15)])
    out.append(w.build())

    w = W("test-5min", "5-Minuten-Test (VO2max-Leistung)", "test",
          "Fünf Minuten so hart wie möglich, gleichmäßig eingeteilt. Das Ergebnis ist deine maximale aerobe "
          "Leistung, eine gute Bezugsgröße für VO2max-Intervalle wie 30/15 oder 40/20.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    for i in (1, 2):
        w.seg(60, 1.1, kind="work", cues=[(0, f"Vorbelastung {i}/2: eine Minute bei 110 %.", 8)])
        w.rec(120, 0.5)
    w.rec(180, 0.5, cues=[(0, "Noch drei Minuten locker, dann bist du dran.", 10),
                          (-10, "Gleich frei fahren. Konzentrier dich!", 8)])
    w.free(300, cues=[(0, "5 Minuten Vollgas, aber eingeteilt! Die erste Minute nicht überziehen.", 12),
                      (120, "Zwei Minuten geschafft. Halten!", 6),
                      (240, "Letzte Minute! Jetzt alles, was noch da ist.", 8)])
    w.cooldown(600, 0.5, 0.35, cues=[(0, "Stark! Merk dir deinen 5-Minuten-Schnitt.", 12)])
    out.append(w.build())

    w = W("ftp-test-lang", "Langer FTP-Test", "test",
          "FTP direkt gemessen statt umgerechnet: nach dem Aufwärmen fährst du an deiner geschätzten FTP, "
          "so lange es geht, mindestens aber rund 40 Minuten. Deine FTP ist der Schnitt über den ganzen Block. "
          "Der Block ist frei gefahren, du beendest ihn selbst, wenn die Leistung nicht mehr zu halten ist.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    w.seg(300, 0.97, kind="work", cues=[(0, "5 Minuten knapp unter deiner FTP zum Einpendeln. So soll es sich die nächste Zeit anfühlen.", 12),
                                        (-10, "Jetzt frei fahren. Ziel: deine aktuelle FTP.", 8)])
    w.free(3000, cues=[(0, "Halte deine aktuelle FTP. Gleichmäßig, kein Heldentum am Anfang.", 12),
                       (900, "20 Minuten im Test. Wenn es sich gut anfühlt, darfst du jetzt ein paar Watt drauflegen.", 12),
                       (1800, "35 Minuten! Ab jetzt ist jede Minute ein Gewinn.", 10),
                       (2400, "Wenn nichts mehr geht, beende den Block selbst. Der Schnitt bis hier zählt.", 12)])
    w.cooldown(600, 0.5, 0.35, cues=[(0, "Respekt! Dein Schnitt über den Testblock ist deine FTP.", 12)])
    out.append(w.build())

    w = W("leistungsprofil", "Leistungsprofil-Test", "test",
          "Vier Tests in einer Stunde: Sprint, 5 Minuten, 20 Minuten und zum Schluss 1 Minute, jeweils so hart "
          "wie möglich. Zeigt deine Stärken und Schwächen über alle Dauern. Hart, aber aufschlussreich.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    for i in (1, 2):
        w.free(5, cues=[(0, f"Sprint {i}/2: 5 Sekunden maximal!", 5)])
        w.rec(175 if i == 1 else 295, 0.5, cues=[(5, "Voll erholen.", 6)])
    w.free(300, cues=[(0, "5 Minuten maximal, gleichmäßig eingeteilt.", 10), (240, "Letzte Minute!", 6)])
    w.rec(600, 0.5, cues=[(5, "10 Minuten Erholung. Der längste Test kommt als Nächstes.", 10)])
    w.free(1200, cues=[(0, "20 Minuten so hart wie möglich. Vorsichtig beginnen!", 12),
                       (600, "Halbzeit. Rhythmus halten.", 8), (1140, "Letzte Minute!", 6)])
    w.rec(600, 0.5, cues=[(5, "10 Minuten locker. Einer fehlt noch.", 10)])
    w.free(60, cues=[(0, "1 Minute alles, was übrig ist!", 8)])
    w.cooldown(600, 0.5, 0.35, cues=[(0, "Alle vier Tests geschafft! Ausrollen.", 10)])
    out.append(w.build())

    w = W("cp-test", "Critical-Power-Test (3 + 12 min)", "test",
          "Zwei Bestleistungen mit langer Pause: 3 Minuten und 12 Minuten. Aus beiden lassen sich Critical "
          "Power (etwa deine FTP) und deine anaerobe Reserve W′ berechnen.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    w.rec(120, 0.55, cues=[(5, "Kurz sammeln. Gleich kommen 3 Minuten Vollgas.", 8)])
    w.free(180, cues=[(0, "3 Minuten maximal! Nicht in den ersten 30 Sekunden verpulvern.", 10),
                      (120, "Letzte Minute!", 6)])
    w.rec(1800, 0.5, cues=[(5, "30 Minuten locker. Ja, wirklich so lange: der zweite Test soll ehrlich sein.", 12),
                           (900, "Halbzeit der Pause. Trinken!", 8),
                           (-30, "Gleich 12 Minuten maximal. Konzentration.", 8)])
    w.free(720, cues=[(0, "12 Minuten so hart wie möglich, gleichmäßig.", 10),
                      (360, "Halbzeit!", 6), (660, "Letzte Minute, alles raus!", 8)])
    w.cooldown(600, 0.5, 0.35, cues=[(0, "Geschafft! Trag beide Schnitte in einen CP-Rechner ein.", 12)])
    out.append(w.build())

    # --- Grundlage -------------------------------------------------------------
    w = W("trittfrequenz-pyramide", "Trittfrequenz-Pyramide", "endurance",
          "Lockere Grundlage mit drei Pyramiden von 90 bis 120 U/min und zurück, jede Stufe eine Minute. "
          "Schult einen runden, ökonomischen Tritt.")
    w.warmup(600, 0.45, 0.65, cues=[(0, "Heute geht es um die Beine, nicht um die Watt. Locker einrollen.", 10)])
    for s in (1, 2, 3):
        for j, cad in enumerate((90, 100, 110, 120, 110, 100, 90)):
            c = [(0, f"Pyramide {s} von 3: {cad} U/min. Oberkörper ruhig, nicht hüpfen.", 10)] if j == 0 else \
                [(0, f"{cad} U/min." + (" Spitze! Locker bleiben." if cad == 120 else ""), 6)]
            w.seg(60, 0.65, kind="work", cad=cad, cues=c)
        w.seg(480, 0.65, kind="work", cues=[(3, "8 Minuten frei treten, wie es sich natürlich anfühlt.", 8)])
    w.cooldown(300, 0.55, 0.4, cues=[(0, "Fertig. Runder Tritt, gute Arbeit.", 8)])
    out.append(w.build())

    # --- Tempo -----------------------------------------------------------------
    w = W("tempo-3x15", "Tempo 3×15", "tempo",
          "Drei Blöcke à 15 Minuten bei 85 % FTP. Ein guter Einstieg in längere Tempoarbeit.")
    w.warmup(600, cues=STD_WARMUP)
    reps(w, 3, 900, 0.85, 300, 0.55, label="Block", cad=90, tips=["Ruhig und gleichmäßig.", "Rhythmus halten."])
    w.cooldown(600, cues=[(0, "45 Minuten Tempo erledigt!", 10)])
    out.append(w.build())

    w = W("tempo-antritte", "Tempo mit Antritten", "tempo",
          "Zwei Tempoblöcke à 18 Minuten bei 83 %, alle 3 Minuten unterbrochen von einem 15-Sekunden-Antritt "
          "bei 150 %. So fühlt sich ein Rennen in der Gruppe an.")
    w.warmup(600, cues=STD_WARMUP)
    for b in (1, 2):
        for k in range(6):
            w.seg(165, 0.83, kind="work", cad=90, cues=[(0, f"Block {b} von 2: Tempo bei 83 %. Alle drei Minuten kommt ein Antritt.", 10)] if k == 0 else [])
            w.seg(15, 1.5, kind="work", cad=105, cues=[(0, "Antritt! 15 Sekunden, dann sofort zurück ins Tempo.", 5)])
        if b == 1:
            w.rec(300, 0.55, cues=[(3, "5 Minuten locker. Gleich noch einmal.", 8)])
    w.cooldown(600, cues=[(0, "Zwölf Antritte! Locker ausrollen.", 10)])
    out.append(w.build())

    w = W("kraftausdauer-5x6", "Kraftausdauer 5×6", "tempo",
          "Fünf Mal 6 Minuten bei 85 % mit niedriger Trittfrequenz (55–65 U/min), sitzend. Kraft auf dem Rad "
          "statt im Studio. Knie ruhig führen, bei Knieschmerzen abbrechen.")
    w.warmup(600, cues=STD_WARMUP)
    reps(w, 5, 360, 0.85, 180, 0.55, label="Kraftblock", cad=60,
         tips=["60 U/min, sitzend, Oberkörper still.", "Druck über die ganze Umdrehung, nicht nur nach unten.",
               "Rumpf fest, die Kraft kommt aus Hüfte und Oberschenkeln.", "Knie ruhig in einer Linie führen."],
         rec_tips=["Mit hoher Trittfrequenz lockern, 95 U/min."])
    w.cooldown(600, cues=[(0, "Kraftausdauer erledigt. Locker und schnell ausrollen.", 10)])
    out.append(w.build())

    # --- Sweet Spot --------------------------------------------------------------
    ss = ["Finde einen ruhigen Rhythmus.", "Schultern locker, Hände entspannt.", "Gleichmäßiger Druck, 85–95 U/min.",
          "Kleine Schlucke trinken."]
    for id_, n, mins, rec, p, desc in (
            ("4x10", 4, 10, 240, 0.9, "Vier Blöcke à 10 Minuten bei 90 % FTP. Der Einstieg in die Sweet-Spot-Arbeit."),
            ("3x15", 3, 15, 300, 0.9, "Drei Blöcke à 15 Minuten bei 90 % FTP. Die nächste Stufe nach 4×10."),
            ("2x20", 2, 20, 300, 0.9, "Der Klassiker: zwei Mal 20 Minuten bei 90 % FTP. Viel Reiz für die Schwelle, "
                                      "trotzdem gut verdaulich."),
            ("2x30", 2, 30, 600, 0.88, "Zwei lange Blöcke à 30 Minuten bei 88 % FTP. Für die späte Grundlagenphase und "
                                       "lange Anstiege.")):
        w = W(f"sweetspot-{id_}", f"Sweet Spot {n}×{mins}", "sweetspot", desc)
        w.warmup(600, cues=STD_WARMUP)
        reps(w, n, mins * 60, p, rec, 0.55, label="Block", cad=90, tips=ss)
        w.cooldown(600, cues=[(0, f"Sweet Spot {n}×{mins} erledigt! Locker ausrollen.", 10)])
        out.append(w.build())

    w = W("sweetspot-progressiv", "Sweet Spot progressiv 3×15", "sweetspot",
          "Drei Blöcke à 15 Minuten, jeder in drei Stufen: 5 Minuten bei 85 %, 90 % und 94 %. "
          "Du lernst, dich einzuteilen und stark zu beenden.")
    w.warmup(600, cues=STD_WARMUP)
    for b in (1, 2, 3):
        for j, p in enumerate((0.85, 0.9, 0.94)):
            c = [(0, f"Block {b} von 3, Stufe 1: 85 %. Ruhig anfangen.", 10)] if j == 0 else \
                [(0, f"Stufe {j + 1}: {wl.pct(p)}." + (" Die letzten 5 Minuten, stark beenden!" if j == 2 else ""), 8)]
            w.seg(300, p, kind="work", cad=90, cues=c)
        if b < 3:
            w.rec(300, 0.55, cues=[(3, "5 Minuten locker.", 8)])
    w.cooldown(600, cues=[(0, "Neun Stufen geschafft. Gut eingeteilt!", 10)])
    out.append(w.build())

    # --- Schwelle -----------------------------------------------------------
    th = ["Nicht über-pacen, der ERG-Modus hält die Leistung.", "Ruhig atmen, Minute für Minute.",
          "Trittfrequenz stabil halten.", "Kopf runter, nur die nächste Minute zählt."]
    for id_, n, mins, rec, p, desc in (
            ("3x10", 3, 10, 300, 0.97, "Drei Mal 10 Minuten an der Schwelle. Der Einstieg in die Schwellenarbeit."),
            ("4x8", 4, 8, 240, 1.0, "Vier Mal 8 Minuten bei 100 % FTP mit 4 Minuten Pause. Kurz genug, um sauber an "
                                    "der Schwelle zu bleiben."),
            ("3x15", 3, 15, 360, 0.96, "Drei Mal 15 Minuten bei 96 %. Verlängert die Zeit, die du an der Schwelle "
                                       "durchhältst.")):
        w = W(f"schwelle-{id_}", f"Schwelle {n}×{mins}", "threshold", desc)
        w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
        reps(w, n, mins * 60, p, rec, 0.5, label="Block", cad=92, tips=th)
        w.cooldown(600, cues=[(0, f"Schwelle {n}×{mins} geschafft!", 10)])
        out.append(w.build())

    w = W("schwelle-progressiv", "Schwelle progressiv 3×12", "threshold",
          "Drei Blöcke à 12 Minuten, jeder in drei Stufen: 92 %, 97 % und 102 %. Trainiert das kontrollierte "
          "Steigern bis knapp über die Schwelle.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    for b in (1, 2, 3):
        for j, p in enumerate((0.92, 0.97, 1.02)):
            c = [(0, f"Block {b} von 3: 4 Minuten bei 92 %, dann geht es stufenweise hoch.", 10)] if j == 0 else \
                [(0, f"Stufe {j + 1}: {wl.pct(p)}." + (" Über der Schwelle, 4 Minuten. Halten!" if j == 2 else ""), 8)]
            w.seg(240, p, kind="work", cad=92, cues=c)
        if b < 3:
            w.rec(300, 0.5, cues=[(3, "5 Minuten Pause. Trinken!", 8)])
    w.cooldown(600, cues=[(0, "Stark beendet. Ausrollen!", 10)])
    out.append(w.build())

    w = W("criss-cross", "Criss-Cross 3×12", "threshold",
          "Drei Blöcke à 12 Minuten bei 92 %, in jedem kommen drei einminütige Tempoverschärfungen auf 120 %. "
          "Danach geht es ohne Pause zurück auf Schwellenniveau, wie nach einer Attacke im Rennen.")
    w.warmup(900, 0.45, 0.75, cues=STD_WARMUP)
    for b in (1, 2, 3):
        for k in range(3):
            w.seg(180, 0.92, kind="work", cad=90, cues=[(0, f"Block {b} von 3: 92 %. Bei Minute 3, 7 und 11 wird es kurz hart.", 10)] if k == 0
                  else [(3, "Zurück auf 92 %. Nicht nachlassen, Laktat abbauen, während du drückst.", 8)])
            w.seg(60, 1.2, kind="work", cad=100, cues=[(0, "Verschärfung! 1 Minute bei 120 %.", 6)])
        if b < 3:
            w.rec(360, 0.5, cues=[(3, "6 Minuten locker.", 8)])
    w.cooldown(600, cues=[(0, "Neun Attacken pariert. Ausrollen!", 10)])
    out.append(w.build())

    # --- Over-Under -----------------------------------------------------------
    w = W("overunder-3x12", "Over-Under 3×12 (2/2)", "overunder",
          "Drei Blöcke à 12 Minuten im Wechsel aus 2 Minuten bei 95 % und 2 Minuten bei 105 %. "
          "Die klassische Form mit gleich langen Phasen.")
    w.warmup(600, cues=STD_WARMUP)
    for b in (1, 2, 3):
        for j in range(3):
            w.seg(120, 0.95, kind="work", cues=[(0, f"Block {b}/3: Under, 95 %." if j == 0 else "Under: 95 %. Weiterdrücken.", 6)])
            w.seg(120, 1.05, kind="work", cad=95, cues=[(0, "Over: 105 %, zwei Minuten.", 6)])
        if b < 3:
            w.rec(300, 0.5, cues=[(3, "5 Minuten Erholung.", 8)])
    w.cooldown(600, cues=[(0, "Over-Unders erledigt!", 10)])
    out.append(w.build())

    w = W("overunder-sweetspot", "Sweet-Spot-Over-Under 4×12", "overunder",
          "Vier Blöcke à 12 Minuten im Wechsel aus 2 Minuten bei 85 % und 2 Minuten bei 97 %. "
          "Die sanfte Einstiegsform, bevor es über die Schwelle geht.")
    w.warmup(600, cues=STD_WARMUP)
    for b in (1, 2, 3, 4):
        for j in range(3):
            w.seg(120, 0.85, kind="work", cues=[(0, f"Block {b}/4: Under, 85 %." if j == 0 else "Under: 85 %.", 6)])
            w.seg(120, 0.97, kind="work", cues=[(0, "Over: 97 %.", 5)])
        if b < 4:
            w.rec(240, 0.5, cues=[(3, "4 Minuten Erholung.", 8)])
    w.cooldown(600, cues=[(0, "Fertig! Nächstes Mal darf das Over über 100 % gehen.", 10)])
    out.append(w.build())

    w = W("overunder-45-15", "Mikro-Over-Under 45/15", "overunder",
          "Drei Blöcke à 8 Minuten aus 45 Sekunden bei 95 % und 15 Sekunden bei 115 %. Kurze, häufige "
          "Spitzen wie beim Fahren in einer schnellen Gruppe.")
    w.warmup(600, cues=STD_WARMUP)
    for b in (1, 2, 3):
        for j in range(8):
            w.seg(45, 0.95, kind="work", cues=[(0, f"Block {b}/3: 8 Minuten 45/15. Kurze Spitzen, sitzen bleiben.", 8)] if j == 0 else [])
            w.seg(15, 1.15, kind="work", cad=100, cues=[(0, "Spitze!", 3)] if j < 7 else [(0, "Letzte Spitze!", 4)])
        if b < 3:
            w.rec(300, 0.5, cues=[(3, "5 Minuten locker.", 8)])
    w.cooldown(600, cues=[(0, "72 Spitzen erledigt!", 10)])
    out.append(w.build())

    # --- VO2max -------------------------------------------------------------
    vo = ["Hohe Trittfrequenz, 95–105 U/min.", "Atmung darf schwer werden.", "Die zweite Hälfte ist der Reiz.",
          "Lockere Schultern."]
    w = W("vo2-5x5", "VO2max 5×5", "vo2max",
          "Fünf Intervalle à 5 Minuten bei 110 % mit 5 Minuten Pause. Die längste der klassischen VO2max-Formen.")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    reps(w, 5, 300, 1.1, 300, 0.5, cad=100, tips=vo)
    w.cooldown(600, cues=[(0, "25 Minuten an der VO2max. Starke Leistung!", 10)])
    out.append(w.build())

    w = W("vo2-6x3", "VO2max 6×3", "vo2max",
          "Sechs Intervalle à 3 Minuten bei 118 % mit 3 Minuten Pause. Kürzer und intensiver als 5×5.")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    reps(w, 6, 180, 1.18, 180, 0.5, cad=100, tips=vo)
    w.cooldown(600, cues=[(0, "Sechs geschafft! Locker ausrollen.", 10)])
    out.append(w.build())

    w = W("seiler-4x8", "4×8 nach Seiler", "vo2max",
          "Vier Mal 8 Minuten bei etwa 105 % mit nur 2 Minuten Pause. In der Studie von Seiler und Kollegen "
          "(2013) brachte diese Form mehr als 4×4 oder 4×16. Fahr so hart, wie du alle vier gleichmäßig schaffst.")
    w.warmup(900, 0.45, 0.8, cues=STD_WARMUP)
    reps(w, 4, 480, 1.05, 120, 0.5, cad=95, tips=["Einteilen! Vier Stück kommen.", "Ruhig und hart zugleich.",
                                                  "Mehr als die Hälfte geschafft."],
         rec_tips=["Nur zwei Minuten, gut nutzen: trinken, durchatmen."])
    w.cooldown(600, cues=[(0, "32 Minuten hart. Das war ein Brett!", 10)])
    out.append(w.build())

    w = W("vo2-40-20", "VO2max 40/20", "vo2max",
          "Drei Serien à 10 × (40 Sekunden bei 115 % / 20 Sekunden bei 50 %). Die längeren Belastungen als "
          "bei 30/30 halten dich lange nahe der VO2max.")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    for s in (1, 2, 3):
        for r in range(1, 11):
            c = [(0, f"Serie {s} von 3: 10 × 40/20 bei 115 %. Los!", 8)] if r == 1 else (
                [(0, "Letzte Wiederholung der Serie!", 5)] if r == 10 else [(0, f"{r}/10", 3)])
            w.seg(40, 1.15, kind="work", cad=100, cues=c)
            w.rec(20, 0.5)
        if s < 3:
            w.rec(300, 0.5, cues=[(3, "5 Minuten zwischen den Serien. Trinken!", 8)])
    w.cooldown(600, cues=[(0, "30 Wiederholungen! Ausrollen.", 10)])
    out.append(w.build())

    w = W("mikrointervalle-15-15", "Mikrointervalle 15/15", "vo2max",
          "Drei Blöcke à 10 Minuten aus 15 Sekunden bei 135 % und 15 Sekunden bei 50 %. Viele kurze Spitzen, "
          "die die Sauerstoffaufnahme trotzdem lange hoch halten.")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    for b in (1, 2, 3):
        for r in range(1, 21):
            c = [(0, f"Block {b} von 3: 20 × 15/15. Explosiv, sitzend.", 8)] if r == 1 else (
                [(0, "Halbzeit im Block!", 3)] if r == 11 else ([(0, "Letzte!", 3)] if r == 20 else []))
            w.seg(15, 1.35, kind="work", cad=105, cues=c)
            w.rec(15, 0.5)
        if b < 3:
            w.rec(300, 0.5, cues=[(3, "5 Minuten locker.", 8)])
    w.cooldown(600, cues=[(0, "60 Spitzen! Gut gemacht.", 10)])
    out.append(w.build())

    w = W("vo2-pyramide", "VO2max-Pyramide", "vo2max",
          "Intervalle von 1, 2, 3, 4, 3, 2 und 1 Minute bei 115 %, die Pause ist jeweils so lang wie das "
          "Intervall davor. Abwechslungsreich und gut einzuteilen.")
    w.warmup(600, 0.45, 0.8, cues=STD_WARMUP)
    steps = (1, 2, 3, 4, 3, 2, 1)
    for i, m in enumerate(steps):
        c = [(0, f"Stufe {i + 1} von 7: {m} {'Minute' if m == 1 else 'Minuten'} bei 115 %."
              + (" Die Spitze!" if m == 4 else "") + (" Bergab geht es leichter." if i == 4 else ""), 8)]
        if m >= 3:
            c.append((-30, "Noch 30 Sekunden.", 6))
        w.seg(m * 60, 1.15, kind="work", cad=100, cues=c)
        if i < len(steps) - 1:
            w.rec(m * 60, 0.5)
    w.cooldown(600, cues=[(0, "Pyramide bezwungen!", 10)])
    out.append(w.build())

    # --- Anaerob / Sprint ---------------------------------------------------
    w = W("anaerob-6x1", "Anaerob 6×1 min", "anaerobic",
          "Sechs Mal 1 Minute bei 135 % mit 4 Minuten Pause. Baut die Kapazität für lange Attacken und kurze, "
          "steile Anstiege auf.")
    w.warmup(720, 0.45, 0.8, cues=STD_WARMUP)
    reps(w, 6, 60, 1.35, 240, 0.5, cad=100, tips=["Hart, aber nicht in den ersten 10 Sekunden verpulvern.",
                                                  "Hohe Trittfrequenz.", "Beißen!"])
    w.cooldown(600, cues=[(0, "Sechs Mal weh getan. Ausrollen!", 10)])
    out.append(w.build())

    w = W("anaerob-6x2", "Anaerob 6×2 min", "anaerobic",
          "Sechs Mal 2 Minuten bei 122 % mit 4 Minuten Pause. Die Brücke zwischen VO2max und anaerober Kapazität.")
    w.warmup(720, 0.45, 0.8, cues=STD_WARMUP)
    reps(w, 6, 120, 1.22, 240, 0.5, cad=100, tips=["Gleichmäßig einteilen.", "Die zweite Minute ist der Reiz.",
                                                   "Atmung kontrollieren."])
    w.cooldown(600, cues=[(0, "Zwölf harte Minuten. Gut gemacht!", 10)])
    out.append(w.build())

    w = W("sprints-rollend", "Rollende Sprints 2×5", "sprint",
          "Zwei Serien à 5 Sprints über 20 Sekunden aus voller Fahrt, mit 4 Minuten Pause und 10 Minuten zwischen "
          "den Serien. Im ERG-Modus ist die Zielleistung hoch angesetzt, sprinte einfach so hart du kannst.")
    w.warmup(720, 0.45, 0.75, cues=STD_WARMUP)
    for s in (1, 2):
        for i in range(1, 6):
            w.seg(20, 2.0, kind="work", cad=110, cues=[(0, f"Serie {s}, Sprint {i}/5: aus vollem Tritt, 20 Sekunden maximal!", 6)])
            if i < 5:
                w.rec(240, 0.5, cues=[(3, "Voll erholen.", 5), (-10, "Bereit machen, Trittfrequenz hoch!", 6)])
        if s == 1:
            w.rec(600, 0.5, cues=[(3, "10 Minuten locker zwischen den Serien.", 8)])
    w.cooldown(600, cues=[(0, "Zehn Sprints! Ausrollen.", 10)])
    out.append(w.build())

    w = W("antritte-stand", "Antritte aus dem Stand 8×12 s", "sprint",
          "Acht Antritte über 12 Sekunden aus fast stehender Kurbel und schwerem Gang. Für die Explosivkraft. "
          "Am besten im Widerstandsmodus statt ERG fahren: vor jedem Antritt langsam auf 40–50 U/min werden.")
    w.warmup(720, 0.45, 0.75, cues=STD_WARMUP)
    for i in range(1, 9):
        w.seg(12, 2.2, kind="work", cad=None, cues=[(0, f"Antritt {i} von 8: aus dem Sattel, maximal!", 6)])
        if i < 8:
            w.rec(288, 0.5, cues=[(3, "Locker kurbeln.", 5), (-20, "Kurbel langsam werden lassen, schwerer Gang. Gleich los!", 10)])
    w.cooldown(600, cues=[(0, "Acht Antritte erledigt. Ausrollen.", 10)])
    out.append(w.build())

    return out


def main() -> int:
    ws = workouts()
    ids = [w["id"] for w in ws]
    assert len(ids) == len(set(ids))
    for w in ws:
        assert w["category"] in wl.CATEGORIES, w["id"]
    doc = {"formatVersion": 1, "source": SOURCE, "workouts": ws}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    for w in ws:
        print(f"{w['name']:36s} {w['durationSec'] // 60:4d} min  TSS {w['tss']:3d}  IF {w['intensityFactor']}  {len(w['cues'])} Hinweise")
    return 0


if __name__ == "__main__":
    sys.exit(main())
