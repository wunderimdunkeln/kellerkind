# Kellerkind

Indoor-Radtraining für Windows, später auch iPad, mit Flutter. Steuert Smarttrainer über Bluetooth FTMS. Bedienung, Struktur und Release-Ablauf stehen in der [README](README.md).

## Befehle

| Zweck | Befehl |
| --- | --- |
| Starten | `flutter run -d windows` |
| Statische Prüfung | `flutter analyze` |
| Tests | `flutter test` |
| Mockups neu zeichnen | `flutter test test/render_mockups_test.dart --dart-define=MOCKUPS=true` |

- Unter Linux brauchen die Tests `libgtk-3-dev libx11-dev libxi-dev`. Overlay-Steuerung gibt es nur unter Windows, der Linux-Lauf deckt sie nicht ab.
- Die Flutter-Version steht als `FLUTTER_VERSION` in `ci.yml` und `release.yml`. Immer beide ändern.

## Aufbau

- `lib/app_state.dart` erzeugt alle gemeinsamen Objekte einmal in `main()`. Ohne `dataDir` wird nichts gespeichert, so laufen die Tests.
- Zustand läuft über `ValueNotifier` und `ChangeNotifier`, ohne weiteres Paket.
- `lib/coach/` ist reines Dart ohne Flutter. Die Regeln des Trainingsberaters stehen in `lib/coach/README.md`.
- Neue Einstellungen kommen in `lib/settings/app_settings.dart` als `ValueNotifier` dazu, mit je einer Zeile in `toJson` und `_apply`.

## Regeln

- **Importe**: Widgets kommen aus `package:material_ui/material_ui.dart`, nicht aus `package:flutter/material.dart`.
- **Gestaltung**: `docs/design/README.md` ist verbindlich. Eckig, flach, ohne Schatten und Verläufe, Farbe nur mit Bedeutung. Werte aus `lib/theme/tokens.dart` verwenden.
- **Sprache**: Bezeichner und Codekommentare auf Englisch, Oberfläche, Changelog und Dokumentation auf Deutsch.
- **Changelog**: Jeder PR trägt eine Zeile unter »Unveröffentlicht« in `CHANGELOG.md` ein, in Worten für Fahrer. Reine Interna ausgenommen.
- **Version und Release**: `version:` in `pubspec.yaml` nur im Release-PR ändern. Den Release-Workflow startet der Nutzer.
- **Strava**: Das Repository ist öffentlich. Client-ID und Secret kommen nur über `--dart-define` oder Repository-Secrets und nie in CI-Artefakte. Gespeicherte Strecken nach sieben Tagen löschen, das verlangt Stravas API-Richtlinie.
- **Konto**: Das Firebase-Projekt gehört zu mybrevet, die Firestore-Regeln liegen dort. Neue Felder unter `users/{uid}/prefs/kellerkind` brauchen dort eine Anpassung.
- **Hardware**: Trainer, Pulsgurt und Overlay lassen sich in der Cloud nicht prüfen. Im PR nennen, was am Gerät zu testen ist.
