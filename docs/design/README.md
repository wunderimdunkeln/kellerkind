# Designsprache Kellerkind

Klar, hell, eckig. Die Oberfläche tritt zurück, Farbe hat immer eine Bedeutung.

![Training-Overlay](mockups/training-overlay.png)

## Grundregeln

1. **Hell und flach.** Weiße Flächen auf hellgrauem Papier, schwarze Schrift. Keine Schatten, keine Verläufe.
2. **Eckig.** Kein Radius, nirgends. Buttons, Karten, Eingabefelder, Dialoge und Chips sind Rechtecke. Das Theme setzt das global durch.
3. **Haarlinien statt Flächen.** Gliederung über 1-px-Linien (`KkColors.line`), Fokus und Primärbuttons in Tinte (`KkColors.ink`).
4. **Farbe nur mit Bedeutung.** Signalorange (`KkColors.accent`) steht für „jetzt / du / Ziel“: Fortschritt, Zielleistung, Coach-Hinweis. Die sieben Zonenfarben stehen für Intensität. Sonst bleibt alles schwarz-weiß.
5. **Zahlen stehen still.** Inter mit Tabellenziffern, damit Werte beim Zählen nicht springen.
6. **4-px-Raster.** Abstände aus `KkSpace` (4, 8, 12, 16, 24, 32).

## Training: Infos am Rand

Die Mitte des Bildschirms bleibt frei, damit ein Video hinter der App sichtbar ist. Alle Informationen sitzen in schmalen Panels an den Kanten:

| Position | Inhalt |
| --- | --- |
| oben links | aktuelles Intervall, Zone, Countdown, was danach kommt |
| oben rechts | Workout-Name, gefahrene und verbleibende Zeit, Fortschrittsbalken, Pause-Marke |
| unten, volle Breite | Leistung mit Zielwert, Puls, Trittfrequenz, Workout-Profil mit Positionsmarke und Live-Kurven |
| unten links, über dem Band | Coach-Hinweis, nur solange einer aktiv ist (oranger Randstreifen) |

Die Panels sind weiß mit einstellbarer Deckkraft (`panelOpacity`, Standard 0,92), damit das Video durchscheinen kann. Ein Test prüft, dass bei 1280×720 und 1920×1080 kein Panel in die mittleren 40 % × 30 % des Bildes ragt.

| | |
| --- | --- |
| ![1280×720](mockups/training-overlay-1280.png) | ![Pause, geringere Deckkraft](mockups/training-overlay-ohne-hinweis.png) |

## Leistungszonen (% FTP)

| Zone | Name | ab | Farbe |
| --- | --- | --- | --- |
| Z1 | Erholung | 0 % | Grau |
| Z2 | Grundlage | 56 % | Blau |
| Z3 | Tempo | 76 % | Grün |
| Z4 | Schwelle | 91 % | Gelb |
| Z5 | VO2max | 106 % | Orange |
| Z6 | Anaerob | 121 % | Rot |
| Z7 | Neuromuskulär | 151 % | Violett |

Jede Zone hat eine volle Farbe (Balken, Marker, noch kommender Teil des Profils) und eine helle Tönung (gefahrener Teil des Profils).

Im Workout-Profil ist Kommendes vollfarbig und Gefahrenes nur leicht in seiner Zone getönt. Rampen wechseln die Farbe genau dort, wo sie eine Zonengrenze überschreiten. Darüber liegen während der Fahrt die gemessenen Werte als Linien: Leistung in der Farbe ihrer Zone mit dunkler Kontur (`KkColors.powerTrace`, gleicher Maßstab wie die Blöcke, also direkt mit dem Plan vergleichbar), Puls in Pink (`KkColors.heartRateTrace`, fester Maßstab 40 bis 200 bpm über die volle Höhe). Der kleine Strich neben „Leistung“ und „Puls“ ist die Legende.

![Komponenten](mockups/komponenten.png)

## Im Code

| Datei | Inhalt |
| --- | --- |
| `lib/theme/tokens.dart` | Farben, Zonen, Abstände, Linien, Schriftstile, `formatClock` |
| `lib/theme/kellerkind_theme.dart` | `kellerkindTheme()`: Material-Theme, eckig und flach |
| `lib/ui/training/hud_data.dart` | `TrainingHudData`, `HudSegment`: reine Daten, die der Workout-Player liefert |
| `lib/ui/training/training_hud.dart` | `TrainingHud`, `HudPanel`, `CuePanel` |
| `lib/ui/training/workout_profile.dart` | `WorkoutProfile`: Blockdiagramm eines Workouts |
| `lib/ui/design_preview.dart` | Vorschau-Seite (in der App über „Designsprache“ auf dem Geräte-Bildschirm) |

Der Workout-Player baut pro Tick ein `TrainingHudData` und legt `TrainingHud` in einen `Stack` über das Video. Die HUD-Widgets kennen weder Bluetooth noch das Workout-Modell.

Neue Bildschirme nutzen die Tokens statt eigener Farben, Radien oder Schriftgrößen.

Mockups neu erzeugen:

```
flutter test test/render_mockups_test.dart --dart-define=MOCKUPS=true
```

Schrift: [Inter](https://github.com/rsms/inter), SIL Open Font License 1.1 (`assets/fonts/Inter-LICENSE.txt`).
