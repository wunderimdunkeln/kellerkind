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

    for mins in (60, 90):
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
