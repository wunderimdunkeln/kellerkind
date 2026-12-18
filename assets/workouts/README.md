# Workout-Bibliothek

| Datei | Quelle | Workouts | Lizenz |
|---|---|---|---|
| `kellerkind.json` | eigene Klassiker mit handgeschriebenen Hinweisen | 15 | Projektlizenz |
| `domestique.json` | [Domestique](https://github.com/platypus45/domestique), Stand `7c8d54f` | 1.549 | Apache-2.0, siehe `licenses/` |
| `cyclingintervals.json` | Strukturen nach [cyclingintervals.com](https://cyclingintervals.com), Texte eigen | 46 | keine Lizenz angegeben |
| `vekta.json` | Strukturen nach der [Vekta Workout Library](https://joinvekta.com/workout-library), Texte eigen | 54 | keine Lizenz angegeben |

Die Dart-Seite liegt in `lib/workouts/` (`Workout`, `WorkoutLibrary.load()`).

## Format (Version 1)

Eine Datei pro Quelle:

```json
{
  "formatVersion": 1,
  "source": {"name": "…", "url": "…", "license": "…", "attribution": "…"},
  "workouts": [
    {
      "id": "kk-sweetspot-3x12",
      "name": "Sweet Spot 3×12",
      "category": "sweetspot",
      "description": "Deutscher Fließtext",
      "durationSec": 3840, "tss": 69, "intensityFactor": 0.8,
      "segments": [
        {"durationSec": 600, "powerStart": 0.45, "powerEnd": 0.75, "kind": "warmup"},
        {"durationSec": 720, "powerStart": 0.9, "powerEnd": 0.9, "kind": "work", "cadence": 90}
      ],
      "cues": [
        {"atSec": 600, "text": "Block 1 von 3: 12 Minuten bei 90 %.", "durationSec": 12}
      ]
    }
  ]
}
```

- **Leistung** ist ein Anteil der FTP (`1.0` = 100 %). Gleiche Start- und
  Endleistung heißt konstant, sonst lineare Rampe. `null` heißt freie Fahrt:
  der Trainer gibt keine Leistung vor (z. B. beim 20-Minuten-Test).
- **kind**: `warmup`, `work`, `recovery`, `cooldown`, `free`.
- **category**: `recovery`, `endurance`, `tempo`, `sweetspot`, `threshold`,
  `overunder`, `vo2max`, `anaerobic`, `sprint`, `test`.
- **cues**: Texthinweise ab Sekunde `atSec`, sichtbar für `durationSec`.
  Sie überlappen sich nicht.
- `tss` und `intensityFactor` sind nach Coggan aus der Struktur berechnet
  (freie Fahrt zählt mit 60 %).

## Neu erzeugen

```
python3 -I tools/kellerkind_workouts.py
git clone --depth 1 https://github.com/platypus45/domestique /tmp/domestique
python3 -I tools/import_domestique.py /tmp/domestique/src/workouts
python3 -I tools/extra_workouts.py
```

Der Import bestimmt die Kategorie aus der Intervallstruktur, entfernt
Dubletten (gleiche Kategorie, gleicher Hauptteil, Dauer auf 5 Minuten
gerundet), verwirft FTP-Tests (dafür gibt es eigene) sowie ungültige Dateien
und erzeugt deutsche Namen, Beschreibungen und Hinweise.

## Geprüfte Quellen

| Quelle | Ergebnis |
|---|---|
| Domestique (GitHub, Apache-2.0) | übernommen. Laut NOTICE sind die Strukturen aus gemeinfreien Trainingsprotokollen abgeleitet, Namen und Texte eigene Arbeit. |
| Auuki (GitHub) | nicht übernommen: AGPL-3.0 würde die ganze App unter AGPL zwingen. |
| cyclingintervals.com | übernommen auf Wunsch von Markus (2026-12-18), obwohl keine Lizenz angegeben ist. Nur die Intervallstrukturen, Namen und Texte eigen. |
| Vekta Workout Library | übernommen auf Wunsch von Markus (2026-12-18). Die Nutzungsbedingungen von Vekta (Art. 8.2) untersagen das Vervielfältigen und Extrahieren von Inhalten der Plattform; übernommen sind nur die Intervallstrukturen, ohne Originaltexte, Fahrer- oder Teamnamen. Vekta gibt Leistung als Anteil der Critical Power an, Kellerkind liest das als FTP. Bereiche sind auf ihre Mitte gesetzt. Falls ein Rechteinhaber widerspricht: Datei und Eintrag in `WorkoutLibrary.assetFiles` entfernen. |
| Zwift-Workout-Sammlungen auf GitHub (whatsonzwift-Scrapes) | nicht übernommen: Inhalte gehören Zwift bzw. den Trainingsanbietern. |
| TrainerRoad, Wahoo SYSTM, TrainingPeaks | nicht übernommen: proprietär. |
