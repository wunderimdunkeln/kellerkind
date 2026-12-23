# Kellerkind

Indoor-Radtraining für Windows (später auch iPad), gebaut mit Flutter.
Steuert einen Smarttrainer im ERG-Modus über Bluetooth FTMS und liest
Puls von einem Bluetooth-Brustgurt.

Getestete Zielgeräte: Wahoo Kickr (aktuelle Firmware mit FTMS) und Garmin HRM Pro.

## Bedienung

1. Die Startseite zeigt den Tagesvorschlag. Über „Workoutbibliothek“ lässt
   sich auch selbst ein Workout aussuchen (Filter nach Kategorie und Dauer,
   Suche). Die FTP steht in den Einstellungen.
2. Über das Bluetooth-Symbol Trainer und Pulsgurt verbinden.
3. Workout starten. Die App setzt die Zielleistung im ERG-Modus, zeigt
   Hinweise und alle Werte am Bildschirmrand. Freie-Fahrt-Abschnitte
   schalten den Trainer auf flache Straße.
4. Nach der Fahrt gibt es eine Zusammenfassung (Ø Leistung, NP, TSS, Puls)
   und den Export als FIT-Datei oder zu Strava.

**Workout Builder**: In der Bibliothek auf „Workout bauen“, oder bei einem
vorhandenen Workout auf „Kopie bearbeiten“. Selbst gebaute Workouts liegen in
`custom_workouts.json` im Datenordner der App, nur auf diesem Computer. Der
Tagesvorschlag schlägt sie nicht vor, gefahrene zählen aber im Verlauf mit.
Dort landen auch die generierten Workouts aus dem Tagesvorschlag, sobald sie
einmal abgeschlossen sind (Quelle „Generiert“); diese schlägt er wieder vor.
„Vorschlag erstellen“ baut aus Kategorie, Dauer, Härte und Aufbau neue
Workouts: aus Mustern der Trainingslehre und aus angepassten Hauptteilen der
Bibliothek. Die Härte ist an den Stufen des Coaches gemessen, ein W'-Modell
sortiert nicht fahrbare Kombinationen aus (`workout_proposals.dart`).
Code: `lib/builder/` (Modell, Speicher, Vorschläge), `lib/ui/builder/` (Oberfläche).

Tastatur während der Fahrt: Leertaste = Pause/Weiter, ↑/↓ = Intensität
±1 %, → = Intervall überspringen, O = Overlay-Modus, K = kleines Overlay-Fenster, T = durchsichtiger
Hintergrund im Overlay-Modus, M = Ansicht Kacheln/Minimal, C = Kamera (auf
einer Strecke).

**Ansicht Minimal** (Knopf mit dem leeren Rahmen oder M): Statt der Kacheln
nur die Zahlen auf einer kleinen Hinterlegung (Intervall und Rest oben, Watt,
Puls und Trittfrequenz unten links) und ein flacher Trainingsverlauf am
unteren Rand. Die Mitte bleibt frei, im Overlay-Modus also ganz durchsichtig.
Auch hier lässt sich alles verschieben und skalieren; jede Ansicht merkt sich
ihre eigenen Plätze.

**Trainingsverlauf**: Was noch kommt, ist vollfarbig, Gefahrenes nur noch
leicht in seiner Zone eingefärbt. Rampen wechseln die Farbe an jeder
Zonengrenze. Darüber laufen die gemessene Leistung (in der Farbe ihrer Zone)
und der Puls (pink) live mit, in allen drei Ansichten. Die Leistung hat
denselben Maßstab wie die Blöcke, der Puls reicht von 40 (unten) bis 200 bpm
(oben).

**Steuerleiste**: Während der Fahrt ist sie ausgeblendet und erscheint, wenn
die Maus an den oberen Bildschirmrand oder an den Platz der Leiste kommt.

**Kacheln anpassen**: Jede Anzeige (Intervall, Gesamtzeit, Leistung, Puls,
Trittfrequenz, Profil, Coach-Hinweise) ist eine eigene Kachel und lässt sich
mit der Maus verschieben, die Steuerleiste am Griff links. Der Regler in der
Steuerleiste ändert die Größe aller Anzeigen (60–160 %), daneben die Deckkraft
der Kacheln. Der Zurücksetzen-Knopf bringt Plätze, Größe und Deckkraft auf den
Ursprung. Alles wird in `settings.json` gespeichert.

**Overlay-Modus**: Mit dem Bild-im-Bild-Symbol oder der Taste O bedeckt
Kellerkind den ganzen Bildschirm (ohne Taskleiste), rahmenlos und immer im
Vordergrund. Ist der durchsichtige Hintergrund an (Ebenen-Symbol oder T,
Standard), sieht man zwischen den Kacheln die Fenster dahinter, z. B. Netflix
oder YouTube im Browser, und Klicks neben den Kacheln gehen an dieses Fenster.
Ist er aus, hat Kellerkind wieder seinen normalen Hintergrund und alle Klicks
bleiben in der App. Das Vergrößern-Symbol oder O bringt das normale Fenster
zurück, am Ende der Fahrt passiert das automatisch.

**Kleines Fenster** (Taste K oder Knopf mit dem kleinen Rahmen): Die zweite
Overlay-Variante. Kellerkind wird zu einem kleinen, rahmenlosen Fenster
(480×270) unten rechts, immer im Vordergrund, mit allem in einer Kachel. Das
Fenster lässt sich mit der Maus verschieben, die Deckkraft mit −/+ einstellen
(30–100 %). Von dort geht es mit O ins Vollbild-Overlay und mit K oder dem
Vergrößern-Symbol zurück ins normale Fenster.

Tests unter Linux brauchen für window_manager die Pakete
`libgtk-3-dev libx11-dev libxi-dev`.

## Strecken aus Strava

„Strecken“ auf der Startseite listet gefahrene Touren und gespeicherte Routen.
Indoor-Fahrten (Rolle, virtuell oder ohne GPS-Verlauf) fehlen in der Liste.
Beim Öffnen lädt die App Distanz, Höhe und Verlauf und behält davon Höhen,
Kurven und Positionen in festem Abstand (20 m, ab 80 km Länge mehr):
höchstens 4.000 Punkte, rund 60 KB je Strecke. Die Dateien liegen in `routes/` und werden
nach sieben Tagen gelöscht, so lange erlaubt Stravas API-Richtlinie das
Speichern. Beim Trennen von Strava verschwinden sie sofort.

- **Verlauf**: Beim ersten Öffnen legt `road_matcher.dart` die GPS-Punkte auf
  die Straßen und Wege der Karte. Gesucht wird die wahrscheinlichste Folge von
  Wegen (Hidden-Markov-Modell): nah an der Spur, in ihrer Richtung und mit
  gleich langem Weg von Punkt zu Punkt. Weiter als 30 m entfernte Wege zählen
  nicht; ohne passenden Weg bleibt die Aufzeichnung. Die Distanz kommt
  weiter von Strava. Dauert das Laden der Karte über 20 Sekunden oder fehlt
  das Netz, fährt man die Aufzeichnung, und das nächste Öffnen versucht es
  erneut (`route_aligner.dart`).
- **Höhen**: Auf Straßen der Karte kommen sie aus den Geländevermessungen, die
  Mapterhorn als Kacheln anbietet (Zoom 13, ohne Konto, auch kommerziell),
  über 20 m geglättet. Brücken und Tunnel gehen gerade von Ende zu Ende. Ohne
  Straße oder Vermessung bleibt die Höhe von Strava (über 60 m geglättet) und
  wird an die Vermessung daneben angeschlossen (`surveyed_heights.dart`). Die
  AWS-Kacheln der Umgebung taugen dafür nicht: Sie enthalten Baumkronen.
- **Trainer**: FTMS-Simulation mit der geglätteten Steigung, höchstens eine
  Änderung pro Sekunde. ↑/↓ regelt den Anteil der Steigung (0–100 %).
- **Tempo**: Leistung, Gewicht, Luft- und Rollwiderstand (`SpeedProfile`) und
  Steigung. Bergab ist bei 65 km/h Schluss.
- **Workout auf einer Strecke**: Auf der Seite eines Workouts öffnet „Auf
  einer Strecke fahren“ die Streckenauswahl. Der Trainer hält weiter die Watt
  des Workouts (ERG) und bekommt keine Steigung; Leistung und Steigung
  bestimmen nur das Tempo im Bild. Ist die Strecke kürzer als das Workout,
  beginnt sie von vorn. Im Verlauf zählt die Fahrt als das Workout, die
  Aufzeichnung enthält Distanz und Höhe der Strecke
  (`lib/routes/workout_route.dart`).
- **Umgebung**: Land, Wasser, Straßen, Gebäude und Bergsilhouetten entstehen
  beim Fahren abschnittsweise (100 Punkte, etwa 2 km) aus Kartenkacheln und
  Höhendaten, zuerst das Stück vor dem Rad (`lib/routes/environment/`).
  Gespeichert wird nur, was die Ansicht zeigt (`routes/<id>.env`, etwa 5 KB je
  Kilometer); es verschwindet mit der Strecke. Kartendaten: OpenFreeMap
  (OpenStreetMap, höchstens 3.000 Kacheln und 50 MB je Fahrt). Gelände:
  Terrain Tiles auf AWS. Beide ohne Konto; die Server sehen, welche Kacheln
  entlang der Strecke geladen werden.
  Die Breite der gefahrenen Straße folgt ihrer Art in der Karte (`_roadOf` in
  `environment_builder.dart`), denn echte Breiten stehen nicht in den Kacheln.
- **Themes** (`lib/ui/routes/scene_theme.dart`): „Klar“, „Belleville“ und
  „Nachtfahrt“ ändern nur, wie gezeichnet wird, nicht, was wo steht. Ein
  Wechsel lädt deshalb nichts neu. Auswahl auf der Seite der Strecke und auf
  der Startkarte, gespeichert in `settings.json`. Farben stehen in
  `SceneLook`, die Zeichnungen der beiden neuen Themes in `scene_styles.dart`.
  Die Häuser von „Belleville“ (`scene_houses.dart`) sind Dorfhäuser, in dicht
  bebauten Teilen großer Städte Pariser Häuser. Was eine große Stadt ist,
  sagen die Ortsnamen der Karte (`EnvironmentBuilding.city`). Laternen,
  Warnschilder, Wandreklame und Antennen der 60er Jahre stehen in
  `scene_sixties.dart`; die Marken sind erfunden.
- **Kamera** (`lib/ui/routes/rider/`): 1st Person oder 3rd Person, Taste C
  wechselt, gespeichert in `settings.json`. `RiderMotion` macht aus
  Trittfrequenz, Leistung, Tempo, Steigung und Kurven eine Haltung (Kurbel,
  Neigung, Wiegetritt); in 1st Person bewegt sie die Augen, in 3rd Person die
  Figur, die `RiderPainter` zeichnet. Der Wiegetritt richtet sich nach der
  Kraft am Pedal, weil der Trainer nicht meldet, ob jemand steht.
- **Ohne Kartendaten** (kein Netz, kein GPS-Verlauf) wird die Landschaft aus
  Strecke und Position erfunden. Gezeichnet wird mit 30 Bildern pro Sekunde
  und nur, solange das Rad rollt.

Private Routen brauchen die Strava-Berechtigung `read_all`. Wer Strava vorher
verbunden hat, muss es dafür einmal trennen und neu verbinden.

## Installieren und Updates

Unter [Releases](https://github.com/wunderimdunkeln/kellerkind/releases/latest)
liegt `kellerkind-setup-<version>.exe`. Einmal installieren, ohne
Adminrechte, nach `%LOCALAPPDATA%\Programs\Kellerkind`. Windows SmartScreen
warnt beim ersten Mal, weil der Installer nicht signiert ist
(„Weitere Informationen“ → „Trotzdem ausführen“).

Danach aktualisiert sich die App selbst: Beim Start prüft sie das neueste
Release und bietet unten rechts „Jetzt aktualisieren“ an. Ein Klick lädt den
Installer, installiert still und startet Kellerkind neu.

Der Hinweis zeigt unter „Was ist neu“ den Changelog aller Versionen seit
der installierten.

## Updates veröffentlichen

Updates kommen gebündelt, nicht nach jedem Merge. Was in welchem Update
steckt, steht in [CHANGELOG.md](CHANGELOG.md).

1. **Jede Änderung** trägt in ihrem PR eine Zeile in `CHANGELOG.md` unter
   `## Unveröffentlicht` ein (Gruppen `### Neu`, `### Verbessert`,
   `### Behoben`), in Worten für Fahrer, nicht für Entwickler.
2. **Update vorbereiten**: Ein Release-PR benennt `## Unveröffentlicht` in
   `## <Version> – <Datum>` um (z. B. `## 1.1.0 – 19.12.2026`), setzt darüber
   ein neues, leeres `## Unveröffentlicht` und erhöht `version:` in
   `pubspec.yaml` auf dieselbe Version.
3. **Veröffentlichen**: Nach dem Merge auf GitHub unter
   Actions → Release → „Run workflow“ (Branch `main`) starten.
   Der Workflow bricht ab, wenn die Version nicht neuer als das letzte
   Release ist oder ihr Changelog-Abschnitt fehlt oder leer ist. Er baut den
   Installer und veröffentlicht das Release `v<Version>` mit genau diesem
   Abschnitt als Text.

Prüfen, was ins Release-Notes-Feld käme:
`dart tool/release_notes.dart 1.1.0`.

## Starten unter Windows (Entwicklung)

Voraussetzungen: [Flutter SDK](https://docs.flutter.dev/get-started/install/windows/desktop)
und Visual Studio 2022 mit der Workload „Desktopentwicklung mit C++“.

```
flutter pub get
flutter run -d windows
```

Alternativ lädt jeder CI-Lauf eine fertige Windows-Version als Artefakt
`kellerkind-windows` hoch (unter *Actions* im Repo, 7 Tage lang). Diese
Test-Builds enthalten keine Strava-Zugangsdaten, Strava geht darin also nicht.

Die Flutter-Version für CI und Release steht als `FLUTTER_VERSION` in
`.github/workflows/ci.yml` und `release.yml`, bitte immer in beiden ändern.

## Hinweise

- Andere Apps (Wahoo, Zwift, TrainerRoad) vorher schließen, sonst gibt der
  Trainer die Steuerung nicht frei.
- Der Garmin HRM Pro sendet nur, wenn er Hautkontakt hat. Gurt kurz anfeuchten.

## Strava-Export

Nach einer Fahrt kann die App die Fahrt als FIT-Datei speichern (geht immer)
oder direkt zu Strava hochladen (Sportart Radfahren, Unterart Indoor, als
Rollentraining markiert). FIT enthält Leistung, Trittfrequenz, Puls,
Geschwindigkeit und Distanz sowie NP, IF und TSS, wenn die FTP bekannt ist.

Einmalig einrichten:

1. Auf <https://www.strava.com/settings/api> eine API-Anwendung anlegen.
   Als *Authorization Callback Domain* `localhost` eintragen.
2. Client-ID und Client-Secret beim Bauen mitgeben:
   ```
   flutter run -d windows --dart-define=STRAVA_CLIENT_ID=12345 --dart-define=STRAVA_CLIENT_SECRET=...
   ```
   Für die Releases die beiden Werte als Repository-Secrets
   `STRAVA_CLIENT_ID` und `STRAVA_CLIENT_SECRET` hinterlegen. Die Werte
   niemals ins Repo committen.

Beim ersten Hochladen öffnet sich der Browser zur Strava-Anmeldung. Das
Token liegt danach pro Profil im App-Datenordner und wird automatisch
erneuert. Ohne Client-ID bietet der Dialog nur das Speichern der FIT-Datei an.

Einbinden (für den Workout-Player): pro Sekunde `RideRecorder.addSample(...)`
mit den aktuellen Werten aufrufen, am Ende `finish(...)` und
`showRideExportDialog(context, ride: ..., exporter: await StravaExporter.forProfile(profilId))`.

## Struktur

- `lib/ble/` Bluetooth: FTMS-Protokoll, Herzfrequenz, Geräteverwaltung
- `lib/player/` Workout-Player: Zeit, ERG-Steuerung, Aufzeichnung, HUD-Daten
- `lib/routes/` Strecken: Höhenprofil, Laden von Strava, Fahrt mit Steigung
- `lib/ui/` Bildschirme
- `lib/workouts/` Workout-Modell und Bibliothek
- `assets/workouts/` mitgelieferte Workouts (über 1.200, Quellen und Format im dortigen README)
- `tool/` Skripte: Workout-Dateien erzeugen, Release-Notes ausgeben
- `lib/export/` Fahrtaufzeichnung, FIT-Export und Strava-Upload
- `lib/update/` Update-Prüfung und Installation
- `installer/` Inno-Setup-Skript für den Windows-Installer
- `lib/coach/` Trainingsberater (Vorschläge, Schwierigkeitsstufen)
- `test/` Tests
