# Kellerkind

Indoor-Radtraining für Windows (später auch iPad), gebaut mit Flutter.
Steuert einen Smarttrainer im ERG-Modus über Bluetooth FTMS und liest
Puls von einem Bluetooth-Brustgurt.

Getestete Zielgeräte: Wahoo Kickr (aktuelle Firmware mit FTMS) und Garmin HRM Pro.

## Stand

Schritt 1 von 4: Geräteanbindung. Die App zeigt einen Testbildschirm mit
Leistung, Trittfrequenz, Puls und Geschwindigkeit und lässt dich eine
Zielleistung setzen.

## Installieren und Updates

Unter [Releases](https://github.com/wunderimdunkeln/kellerkind/releases/latest)
liegt `kellerkind-setup-<version>.exe`. Einmal installieren, ohne
Adminrechte, nach `%LOCALAPPDATA%\Programs\Kellerkind`. Windows SmartScreen
warnt beim ersten Mal, weil der Installer nicht signiert ist
(„Weitere Informationen“ → „Trotzdem ausführen“).

Danach aktualisiert sich die App selbst: Beim Start prüft sie das neueste
Release und bietet unten rechts „Jetzt aktualisieren“ an. Ein Klick lädt den
Installer, installiert still und startet Kellerkind neu.

Jeder Push auf `main` baut automatisch ein neues Release
(`.github/workflows/release.yml`, Version `1.0.<Laufnummer>`). Für einen
Versionssprung `version:` in `pubspec.yaml` ändern, z. B. auf `1.1.0`.

## Starten unter Windows (Entwicklung)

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

## Struktur

- `lib/ble/` Bluetooth: FTMS-Protokoll, Herzfrequenz, Geräteverwaltung
- `lib/ui/` Bildschirme
- `lib/update/` Update-Prüfung und Installation
- `installer/` Inno-Setup-Skript für den Windows-Installer
- `lib/workouts/` Workout-Modell und Bibliothek
- `assets/workouts/` mitgelieferte Workouts (über 1.500, Quellen und Format im dortigen README)
- `tools/` Skripte, die die Workout-Dateien erzeugen
- `test/` Tests für die Protokoll-Decoder
