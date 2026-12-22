# Trainingsberater (`lib/coach/`)

Schlägt für heute eine Einheit vor. Unter den Vorschlägen ist immer genau ein
individuell erzeugtes Workout, die übrigen kommen aus der Bibliothek. Reines Dart, ohne Flutter-Abhängigkeit, damit
Player, Profil und Oberfläche es unabhängig nutzen können.

```dart
final coach = Coach((await WorkoutLibrary.load()).workouts);
final plan = coach.suggest(
  SessionRequest(
    availableMinutes: 60,
    recovery: RecoveryState.normal,
    goal: TrainingGoal.ftp,
    date: DateTime.now(),
  ),
  history, // TrainingHistory aus dem Profil
  saved: app.customWorkouts.generated, // abgeschlossene erzeugte Workouts
);
plan.primary.workout;     // Workout, direkt abspielbar
plan.primary.reasons;     // deutsche Begründungen für die Anzeige
plan.alternatives;        // andere Quelle, zweite Kategorie, ggf. FTP-Test
```

## Eingaben

| Eingabe | Typ | Wirkung |
|---|---|---|
| Verfügbare Zeit | `availableMinutes` | Bibliothek: 70–100 % der Zeit, Generator: exakt |
| Erholungszustand | `RecoveryState` (Erschöpft, Müde, Normal, Frisch) | fließt in die Belastbarkeit |
| Ziel | `TrainingGoal` (Grundlage, FTP, Anstiege/VO2max, Sprint, Lange Ausfahrten, Polarisiert) | Gewichte je Kategorie |
| Wunschkategorie | `category`, optional | überschreibt die automatische Wahl |
| Verlauf | `TrainingHistory` aus `CompletedRide`s | Form, Fortschritt, Abwechslung |

## Ablauf

1. **Belastbarkeit** (`Readiness`): Gefühl (−2 bis +1), Form aus dem Verlauf
   (TSB < −30: −2, < −20: −1, > 10: +1; erst ab Fitness 15), zwei harte Tage
   in Folge (−1), heute schon ≥ 40 TSS (−1). Ergebnis: Ruhetag, Erholung,
   zurückhaltend, normal oder sehr gut erholt. Dazu die RPE der letzten
   Einheiten (`rpe.dart`): letzte Einheit der vergangenen zwei Tage mit
   RPE ≥ 9 (−1, außer schon wegen zwei harter Tage abgezogen); die letzten
   2–3 Einheiten der Woche im Schnitt ≥ 1,5 härter als erwartet (−1) oder
   ≥ 1,5 leichter (+1).
2. **Kategorie**: erlaubt sind je nach Belastbarkeit nur bestimmte Kategorien
   (zurückhaltend: bis Sweet Spot). Unter den Zielkategorien gewinnt die mit
   dem größten Rückstand in den letzten 14 Tagen. Nach einem harten Tag werden
   harte Kategorien abgewertet (außer bei sehr guter Erholung).
3. **Ziel-Stufe**: aktuelle Fortschrittsstufe der Kategorie, je nach
   Belastbarkeit −1,5 (Erholung), −0,5 (machbar), +0,5 (produktiv) oder
   +1,2 (herausfordernd).
4. **Auswahl**: bestes Bibliotheks-Workout nach Stufe, Dauer und Abwechslung
   (in den letzten 14 Tagen gefahrene werden abgewertet). Liegt es mehr als
   0,8 Stufen daneben, wird das erzeugte Workout zum Hauptvorschlag, sonst
   steht es als Alternative daneben.
5. **Erzeugtes Workout**: kommt aus dem Workout Builder
   (`lib/builder/workout_proposals.dart`). Von den passenden Vorschlägen ist
   jeden Tag ein anderer dran; gespeicherte und kürzlich gefahrene kommen nur,
   wenn es nichts Neues gibt. Unter 20 Minuten springt `generator.dart` ein.

## Bewertung

Nach einem Workout fragt die App, ob es gut oder schlecht war
(`CompletedRide.liked`). Es zählt die letzte Bewertung je Workout
(`TrainingHistory.ratings`): Gute bekommen bei der Auswahl einen Bonus von
0,5 Stufen, schlechte werden nicht mehr vorgeschlagen (FTP-Tests nur, wenn
kein anderer passt).

## Schwierigkeitsstufen (`difficulty.dart`)

Je Kategorie 1,0 bis 10,0. Grundlage ist die Zeit oberhalb einer
Kategorieschwelle (z. B. Sweet Spot ab 84 % FTP), gewichtet mit dem Quadrat
der relativen Intensität und der Blocklänge. Geeicht wird linear an der
Bibliothek: Stufe 1 = 5. Perzentil, Stufe 10 = 95. Perzentil der Kategorie.

## Fortschritt (`ProgressionLevels`)

Wird aus dem Verlauf nachgerechnet, nichts muss extra gespeichert werden.
Nach jeder Einheit fragt die App die RPE ab (1–10, Borg CR10, für die
ganze Einheit) und ob sie abgebrochen wurde. Die RPE wird mit der
erwarteten verglichen: Grundwert je Kategorie (Regeneration 2, Grundlage 4,
Tempo 5, Sweet Spot 6, Schwelle 7, Over-Under 7,5, VO2max 8, Anaerob 8,5,
Sprint 7) plus 0,4 je Stufe, die die Einheit über der eigenen liegt. Aus der
Abweichung wird ein Gefühl (`feelingFromRpe`): ≤ −1,5 Leicht, < +1 Machbar,
< +2 Hart, sonst oder bei RPE 10 Am Limit. Ältere Einträge ohne RPE nutzen
das direkt angegebene Gefühl (`RideFeeling`):

| Gefühl | Einheit über eigener Stufe | Einheit darunter |
|---|---|---|
| Leicht | Stufe der Einheit + 0,3 | + bis 0,3 |
| Machbar | Stufe der Einheit + 0,1 | + bis 0,2 |
| Hart | 80 % der Differenz + 0,1 | + 0,05 |
| Am Limit | 60 % der Differenz | unverändert |
| Abgebrochen | min(eigene, Einheit) − 0,3 | |

Ohne Training länger als 10 Tage sinken alle Stufen um 0,1 pro Woche.
Neue Kategorien starten bei Stufe 3.

## Generator (`generator.dart`)

Baut Einrollen, Intervallblock, ggf. lockere Grundlage als Füller und
Ausfahren. Durchsucht je Kategorie Intervalllänge, Intensität und
Wiederholungen und nimmt die Kombination, die der Ziel-Stufe am nächsten
kommt und die Zeit am besten nutzt. Hinweise auf Deutsch zu Beginn jedes
Intervalls, zur Halbzeit langer Intervalle und in den Pausen. TSS und IF
werden wie in `tool/workoutlib.py` berechnet. FTP-Tests werden nicht
erzeugt, nur aus der Bibliothek angeboten (spätestens alle 6 Wochen).

## Anbindung

- **Player**: nach dem Training `CompletedRide` mit `level: coach.levelOf(workout)`,
  gefahrener TSS, `rpe` und ggf. `feeling: RideFeeling.failed` anlegen.
- **Profil**: `TrainingHistory.toJson()` / `fromJson()` speichern.
