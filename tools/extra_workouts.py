#!/usr/bin/env python3
"""Workouts nach Vorlagen von cyclingintervals.com und der Vekta Workout
Library (joinvekta.com/workout-library).

    python3 -I tools/extra_workouts.py

Schreibt assets/workouts/cyclingintervals.json und assets/workouts/vekta.json.

Übernommen sind nur die Intervallstrukturen (Dauer und Leistung), von Hand
in die Bausteine unten übertragen. Namen, Beschreibungen und Texthinweise
erzeugt Kellerkind selbst auf Deutsch, Originaltexte, Fahrer- und Teamnamen
werden nicht übernommen. Beide Quellen nennen keine Lizenz für die
Weitergabe; Markus hat am 2026-12-18 entschieden, sie trotzdem aufzunehmen.

Vekta schreibt Leistung als Anteil der Critical Power (CP). Kellerkind liest
CP als FTP. Bereiche (z. B. 87–93 %) werden auf ihre Mitte gesetzt, Angaben
wie „Z2“ oder „easy“ auf feste Werte (siehe Konstanten), Sprints auf 200 %
im ERG-Modus, Maximaltests auf freie Fahrt.
"""
from __future__ import annotations

import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import import_domestique as dq  # noqa: E402
import workoutlib as wl  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]

M = 60
Z1 = 0.55
Z2 = 0.65
EASY = 0.5
TEMPO = 0.83
SPRINT = 2.0

Seg = tuple  # (Dauer, Start, Ende, Trittfrequenz)


# --- Bausteine -------------------------------------------------------------

def S(d: int, p: float | None, cad: int | None = None) -> list[Seg]:
    return [(d, p, p, cad)]


def ramp(d: int, a: float, b: float, cad: int | None = None) -> list[Seg]:
    return [(d, a, b, cad)]


def wu(d: int, a: float = 0.4, b: float = 0.6, cad: int | None = None) -> list[Seg]:
    return ramp(d, a, b, cad)


def cd(d: int, a: float = 0.6, b: float = 0.4, cad: int | None = None) -> list[Seg]:
    return ramp(d, a, b, cad)


def free(d: int) -> list[Seg]:
    return [(d, None, None, None)]


def _segs(x) -> list[Seg]:
    """(Dauer, Leistung[, Trittfrequenz]) oder Liste von Segmenten."""
    if isinstance(x, tuple):
        return S(*x)
    out: list[Seg] = []
    for y in x:
        out += _segs(y) if isinstance(y, (tuple, list)) and not _is_seg(y) else [y]
    return out


def _is_seg(y) -> bool:
    return isinstance(y, tuple) and len(y) == 4


def rep(n: int, on, off, trail: bool = False) -> list[Seg]:
    """n × on, dazwischen off; mit trail auch nach dem letzten on."""
    a, b = _segs(on), _segs(off)
    out: list[Seg] = []
    for i in range(n):
        out += a
        if i < n - 1 or trail:
            out += b
    return out


def sets(n: int, block, rest) -> list[Seg]:
    """n gleiche Blöcke, dazwischen rest (nicht nach dem letzten)."""
    return rep(n, block, rest)


def ladder(d: int, powers: list[float], rest) -> list[Seg]:
    out: list[Seg] = []
    for i, p in enumerate(powers):
        out += S(d, p)
        if i < len(powers) - 1:
            out += _segs(rest)
    return out


def flat(*parts) -> list[Seg]:
    out: list[Seg] = []
    for p in parts:
        out += _segs(p) if isinstance(p, tuple) else p
    return out


# --- cyclingintervals.com ---------------------------------------------------
# (Original-ID, Kategorie, Struktur)

CI = [
    ("end-1", "endurance", flat(wu(600), S(4200, 0.65), cd(600))),
    ("end-2", "recovery", flat(S(2400, 0.5))),
    ("end-3", "endurance", flat(wu(900), S(3240, 0.65), cd(360))),
    ("end-4", "endurance", flat(wu(900), S(7200, 0.65), cd(900))),
    ("end-5", "endurance", flat(wu(900), rep(2, (1500, 0.78), (600, 0.55)), cd(900))),
    ("end-6", "endurance", flat(wu(900), rep(3, (900, 0.8), (600, 0.65)), S(1500, 0.65), cd(900))),
    ("end-7", "recovery", flat(S(3600, 0.5))),
    ("end-8", "endurance", flat(wu(900), rep(6, (1200, 0.78), (300, 0.65)), cd(600))),
    ("end-9", "endurance", flat(wu(720), rep(4, (1200, 0.78), (300, 0.6)), cd(480))),
    ("mid-1", "sweetspot", flat(wu(900), rep(2, (1200, 0.91), (480, 0.55)), cd(420))),
    ("mid-2", "tempo", flat(wu(720), rep(3, (600, 0.82), (300, 0.55)), cd(480))),
    ("mid-3", "threshold", flat(wu(900), rep(3, (720, 0.98), (420, 0.5)), cd(900))),
    ("mid-4", "overunder", flat(wu(900), sets(2, rep(4, (120, 1.05), (180, 0.9), True), S(300, 0.55)), cd(900))),
    ("mid-5", "tempo", flat(wu(900), rep(2, (1500, 0.82), (600, 0.65)), S(600, 0.65), cd(900))),
    ("mid-6", "overunder", flat(wu(900), sets(4, rep(4, (60, 1.0), (60, 0.95), True), S(300, 0.5)), cd(600))),
    ("mid-7", "threshold", flat(wu(900), ladder(600, [0.85, 0.87, 0.9, 0.92, 0.95, 0.97], (90, 0.5)), cd(600))),
    ("mid-9", "threshold", flat(wu(900), rep(2, (1200, 1.0), (600, 0.5)), cd(600))),
    ("mid-10", "sweetspot", flat(wu(900), sets(2, rep(7, (170, 0.875), (10, 1.85), True), S(300, 0.5)), cd(600))),
    ("mid-11", "overunder", flat(wu(900), sets(3, rep(3, (60, 1.2), (240, 0.9), True), S(600, 0.5)), cd(600))),
    ("mid-12", "threshold", flat(S(480, 0.5), ramp(300, 0.55, 0.8), S(300, 0.5),
                                 rep(10, (240, 0.92), (60, 0.5)), S(300, 0.5))),
    ("mid-13", "threshold", flat(ramp(900, 0.55, 0.6), ramp(360, 0.75, 0.78), ramp(180, 0.9, 0.93),
                                 ramp(600, 0.5, 0.55), ladder(600, [0.88, 0.9, 0.92, 0.95, 0.97], (90, 0.5)),
                                 cd(600))),
    ("mid-14", "threshold", flat(S(600, 0.5), S(360, 0.78), S(180, 0.9), S(600, 0.5),
                                 ladder(420, [0.9, 0.92, 0.94, 0.96, 0.98, 1.0, 1.02], (90, 0.5)), cd(600))),
    ("mid-15", "threshold", flat(S(480, 0.5), ramp(300, 0.65, 0.85), S(300, 0.5),
                                 rep(4, (600, 1.0), (300, 0.5)), cd(600))),
    ("mid-16", "threshold", flat(S(300, 0.5), S(180, 0.8), S(120, 0.5),
                                 ladder(600, [0.92, 0.95, 0.98, 1.0], (90, 0.5)), cd(120))),
    ("vo2-1", "vo2max", flat(wu(1080, 0.4, 0.65), rep(5, (240, 1.15), (240, 0.5)), cd(420))),
    ("vo2-2", "vo2max", flat(wu(900), sets(2, rep(10, (30, 1.2), (30, 0.5), True), S(300, 0.5)), cd(600))),
    ("vo2-3", "vo2max", flat(wu(900, 0.4, 0.65), rep(3, (180, 1.18), (180, 0.5)), cd(480))),
    ("vo2-4", "vo2max", flat(wu(900), rep(4, ramp(300, 1.0, 1.2), (300, 0.5)), cd(300))),
    ("vo2-5", "vo2max", flat(wu(900), sets(3, rep(8, (40, 1.2), (20, 0.5), True), S(360, 0.5)), cd(420))),
    ("vo2-11", "vo2max", flat(wu(900), sets(3, rep(12, (40, 1.2), (20, 0.5), True), S(300, 0.5)), cd(420))),
    ("vo2-6", "vo2max", flat(wu(960, 0.4, 0.65), rep(6, (120, 1.16), (180, 0.5)), cd(360))),
    ("vo2-7", "vo2max", flat(wu(900), rep(10, (60, 1.2), (60, 0.65), True), S(300, 0.5),
                             rep(10, (60, 1.23), (60, 0.65), True), S(300, 0.5),
                             rep(10, (60, 1.27), (60, 0.65), True), S(300, 0.5),
                             rep(10, (60, 1.3), (60, 0.65), True), cd(600))),
    ("vo2-8", "vo2max", flat(wu(900), rep(10, (30, 1.15), (15, 0.65), True), S(300, 0.5),
                             rep(10, (30, 1.17), (15, 0.65), True), S(300, 0.5),
                             rep(10, (30, 1.18), (15, 0.65), True), S(300, 0.5),
                             rep(10, (30, 1.2), (15, 0.65), True), cd(600))),
    ("vo2-9", "vo2max", flat(wu(1080, 0.4, 0.65), ladder(180, [1.15, 1.17, 1.19, 1.21, 1.23, 1.25], (360, 0.5)),
                             cd(600))),
    ("vo2-10", "vo2max", flat(wu(900), ladder(480, [1.02, 1.04, 1.06, 1.08], (600, 0.5)), cd(600))),
    ("vo2-12", "vo2max", flat(S(480, 0.5), ramp(300, 0.65, 0.85), S(300, 0.5),
                              sets(3, rep(4, (180, 1.05), (30, 0.5)), S(300, 0.5)), cd(600))),
    ("vo2-13", "vo2max", flat(wu(900, 0.4, 0.65), rep(8, (120, 1.3), (240, 0.5)), cd(480))),
    ("vo2-14", "vo2max", flat(wu(900, 0.4, 0.65), rep(3, (300, 1.3), (480, 0.5)), cd(480))),
    ("ana-1", "anaerobic", flat(wu(900), sets(3, rep(6, (40, 1.5), (20, 0.5), True), S(300, 0.5)), cd(480))),
    ("ana-2", "sprint", flat(wu(900), rep(8, (15, 2.0), (240, 0.5)), cd(360))),
    ("ana-3", "anaerobic", flat(wu(1080), rep(6, (60, 1.5), (300, 0.5)), cd(420))),
    ("ana-4", "sprint", flat(wu(900), rep(6, (10, 2.2), (240, 0.5)), cd(300))),
    ("ana-5", "anaerobic", flat(wu(900), sets(4, rep(5, (30, 1.5), (30, 0.5), True), S(300, 0.5)), cd(480))),
    ("ana-6", "anaerobic", flat(wu(960), rep(5, (60, 1.35), (240, 0.5)), cd(540))),
    ("ana-7", "anaerobic", flat(wu(900), rep(4, (60, 1.5), (1200, 0.5)), cd(600))),
    ("ana-8", "anaerobic", flat(S(480, 0.5), ramp(300, 0.65, 0.85), S(300, 0.5),
                                sets(3, ladder(30, [2.0, 1.65, 1.4, 1.35, 1.35], (30, 0.5)), S(300, 0.5)),
                                S(30, 0.5), cd(600))),
]


# --- Vekta Workout Library --------------------------------------------------
# (Original-Slug, Kategorie, eigener Name, eigene Kurzbeschreibung, Struktur)

def _surges5() -> list[Seg]:
    return flat(S(75, 1.12), S(15, 1.5), S(75, 1.12), S(15, 1.5), S(75, 1.12), S(15, 1.5), S(30, 1.12))


VK = [
    ("step-down-intervals", "vo2max", "VO2max-Treppe abwärts",
     "Drei Blöcke kurzer Intervalle, die von 30/30 bei 130 % bis zu Minutenintervallen bei knapp 120 % abfallen. "
     "So sammelst du viel Zeit über der Schwelle, ohne eine einzelne zerstörerische Belastung.",
     flat(wu(45 * M, 0.5, 0.65), rep(8, (30, 1.3), (30, 0.5)), S(10 * M, 0.5), rep(6, (30, 1.2), (30, 0.75)),
          S(10 * M, 0.5), rep(4, (60, 1.18), (60, 0.5)), cd(30 * M, 0.65, 0.5))),
    ("lactate-clearance", "overunder", "Laktatabbau in drei Sätzen",
     "Längere Phasen knapp unter der Schwelle mit kurzen Spitzen darüber. Der Körper lernt, Laktat unter Last abzubauen.",
     flat(wu(60 * M, 0.5, 0.65), rep(6, (90, 0.9), (30, 1.15), True), S(15 * M, 0.5),
          rep(4, (120, 0.9), (60, 1.1), True), S(15 * M, 0.5), rep(4, (180, 0.9), (60, 1.1), True),
          cd(60 * M, 0.65, 0.5))),
    ("neuromuscular-repeats", "sprint", "Sprints aus dem Stand und unter Last",
     "Antritte aus niedriger Geschwindigkeit mit großem Gang, Sprints am Ende von Tempoblöcken und kurze Spitzen im "
     "optimalen Gang. Schult Kraft und Rekrutierung der Muskulatur.",
     flat(wu(60 * M, 0.5, 0.65), rep(3, (10, SPRINT, 60), (300, 0.5)), S(10 * M, 0.5),
          rep(3, [(300, 0.78), (10, SPRINT)], (180, 0.5)), S(10 * M, 0.5), rep(3, (6, SPRINT), (300, 0.5)),
          cd(60 * M, 0.65, 0.5))),
    ("lactate-tolerance", "anaerobic", "Laktattoleranz 8-6-4",
     "Drei Sätze mit 45 Sekunden sehr hart und 30 Sekunden zügig. Die Pausen sind bewusst nicht ganz locker.",
     flat(wu(60 * M, 0.5, 0.6), rep(8, (45, 1.45), (30, 0.75)), S(20 * M, 0.55), rep(6, (45, 1.45), (30, 0.75)),
          S(20 * M, 0.55), rep(4, (45, 1.45), (30, 0.75)), cd(60 * M, 0.6, 0.5))),
    ("aerobic-threshold-variations", "tempo", "Tempowechsel um die aerobe Schwelle",
     "Lange Ausfahrt mit Blöcken, die zwischen oberer Grundlage und Sweet Spot pendeln.",
     flat(wu(60 * M, 0.5, 0.6), sets(3, rep(2, (300, 0.78), (300, 0.93), True), S(20 * M, 0.55)),
          cd(80 * M, 0.6, 0.5))),
    ("force-velocity-sprint", "sprint", "Sprints mit drei Trittfrequenzen",
     "Drei Sätze mit je drei 10-Sekunden-Sprints: langsam und kraftvoll, mittel und sehr schnell. "
     "Dazwischen lange Grundlage.",
     flat(wu(30 * M, 0.5, 0.6),
          sets(3, ladder(10, [SPRINT, SPRINT, SPRINT], (300, 0.5)), S(90 * M, 0.55)),
          cd(30 * M, 0.6, 0.5))),
    ("team-amani-w-prime-6-sets-4x20-10", "anaerobic", "W′-Serien 6 × 4 × 20/10",
     "Sechs Serien mit je vier sehr harten 20-Sekunden-Stößen und 10 Sekunden Pause. Leert den anaeroben Speicher "
     "immer wieder.",
     flat(S(30 * M, Z2), rep(4, (15, SPRINT), (240, 0.5)), S(10 * M, Z2),
          sets(6, rep(4, (20, 1.9), (10, 0.5)), S(15 * M, Z2)), S(10 * M, Z2))),
    ("team-amani-sweet-spot-torque", "sweetspot", "Sweet Spot mit Kraftblöcken",
     "Erst vier Kraftausdauerblöcke mit niedriger Trittfrequenz, dann vier lange Sweet-Spot-Intervalle.",
     flat(S(30 * M, Z2), rep(4, (15, SPRINT), (240, 0.5)), S(10 * M, Z2), rep(4, (360, 0.9, 55), (360, 0.55)),
          S(20 * M, Z2), rep(4, (900, 0.9), (480, 0.55)), S(10 * M, Z2))),
    ("team-amani-vo2max-6x4-hard-start", "vo2max", "VO2max mit hartem Start 6 × 4",
     "Jedes Intervall beginnt mit einer harten Minute und geht dann knapp darunter weiter. So steigt die "
     "Sauerstoffaufnahme schneller an.",
     flat(S(30 * M, Z2), rep(8, (30, 1.5), (30, 0.5)), S(10 * M, Z2),
          rep(3, [(60, 1.3), (180, 1.2)], (240, 0.5), True), S(30 * M, Z2),
          rep(3, [(60, 1.3), (180, 1.2)], (240, 0.5), True), S(20 * M, Z2))),
    ("vo2-sprint-repeats-juliette-berthet", "vo2max", "VO2max mit Sprintfinale",
     "Anderthalb Minuten im VO2max-Bereich, direkt gefolgt von 30 Sekunden Sprint. Zwei Sätze zu je sechs.",
     flat(wu(20 * M, 0.45, 0.7), sets(2, rep(6, [(90, 1.18), (30, SPRINT)], (300, 0.48)), S(15 * M, 0.5)),
          cd(15 * M))),
    ("cadence-control-focus-juliette-berthet", "tempo", "Tempo mit Trittfrequenzspiel",
     "Tempoblöcke, in denen die Trittfrequenz minütlich wechselt. Trainiert einen runden Tritt in jeder Lage.",
     flat(wu(15 * M, 0.45, 0.7),
          rep(2, [(120, TEMPO, 95), (60, TEMPO, 110), (60, TEMPO, 70), (60, TEMPO, 120)], (300, 0.5)),
          S(5 * M, 0.5),
          rep(2, [(180, TEMPO, 65), (60, TEMPO, 100), (180, TEMPO, 65)], (480, 0.5)), cd(10 * M))),
    ("threshold-tempo-vo2-overload-juliette-berthet", "threshold", "Schwelle plus Tempo mit Spitzen",
     "Drei Schwellenintervalle, danach zwei Sätze Tempo mit kurzen VO2max-Spitzen am Ende jeder Wiederholung.",
     flat(wu(20 * M, 0.45, 0.7), rep(3, (300, 1.0), (60, 0.5), True), S(10 * M, 0.5),
          sets(2, rep(3, [(150, TEMPO), (30, 1.18)], (60, 0.5), True), S(10 * M, 0.5)), cd(10 * M))),
    ("a-date-with-the-devil-ben-millar", "anaerobic", "Teufelsritt",
     "Drei Minuten-Vollgas-Stöße weit über der Schwelle, danach sechs 30-Sekunden-Spitzen. Für Bergsprints und "
     "kurze, steile Anstiege.",
     flat(wu(22 * M, 0.5, 0.65), rep(3, (20, 0.75, 120), (140, 0.6), True), rep(3, (60, 2.1), (480, 0.5)),
          S(10 * M, 0.5), rep(6, (30, 2.5), (300, 0.5)), cd(20 * M, 0.65, 0.5))),
    ("surge-and-settle", "overunder", "Stoßen und Beruhigen",
     "Drei Sätze mit je drei Wechseln aus drei Minuten deutlich über und zwei Minuten knapp unter der Schwelle.",
     flat(wu(30 * M, 0.45, 0.7), sets(3, rep(3, (180, 1.15), (120, 0.85), True), S(15 * M, 0.55)),
          cd(30 * M))),
    ("8x2-min-vo2-max", "vo2max", "VO2max 8 × 2",
     "Acht kurze VO2max-Intervalle mit gleich langer Pause. Ein Klassiker, der gut dosierbar bleibt.",
     flat(wu(30 * M, 0.45, 0.7), rep(8, (120, 1.25), (120, 0.5)), cd(30 * M))),
    ("fresh-and-fatigued-torque", "sprint", "Kraftantritte frisch und müde",
     "Fünf Antritte aus fast stehendem Rad im großen Gang, eine Stunde Grundlage mit zwei Sprints, dann die Antritte "
     "noch einmal mit müden Beinen.",
     flat(wu(20 * M, 0.45, 0.65), rep(5, (12, 1.8, 50), (240, 0.5)), S(10 * M, 0.5),
          S(25 * M, 0.6), S(10, SPRINT), S(300, 0.6), S(10, SPRINT), S(1780, 0.6), S(10 * M, 0.5),
          rep(5, (12, 1.8, 50), (240, 0.5)), cd(20 * M, 0.6, 0.45))),
    ("pre-loaded-30-15s", "vo2max", "30/15 mit Vorbelastung",
     "Jeder Satz beginnt mit fünf Minuten an der Schwelle, nach kurzer Pause folgen 16 × 30/15. Die Vorbelastung "
     "bringt die Sauerstoffaufnahme schnell nach oben.",
     flat(wu(30 * M, 0.5, 0.65),
          sets(3, flat(S(300, 1.0), S(60, 0.5), rep(16, (30, 1.25), (15, 0.6))), S(10 * M, 0.6)),
          cd(40 * M, 0.6, 0.45))),
    ("race-sim-climb-and-breakaway", "threshold", "Rennsimulation Anstieg und Ausreißversuch",
     "Nach einer Stunde Grundlage folgen Antritte, zwei Anstiegssimulationen, Tempo und zum Schluss ein "
     "Ausreißversuch mit Sprint.",
     flat(S(60 * M, Z2), rep(4, (60, 1.4), (540, 0.55)),
          rep(2, [(180, 1.0), (60, 1.18), (120, 0.9)], (180, 0.5)), S(10 * M, 0.5), S(20 * M, TEMPO),
          S(15, 1.8), S(270, 1.0), S(15, SPRINT), cd(33 * M, 0.6, 0.4))),
    ("hill-climb-staple", "vo2max", "Bergzeitfahren 5 × 8",
     "Fünf Intervalle zu acht Minuten knapp über der Schwelle. Das Tempo eines langen Bergzeitfahrens.",
     flat(S(180, 0.55), S(180, 0.6), S(180, 0.65), S(180, 0.7), S(180, 0.75),
          rep(5, (480, 1.06), (300, 0.45), True), S(15 * M, 0.55))),
    ("w-prime-crusher", "threshold", "W′-Brecher",
     "Drei Schwellenintervalle zum Vorermüden, danach zehn harte 30/15. Die letzte Wiederholung so hart es geht.",
     flat(wu(15 * M, 0.4, 0.65, 105), S(15 * M, 0.65, 95), rep(3, (300, 0.975, 95), (300, 0.55)),
          S(300, 0.55, 105), rep(10, (30, 1.3, 95), (15, 0.5)), S(300, 0.55, 105), S(15 * M, 0.65, 95),
          cd(10 * M, 0.55, 0.4, 105))),
    ("sweet-spot-cadence-mix", "sweetspot", "Sweet-Spot-Trittfrequenzleiter",
     "Vier Sweet-Spot-Blöcke, jeder mit höherer Trittfrequenz, von 70 bis 100 U/min.",
     flat(wu(15 * M, 0.44, 0.67, 105), S(9 * M, 0.91, 70), S(5 * M, 0.55, 95), S(9 * M, 0.91, 80),
          S(5 * M, 0.55, 95), S(9 * M, 0.91, 90), S(5 * M, 0.55, 95), S(9 * M, 0.91, 100),
          cd(15 * M, 0.56, 0.3, 105))),
    ("4x3-min-vo2max", "vo2max", "VO2max 4 × 3 mit Anlauf",
     "Eine kurze Steigerung bereitet auf vier Intervalle zu drei Minuten im VO2max-Bereich vor.",
     flat(wu(10 * M, 0.4, 0.65, 105), S(180, 0.7), S(180, 0.8), S(120, 0.95), S(10 * M, 0.55, 105),
          rep(4, (180, 1.12), (180, 0.55, 95)), cd(5 * M, 0.55, 0.4, 105))),
    ("over-and-unders-3x10m", "overunder", "Over-Under 3 × 10 mit 20/40",
     "Drei Blöcke zu zehn Minuten im Wechsel aus 20 Sekunden über und 40 Sekunden unter der Schwelle.",
     flat(wu(10 * M, 0.4, 0.65, 105), S(180, 0.8), S(60, 0.95), S(5 * M, 0.55, 105),
          sets(3, rep(10, (20, 1.12), (40, 0.82), True), S(5 * M, 0.55, 105)), cd(5 * M, 0.55, 0.4, 105))),
    ("critical-power-cp-test", "test", "CP-Test mit 5 und 12 Minuten",
     "Ein Sprint, dann fünf und zwölf Minuten so hart wie möglich. Die Maximalphasen sind freie Fahrt: der Trainer "
     "gibt keine Leistung vor.",
     flat(wu(10 * M, 0.4, 0.65, 105), S(180, 0.8), S(5 * M, 0.55, 100), free(15), S(15 * M, 0.55, 100),
          free(5 * M), S(15 * M, 0.55, 100), free(12 * M), cd(10 * M, 0.55, 0.4, 100))),
    ("endurance-race-simulation", "endurance", "Langer Renntag mit Anstiegen",
     "Zwei Stunden Grundlage, zwei wechselhafte Anstiege und zum Schluss drei Sätze kurzer Sprints.",
     flat(wu(15 * M, 0.4, 0.65, 105), S(120 * M, Z2, 95),
          rep(2, [(120, 1.12), (180, 0.82), (240, 0.98), (60, 1.12)], (300, 0.55, 105)),
          S(15 * M, Z2, 95), sets(3, rep(3, (10, SPRINT), (120, 0.5)), S(300, 0.5)), cd(15 * M, 0.65, 0.4, 105))),
    ("tempo-lactate-flush-intervals", "tempo", "Tempo 4 × 10 mit lockeren Phasen",
     "Vier zügige Tempoblöcke, dazwischen kurze ruhige Phasen.",
     flat(wu(15 * M, 0.45, 0.7), rep(4, (600, 0.875), (300, 0.6), True), cd(15 * M))),
    ("over-under-lactate-clearance", "overunder", "Over-Under 5 × 8",
     "Fünf Blöcke zu acht Minuten: vier Minuten an der Schwelle, vier Minuten im Tempobereich.",
     flat(wu(15 * M, 0.45, 0.7), rep(5, [(240, 0.975), (240, 0.75)], (240, 0.5)), cd(15 * M))),
    ("threshold-sustain-after-long-endurance", "sweetspot", "Sweet Spot nach drei Stunden",
     "Drei Stunden Grundlage, danach drei Intervalle im Sweet Spot. Trainiert Leistung bei Ermüdung.",
     flat(S(20 * M, 0.62), S(180 * M, 0.7), rep(3, (600, 0.925), (300, 0.65), True), cd(15 * M))),
    ("fatigue-threshold-intervals", "threshold", "Schwelle nach drei Stunden",
     "Drei Stunden Grundlage, danach fünf Schwellenintervalle zu sechs Minuten.",
     flat(S(20 * M, 0.62), S(180 * M, 0.7), rep(5, (360, 0.975), (180, 0.62), True), cd(15 * M))),
    ("the-flatline-base-builder", "endurance", "Grundlage in drei Blöcken",
     "Drei gleiche Blöcke aus ruhiger Grundlage, einer zügigeren Viertelstunde und kurzer Entlastung.",
     flat(wu(10 * M, 0.5, 0.55), sets(3, flat(S(30 * M, 0.58, 90), S(15 * M, 0.7, 90), S(5 * M, 0.48)), []),
          cd(10 * M, 0.5, 0.45))),
    ("the-cp-stable", "threshold", "Schwelle 4 × 8 mit Stufenstart",
     "Nach einer kurzen Stufenleiter folgen vier Intervalle zu acht Minuten an der Schwelle.",
     flat(S(15 * M, 0.58), S(180, 0.65), S(180, 0.75), S(180, 0.85), S(120, 0.95), S(30, 1.5), S(5 * M, 0.5),
          rep(4, (480, 1.0), (240, 0.5)), S(10 * M, 0.5), cd(10 * M, 0.5, 0.45))),
    ("the-grind", "threshold", "Kraftausdauer 4 × 5 am Berg",
     "Vier Intervalle knapp über der Schwelle mit nur 50 bis 60 U/min, eingebettet in Grundlage.",
     flat(S(15 * M, 0.58), S(30 * M, 0.62), rep(4, (300, 1.05, 55), (300, 0.48)), S(10 * M, 0.5),
          S(30 * M, 0.62), cd(10 * M, 0.5, 0.45))),
    ("e-racing-power-vo2-surges-michal-pustula", "vo2max", "VO2max mit Attacken 4 × 5",
     "Fünf Minuten im VO2max-Bereich, alle 90 Sekunden unterbrochen von einer 15-Sekunden-Attacke. Wie ein "
     "Online-Rennen.",
     flat(wu(9 * M, 0.45, 0.7), rep(3, (30, 1.2), (90, 0.5), True), rep(4, _surges5(), (240, 0.5)),
          S(10 * M, 0.5))),
    ("threshold-builder-over-unders-michal-pustula", "overunder", "Over-Under 3 × 9",
     "Drei Blöcke mit je drei Wechseln aus zwei Minuten knapp unter und einer Minute knapp über der Schwelle.",
     flat(wu(15 * M, 0.45, 0.7), sets(3, rep(3, (120, 0.96), (60, 1.06), True), S(5 * M, 0.5)),
          S(13 * M, 0.5))),
    ("durability-efforts-on-fatigue-time-crunched-michal-pustula", "threshold", "Durchhalten unter Ermüdung",
     "Eine Stunde Grundlage mit Sweet-Spot-Einlagen, danach Schwellenintervalle und kurze Spitzen. Kompakt, aber "
     "fordernd.",
     flat(S(15 * M, 0.6), rep(3, [(12 * M, 0.685), (8 * M, 0.88)], []), rep(4, (240, 1.05), (240, 0.55), True),
          rep(3, (30, 1.5), (90, 0.5), True), S(10 * M, 0.5))),
    ("anaerobic-capacity-1-minute-repeats-michal-pustula", "anaerobic", "Anaerob 2 × 5 × 1",
     "Zwei Sätze mit fünf Minutenintervallen bei 150 %. Hart, kurz und klar strukturiert.",
     flat(wu(11 * M, 0.45, 0.7), rep(2, (20, 1.8, 110), (120, 0.5), True),
          sets(2, rep(5, (60, 1.5), (120, 0.5)), S(6 * M, 0.5)), S(10 * M, 0.5))),
    ("sprint-power-max-efforts-michal-pustula", "sprint", "Maximale Sprints 8 × 12",
     "Acht Sprints zu zwölf Sekunden mit voller Erholung, dazu drei kurze Antritte aus dem Stand.",
     flat(wu(11 * M, 0.45, 0.7), rep(3, (10, 0.9, 130), (60, 0.5), True), rep(8, (12, SPRINT), (180, 0.5), True),
          rep(3, (8, SPRINT, 60), (120, 0.5), True), S(10 * M, 0.5))),
    ("4x5min-vo2-warm-down", "vo2max", "VO2max 4 × 5 mit langem Ausfahren",
     "Vier Intervalle zu fünf Minuten, danach eine halbe Stunde ruhiges Ausfahren.",
     flat(S(5 * M, 0.5), S(5 * M, 0.75), rep(3, (30, 1.2), (120, 0.6), True), rep(4, (300, 1.1), (180, 0.5), True),
          S(30 * M, 0.5))),
    ("classic-heat-session", "endurance", "Kurze Stufen und lange Grundlage",
     "Drei Stufen bis an die Schwelle, danach 45 Minuten ruhig. Gut für Tage, an denen es warm im Keller ist.",
     flat(S(5 * M, 0.5), S(5 * M, 0.75), S(5 * M, 0.6), S(5 * M, 0.8), S(5 * M, 0.9), S(5 * M, 1.0),
          S(45 * M, 0.5))),
    ("heat-maintenance", "recovery", "Lockere Erhaltungsrunde",
     "Kurz aufwärmen, dann 40 Minuten ganz locker.",
     flat(S(5 * M, 0.5), S(2 * M, 0.6), S(3 * M, 0.7), S(40 * M, 0.5))),
    ("devo-performance-coaching-stochastic-threshold", "overunder", "Wechselnde Schwelle 3 × 12",
     "Drei Blöcke zu zwölf Minuten im Wechsel aus 80 Sekunden knapp unter und 40 Sekunden knapp über der Schwelle.",
     flat(wu(30 * M, 0.55, 0.7), sets(3, rep(6, (80, 0.95), (40, 1.05), True), S(8 * M, 0.5)),
          cd(30 * M, 0.7, 0.55))),
    ("devo-performance-coaching-fat-max", "endurance", "Fettstoffwechsel 3 × 30",
     "Drei halbe Stunden an der oberen Grenze der Grundlage, dazwischen ruhiger.",
     flat(wu(40 * M, 0.55, 0.7), rep(3, (30 * M, 0.765), (15 * M, 0.6)), cd(30 * M, 0.7, 0.55))),
    ("devo-performance-durability", "endurance", "Langer Ausdauertag mit Akzenten",
     "Fünf Stunden mit kurzen VO2max-Spitzen am Anfang, langen Blöcken an der oberen Grundlage und zum Schluss "
     "zwei Sätze 40/20.",
     flat(S(20 * M, 0.62), rep(4, (120, 1.15), (60, 0.48)), S(60 * M, 0.62), rep(2, (40 * M, 0.765), (20 * M, 0.62)),
          S(60 * M, 0.62), sets(2, rep(10, (40, 1.2), (20, 0.75), True), S(6 * M, 0.55)),
          cd(30 * M, 0.65, 0.55))),
    ("devo-performance-torque-work", "tempo", "Kraftausdauer 6 × 4 mit niedriger Trittfrequenz",
     "Sechs Blöcke im Tempobereich mit nur 40 bis 45 U/min. Baut Kraft auf dem Rad auf.",
     flat(wu(40 * M, 0.55, 0.7), rep(6, (240, 0.84, 42), (240, 0.45)), cd(40 * M, 0.65, 0.55))),
    ("vo2-30-15-s", "vo2max", "30/15 3 × 12",
     "Drei Blöcke zu zwölf Minuten mit 30 Sekunden hart und 15 Sekunden zügig.",
     flat(S(16 * M, Z2), ramp(4 * M, 0.8, 1.0), sets(3, rep(16, (30, 1.2), (15, 0.75), True), S(10 * M, 0.48)),
          cd(10 * M, 0.55, 0.4))),
    ("3x10-over-unders", "overunder", "Over-Under 3 × 10 mit 1/1",
     "Drei Blöcke zu zehn Minuten im Minutenwechsel zwischen 110 und 90 %.",
     flat(S(16 * M, Z2), ramp(4 * M, 0.8, 1.0), sets(3, rep(5, (60, 1.1), (60, 0.9), True), S(5 * M, 0.48)),
          cd(10 * M, 0.55, 0.4))),
    ("30-60-s", "vo2max", "30/60 4 × 5",
     "Vier Blöcke zu fünf Minuten: 30 Sekunden deutlich über der Schwelle, 60 Sekunden genau an der Schwelle.",
     flat(S(14 * M, Z2), ramp(4 * M, 0.8, 1.0),
          sets(4, flat(rep(3, (30, 1.275), (60, 1.01), True), S(30, 1.275)), S(150, 0.45)), cd(10 * M, 0.55, 0.4))),
    ("over-the-top-attacks", "vo2max", "Attacken über die Kuppe",
     "Drei Sätze, die einen Rennanstieg nachstellen: Sprint, VO2max, Schwelle, kurze Pause, Sprint und noch einmal "
     "Schwelle.",
     flat(wu(15 * M, 0.45, 0.75),
          sets(3, flat(S(30, SPRINT), S(90, 1.18), S(210, 1.0), S(30, 0.5), S(20, SPRINT), S(210, 1.03)),
               S(10 * M, 0.5)), cd(15 * M))),
    ("high-torque-hill-efforts", "vo2max", "VO2max mit Kraft 4 × 4",
     "Vier VO2max-Intervalle mit 60 bis 70 U/min, dazwischen lange lockere Phasen mit hoher Trittfrequenz.",
     flat(S(15 * M, 0.6), ramp(5 * M, 0.6, 0.9), rep(4, (240, 1.15, 65), (16 * M, 0.55, 95), True), cd(20 * M))),
    ("negative-split-tt-effort", "threshold", "Zeitfahren mit negativem Split",
     "Drei Blöcke zu zehn Minuten: erst knapp unter, dann knapp über der Schwelle. Lehrt, ein Zeitfahren klug "
     "einzuteilen.",
     flat(S(9 * M, 0.6), ramp(6 * M, 0.6, 0.95), rep(3, [(300, 0.95), (300, 1.05)], (300, 0.5), True), cd(15 * M))),
    ("vo2-2u2", "vo2max", "VO2max 6 × 2 × 2",
     "Sechs Sätze mit je zwei Intervallen zu zwei Minuten und nur 30 Sekunden Pause dazwischen.",
     flat(wu(15 * M, 0.45, 0.7), S(60, 1.2), S(5 * M, Z2),
          sets(6, rep(2, (120, 1.18), (30, 0.5)), S(270, 0.5)), cd(32 * M))),
    ("lactate-clearance-variable-over-unders", "overunder", "Wechselnde Over-Unders",
     "Drei Sätze Over-Unders mit unterschiedlichen Längen: die Spitzen werden kürzer und härter, die Unter-Phasen "
     "bleiben zügig.",
     flat(wu(35 * M, 0.45, 0.7), S(60, 1.25), S(12 * M, Z2), rep(5, (75, 1.075), (105, 0.85), True), S(6 * M, 0.5),
          rep(5, (45, 1.22), (135, 0.875), True), S(6 * M, 0.5), rep(6, (60, 1.125), (90, 0.85), True),
          S(4 * M, 0.5), cd(30 * M))),
    ("40-20s-pre-post-threshold", "threshold", "40/20 vor und nach der Schwelle",
     "40/20-Serien rahmen drei lange Intervalle knapp unter der Schwelle ein, jedes mit einem kurzen harten Start.",
     flat(wu(40 * M, 0.45, 0.7), S(60, 1.22), S(4 * M, 0.6), rep(8, (40, 1.25), (20, 0.5)), S(10 * M, Z2),
          sets(3, flat(S(30, 1.2), S(690, 0.935)), S(6 * M, 0.5)), S(4 * M, Z2), rep(8, (40, 1.25), (20, 0.5)),
          S(36 * M, Z2))),
    ("vo2-step-downs", "vo2max", "VO2max abwärts 5 × 6",
     "Fünf Blöcke zu sechs Minuten, in denen die Leistung alle 90 Sekunden eine Stufe sinkt.",
     flat(wu(20 * M, 0.45, 0.7), S(60, 1.22), S(9 * M, 0.6),
          sets(5, ladder(90, [1.2, 1.115, 1.075, 1.025], []), S(3 * M, 0.5)), cd(20 * M))),
]


# --- Ausgabe ---------------------------------------------------------------

def to_dicts(segs: list[Seg]) -> list[dict]:
    out = []
    for d, a, b, cad in segs:
        s = {"durationSec": int(d), "powerStart": a, "powerEnd": b, "cadence": cad}
        out.append(s)
    # identische Nachbarn zusammenfassen
    merged: list[dict] = []
    for s in out:
        m = merged[-1] if merged else None
        if (m and s["powerStart"] == s["powerEnd"] == m["powerStart"] == m["powerEnd"]
                and s["cadence"] == m["cadence"] and s["powerStart"] is not None):
            m["durationSec"] += s["durationSec"]
        else:
            merged.append(s)
    return merged


def cadence_cues(segs: list[dict], cues: list[dict], total: int) -> list[dict]:
    extra = []
    t = 0
    prev = None
    for s in segs:
        c = s.get("cadence")
        if c and c != prev and s["kind"] in ("work", "recovery") and s["durationSec"] >= 20:
            if c <= 70:
                text = f"Trittfrequenz runter auf etwa {c} U/min. Kraftvoll treten, Oberkörper ruhig."
            elif c >= 105:
                text = f"Trittfrequenz hoch auf etwa {c} U/min. Locker und rund bleiben."
            else:
                text = f"Trittfrequenz etwa {c} U/min."
            hit = next((x for x in cues if t <= x["atSec"] <= t + 3), None)
            if hit:
                # allgemeine Trittfrequenz-Tipps durch den konkreten Wert ersetzen
                kept = [p for p in re.split(r"(?<=[.!])\s+", hit["text"]) if "U/min" not in p]
                hit["text"] = " ".join(kept + [text])
                hit["durationSec"] = max(hit["durationSec"], 12)
            else:
                extra.append({"atSec": t + 1, "text": text, "durationSec": 8})
        prev = c
        t += s["durationSec"]
    allc = sorted(cues + extra, key=lambda c: c["atSec"])
    out: list[dict] = []
    for c in allc:
        if out and c["atSec"] <= out[-1]["atSec"]:
            c = {**c, "atSec": out[-1]["atSec"] + 2}
        out.append(c)
    for a, b in zip(out, out[1:]):
        a["durationSec"] = max(2, min(a["durationSec"], b["atSec"] - a["atSec"]))
    return [c for c in out if c["atSec"] < total]


def build(wid: str, name: str, cat: str, lead: str | None, segs: list[Seg]) -> dict:
    ss = to_dicts(segs)
    wl.label_kinds(ss)
    short, long_ = dq.structure(ss, cat if cat != "test" else "threshold")
    total = sum(s["durationSec"] for s in ss)
    if name is None:
        name = f"{wl.CATEGORIES[cat]} {short} ({round(total / 60)} min)"
    tss, if_ = wl.load_metrics(ss)
    w = {"id": wid, "name": name, "category": cat, "structure": long_, "durationSec": total,
         "tss": tss, "intensityFactor": if_, "segments": [wl.round_seg(s) for s in ss]}
    desc = wl.describe(w)
    w["description"] = f"{lead} {desc}" if lead else desc
    w["cues"] = cadence_cues(w["segments"], wl.make_cues(w), total)
    del w["structure"]
    return w


def write(path: Path, source: dict, ws: list[dict]) -> None:
    ids = Counter(w["id"] for w in ws)
    assert max(ids.values()) == 1, [k for k, v in ids.items() if v > 1]
    for w in ws:
        assert w["category"] in wl.CATEGORIES, w["id"]
        assert all(s["durationSec"] > 0 for s in w["segments"]), w["id"]
    order = list(wl.CATEGORIES)
    ws.sort(key=lambda w: (order.index(w["category"]), w["durationSec"], w["name"]))
    doc = {"formatVersion": 1, "source": source, "workouts": ws}
    path.write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{path.name}: {len(ws)} Workouts")
    for w in ws:
        print(f"  {w['name']:52s} {w['durationSec'] // 60:4d} min  TSS {w['tss']:3d}  {len(w['cues'])} Hinweise")


SOURCE_CI = {
    "name": "Cycling Intervals",
    "url": "https://cyclingintervals.com",
    "license": "keine Lizenz angegeben",
    "attribution": "Intervallstrukturen nach cyclingintervals.com. Namen, Beschreibungen und Texthinweise von "
                   "Kellerkind.",
}
SOURCE_VK = {
    "name": "Vekta Workout Library",
    "url": "https://joinvekta.com/workout-library",
    "license": "keine Lizenz angegeben",
    "attribution": "Intervallstrukturen nach der Vekta Workout Library (Vekta SAS), Critical Power als FTP "
                   "gelesen. Namen, Beschreibungen und Texthinweise von Kellerkind.",
}


def load(name: str) -> list[dict]:
    return json.loads((ROOT / "assets" / "workouts" / name).read_text(encoding="utf-8"))["workouts"]


def keep(w: dict, index: wl.DupIndex) -> bool:
    """Dubletten eigener oder bereits übernommener Workouts weglassen."""
    dup = index.find(w)
    if dup:
        print(f"  Dublette: {w['id']} ({w['name']}) wie {dup['id']} ({dup['name']})")
        return False
    index.add(w)
    return True


def main() -> int:
    index = wl.DupIndex(load("kellerkind.json"))
    ci = []
    seen = set()
    for oid, cat, segs in CI:
        w = build("ci-" + oid, None, cat, None, segs)
        assert w["name"] not in seen, w["name"]
        seen.add(w["name"])
        if keep(w, index):
            ci.append(w)
    write(ROOT / "assets" / "workouts" / "cyclingintervals.json", SOURCE_CI, ci)
    vk = [build("vk-" + dq.slug(slug), name, cat, lead, segs) for slug, cat, name, lead, segs in VK]
    vk = [w for w in vk if keep(w, index)]
    write(ROOT / "assets" / "workouts" / "vekta.json", SOURCE_VK, vk)
    return 0


if __name__ == "__main__":
    sys.exit(main())
