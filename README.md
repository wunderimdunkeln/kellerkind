# Kellerkind

Indoor-Radtraining für Windows (später auch iPad), gebaut mit Flutter.
Steuert einen Smarttrainer im ERG-Modus über Bluetooth FTMS und liest
Puls von einem Bluetooth-Brustgurt.

Getestete Zielgeräte: Wahoo Kickr (aktuelle Firmware mit FTMS) und Garmin HRM Pro.

## Stand

Schritt 1 von 4: Geräteanbindung. Die App zeigt einen Testbildschirm mit
Leistung, Trittfrequenz, Puls und Geschwindigkeit und lässt dich eine
Zielleistung setzen.

## Starten unter Windows

Voraussetzungen: [Flutter SDK](https://docs.flutter.dev/get-started/install/windows/desktop)
und Visual Studio 2022 mit der Workload „Desktopentwicklung mit C++“.

```
flutter pub get
flutter run -d windows
```

Alternativ lädt jeder CI-Lauf eine fertige Windows-Version als Artefakt
`kellerkind-windows` hoch (unter *Actions* im Repo).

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
   Für die CI-Builds die beiden Werte als Repository-Secrets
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
- `lib/ui/` Bildschirme
- `lib/workouts/` Workout-Modell und Bibliothek
- `assets/workouts/` mitgelieferte Workouts (über 1.500, Quellen und Format im dortigen README)
- `tools/` Skripte, die die Workout-Dateien erzeugen
- `lib/export/` Fahrtaufzeichnung, FIT-Export und Strava-Upload
- `test/` Tests für die Protokoll-Decoder
