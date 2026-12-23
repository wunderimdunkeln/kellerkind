# Changelog

Was in welchem Kellerkind-Update steckt. Neue Einträge kommen beim Mergen
unter „Unveröffentlicht“. Für ein Update wird diese Überschrift in die
Versionsnummer umbenannt (siehe „Updates veröffentlichen“ in der README).
Der Abschnitt einer Version ist zugleich der Text, den die App beim
Update-Angebot unter „Was ist neu“ zeigt.

Gruppen: **Neu**, **Verbessert**, **Behoben**.

## Unveröffentlicht

### Verbessert
- Strecken folgen jetzt den echten Straßen und Wegen: Beim Öffnen gleicht
  Kellerkind die GPS-Spur mit der Karte ab, damit GPS-Fehler nicht mehr als
  Schlenker in der Straße landen. Wo die Karte keinen passenden Weg kennt oder
  das Internet fehlt, bleibt die aufgezeichnete Spur.
- Steigungen näher an der Wirklichkeit: Auf Straßen und Wegen kommen die Höhen
  jetzt aus Geländevermessungen statt von Strava. Kurze Rampen bleiben so
  steil, wie sie sind, und Brücken und Tunnel werden nicht mehr zu Tälern und
  Bergen. Wo es keine Vermessung gibt, gelten weiter die Höhen von Strava.
  Höhenmeter und steilste Stelle einer Strecke können sich dadurch ändern.

## 1.0.27 – 23.12.2026

### Neu
- Echte Umgebung auf den Strecken: Kellerkind zeichnet Berge, Seen, Flüsse,
  Wälder, Felder, Gebäude, Kreuzungen und Nachbarstraßen jetzt dort, wo sie
  wirklich sind. Die Umgebung entsteht beim ersten Fahren aus
  OpenStreetMap- und Höhendaten und wird zusammen mit der Strecke
  gespeichert. Danach brauchst du für diese Strecke weder Strava noch
  Internet, bis sie nach sieben Tagen abläuft. Ohne Kartendaten bleibt es
  bei der erfundenen Landschaft.
- Kurven und Kehren auf den Strecken folgen dem echten Verlauf. Häuser,
  Bäume, Boden, Straßen und Berge behalten dabei ihren festen Platz, und in Serpentinen
  siehst du die Straße über und unter dir.
- Drei Themes für die Strecken: „Klar“ ist die bisherige Ansicht,
  „Belleville“ führt als Zeichentrickfilm ins Frankreich der 60er Jahre, und
  in der „Nachtfahrt“ fährst du unter Mond und Sternen im Licht deines
  Scheinwerfers. „Belleville“ zeichnet türkisen Himmel, ockerfarbenes Land
  und rissige Straßen voller Schlaglöcher. Orte sehen aus wie französische
  Dörfer, große Städte wie das Paris von damals, mit bröckelndem
  Putz in Ocker und Rostrot, alten Ladenschildern, Wandreklame und
  Fernsehantennen. Du wählst das Theme auf der Seite der Strecke oder
  direkt vor dem Start; Kellerkind merkt sich deine Wahl.
- Die Straße ist so breit wie die echte: Eine Bundesstraße ist breiter als
  eine Nebenstraße oder ein Feldweg, und auf schmalen Wegen fehlen die
  weißen Linien. Die Breite richtet sich nach der Straßenart in der Karte.
- Strecken in 3rd Person fahren: Du siehst deinen Fahrer von hinten, eine
  gezeichnete Figur mit langer Nase und mächtigen Waden. Sie tritt in deiner
  Trittfrequenz, legt sich in die Kurven, geht bei schweren Gängen, im Sprint
  und an langen Anstiegen aus dem Sattel, macht sich in der Abfahrt klein und
  setzt beim Anhalten einen Fuß ab. Du wählst die Kamera auf der Seite der
  Strecke oder vor dem Start und wechselst während der Fahrt mit der Taste C.
- Workouts auf einer Strecke fahren: Auf der Seite eines Workouts wählst du
  über „Auf einer Strecke fahren“ eine deiner Strecken als Kulisse. Der
  Trainer hält weiter die Watt des Workouts, die Steigung ändert nur dein
  Tempo auf der Strecke. Eine eigene Kachel zeigt Tempo, Steigung und
  gefahrene Distanz. Ist die Strecke zu Ende, beginnt sie von vorn.

### Verbessert
- Bäume, Häuser und Masten gleiten auf den Strecken ruhig vorbei, statt in
  Kurven zu springen, und wachsen in der Ferne ins Bild.
- In der 1st Person bewegt sich die Kamera jetzt mit: Sie wippt mit jedem
  Tritt, neigt sich in die Kurven und schwankt stärker, wenn du aus dem Sattel
  gehst.
- Die Streckenliste zeigt keine Indoor-Fahrten mehr, auch keine virtuellen
  (Zwift und ähnliche) und keine Fahrten ohne GPS-Verlauf.

## 1.0.26 – 22.12.2026

### Neu
- Generiertes Workout im Trainingsvorschlag: Neben den Workouts aus der
  Bibliothek bietet dir der Vorschlag immer auch genau ein neu generiertes
  an, gebaut wie die Vorschläge im Workout Builder und passend zu Zeit,
  Tagesform und Stufe. Fährst du es zu Ende, landet es in der
  Workoutbibliothek (Quelle „Generiert“) und lässt sich dort wieder fahren,
  bearbeiten und löschen.
- Workouts bewerten: Am Ende einer Einheit gibst du an, ob das Workout gut
  oder schlecht war. Gute schlägt Kellerkind eher wieder vor, schlechte
  nicht mehr. Die Bibliothek zeigt deine Bewertung am Workout.

## 1.0.25 – 22.12.2026

### Neu
- Strecken aus Strava nachfahren: Über „Strecken“ auf der Startseite
  öffnest du deine gefahrenen Touren und gespeicherten Routen und fährst
  ihr Höhenprofil nach. Der Trainer stellt den Widerstand nach der Steigung
  ein, dein Tempo ergibt sich aus Leistung, Gewicht und Steigung. Dazu
  zeichnet Kellerkind eine Straße mit den Anstiegen und Kurven deiner
  Strecke durch eine erfundene Landschaft; im durchsichtigen Overlay bleibt
  sie weg, damit dein Video zu sehen ist. Der Coach kündigt Anstiege und
  Kuppen an. Mit ↑/↓ stellst du ein, wie viel der Steigung der Trainer
  nachbildet. Für private Routen Strava einmal trennen und neu verbinden.
- Workout Builder: In der Workoutbibliothek stellst du über „Workout bauen“
  eigene Workouts zusammen, mit Intervallserien, Rampen, freier Fahrt,
  Trittfrequenz und eigenen Hinweistexten. Profil, Dauer, TSS und IF
  rechnen beim Bauen mit. Selbst gebaute Workouts stehen oben in der
  Bibliothek (Quelle „Selbst gebaut“) und lassen sich jederzeit bearbeiten,
  kopieren und löschen. Mit „Kopie bearbeiten“ wird jedes andere Workout zur
  Vorlage.
- Vorschläge im Workout Builder: Über „Vorschlag erstellen“ gibst du an,
  was du trainieren willst, wie lange, wie hart und mit welchem Aufbau.
  Kellerkind baut daraus neue Workouts, teils nach Mustern der
  Trainingslehre, teils nach Workouts aus der Bibliothek, und erklärt,
  wozu sie gut sind. Die Härte richtet sich nach deinem Trainingsverlauf.
  Einen Vorschlag übernimmst du mit einem Klick und änderst ihn, wie du
  willst.
- Live-Kurven im Trainingsverlauf: Deine gemessene Leistung und dein Puls
  laufen während der Fahrt als Linien mit, in der Kachel-Ansicht, in der
  Ansicht Minimal und im kleinen Overlay-Fenster. Die Leistung lässt sich
  direkt mit den geplanten Blöcken vergleichen und hat immer die Farbe der
  Zone, in der du gerade fährst.

### Verbessert
- Tempo und Distanz im Workout entsprechen jetzt dem, was du mit deiner
  Leistung auf ebener Straße fährst, statt dem Wert des Trainers. Hat
  Strava mindestens drei passende flache Außenfahrten mit Leistungsmesser,
  rechnet Kellerkind mit deinen eigenen Werten, sonst mit üblichen. Was
  gilt, steht in den Einstellungen unter Strava.
- Farben im Trainingsverlauf umgedreht: Was noch kommt, ist vollfarbig, was
  du schon gefahren bist, nur noch leicht in seiner Zone eingefärbt. Auch
  die Vorschau in Bibliothek und Tagesvorschlag ist jetzt vollfarbig.
- Rampen im Trainingsverlauf wechseln die Farbe genau dort, wo sie in eine
  andere Leistungszone übergehen.
- Gekoppelte Geräte verbinden sich beim Start schneller: Kellerkind
  verbindet Trainer und Pulsgurt einzeln, sobald sie auftauchen, statt auf
  beide zu warten, und sucht in kürzeren Abständen weiter. Die Startseite
  zeigt für beide, ob sie verbunden sind (grün) oder gesucht werden (gelb).
- „Trennen“ hebt die Kopplung nicht mehr auf. Das Gerät verbindet sich beim
  nächsten Start wieder; zum Entkoppeln gibt es „Vergessen“.

### Behoben
- Gekoppelte Geräte tauchen nicht mehr in der Gerätesuche auf.
- „Suchen“ hielt das automatische Verbinden an, bis die Suche gestoppt
  wurde. Beides läuft jetzt gleichzeitig.

## 1.0.24 – 19.12.2026

### Neu
- RPE-Abfrage nach dem Training: Direkt unter „Geschafft!“ fragt
  Kellerkind, wie anstrengend die Einheit war (1 sehr leicht bis
  10 maximal), dazu „Nicht geschafft“. Der Tagesvorschlag vergleicht das
  mit dem, was für das Workout zu erwarten war: Fühlt sich ein Training
  leichter an, wird es schneller schwerer; war die letzte Einheit sehr hart
  oder fühlten sich mehrere härter an als erwartet, plant er in den
  nächsten Tagen mehr Erholung ein. Im Trainingsverlauf steht die RPE bei
  jeder Fahrt.

## 1.0.23 – 19.12.2026

### Neu
- Absturzsicherung: Eine laufende Fahrt wird alle 30 Sekunden und bei
  jeder Pause zwischengespeichert. Stürzt Kellerkind ab, wird das Fenster
  geschlossen oder ein Update installiert, bietet die App beim nächsten
  Start an, an derselben Stelle weiterzufahren oder die Fahrt so zu
  speichern, wie sie ist. Weiterfahren geht per Knopf oder einfach durch
  Lostreten.
- Schließt du das Fenster während einer Fahrt, fragt Kellerkind vorher
  nach.
- Jede beendete Fahrt wird automatisch als FIT-Datei im Ordner `rides`
  der App-Daten abgelegt, auch wenn du sie nicht exportierst.
- Die App merkt sich Smarttrainer und Pulsgurt und verbindet sie beim
  Start von selbst, sobald sie eingeschaltet sind. „Trennen“ auf der
  Geräteseite vergisst ein Gerät wieder.
- Bricht die Verbindung ab, verbindet die App das Gerät von selbst neu.
- Verliert der Trainer mitten im Workout die Verbindung, pausiert das
  Workout. Ist er wieder da, geht es weiter, sobald du lostrittst oder
  Start drückst. Mit „Ohne Trainer weiter“ fährst du auch ohne ihn weiter.
- In der Steuerleiste zeigt ein Bluetooth-Knopf, ob der Trainer verbunden
  ist, und öffnet die Geräteseite, ohne das Workout zu beenden.
- FTP-Tests werden ausgewertet: nach Rampentest, 20-Minuten-Test, 2×8,
  Critical-Power-Test, langem FTP-Test und Leistungsprofil zeigt die
  Zusammenfassung deine neue FTP und wie sie berechnet wurde. Mit einem
  Klick übernimmst du sie ins Profil, „Rückgängig“ stellt den alten Wert
  wieder her. Darunter siehst du die Ergebnisse deiner bisherigen Tests.
- Beim Rampentest springt die Fahrt ins Ausfahren, sobald nichts mehr geht:
  wenn du aufhörst zu treten oder länger als 15 Sekunden unter der Hälfte
  des Ziels bleibst.

### Verbessert
- Nach einer Pause beginnt der Trainer mit leichter Last und steigt über
  einige Sekunden wieder auf das Ziel, statt sofort die volle Leistung zu
  verlangen.

### Behoben
- Nach einem Verbindungsabbruch blieben Leistung, Trittfrequenz und Puls
  auf dem letzten Wert stehen und landeten so auch in der Aufzeichnung.
  Jetzt zeigt die App „–“, und es wird nichts Falsches aufgezeichnet.
- Nach einem Neuverbinden bekam der Trainer im ERG-Modus kein Ziel mehr,
  bis das nächste Intervall begann.

## 1.0.22 – 19.12.2026

### Neu
- 34 neue eigene Workouts mit deutschen Texthinweisen, darunter weitere
  Tests (8-Minuten-Test, 5-Minuten-Test, langer FTP-Test,
  Leistungsprofil, Critical Power), Sweet Spot 4×10, 3×15, 2×20 und 2×30,
  Schwelle 3×10, 4×8 und 3×15, Criss-Cross, drei Over-Under-Varianten,
  VO2max 5×5, 6×3, 40/20, 15/15 und 4×8 nach Seiler, anaerobe
  Minutenintervalle, rollende Sprints, Antritte aus dem Stand,
  Kraftausdauer mit niedriger Trittfrequenz sowie Grundlage über 2 und 3
  Stunden.

### Verbessert
- Die Steuerleiste ist während der Fahrt ausgeblendet. Sie erscheint, wenn
  die Maus an den oberen Bildschirmrand kommt, oder an die Stelle, an die
  du die Leiste verschoben hast, und verschwindet kurz nachdem die Maus sie
  verlassen hat. Verschieben geht weiter am Griff links. Vor dem Start
  bleibt sie sichtbar.
- Die Workoutbibliothek ist aufgeräumt: rund 470 doppelte oder überflüssige
  Workouts sind entfernt, vor allem fast gleiche Varianten und dutzende
  gleichmäßige Grundlagenfahrten in 5-Minuten-Schritten.

### Behoben
- Einige gleichmäßige Grundlagenfahrten hießen fälschlich „Regeneration“.

## 1.0.21 – 18.12.2026

### Neu
- Die Workoutbibliothek lässt sich nach Länge, TSS, IF, Name, Kategorie
  und Quelle sortieren, auf- oder absteigend.
- Neuer Filter nach Quelle: eigene Workouts, Domestique, Cycling Intervals
  oder Vekta. Jedes Workout zeigt in der Liste, woher es stammt.
- Das kleine Overlay-Fenster ist zurück, als zusätzliche Option neben dem
  Vollbild-Overlay: alles in einer Kachel, immer im Vordergrund, frei
  verschiebbar und mit einstellbarer Deckkraft (Taste K oder Knopf in der
  Steuerleiste).

### Verbessert
- Die Strava-Anmeldung liegt jetzt verschlüsselt im Windows-Anmeldespeicher
  statt als lesbare Datei im Benutzerordner. Bestehende Verbindungen werden
  beim ersten Start übernommen.

## 1.0.20 – 18.12.2026

### Neu
- Die App startet mit dem Tagesvorschlag. Die Workoutbibliothek öffnest du
  über den Button „Workoutbibliothek“.

### Verbessert
- Seitentitel ohne „Kellerkind“ davor.
- Updates kommen gebündelt statt nach jeder Änderung, jedes mit Changelog.
- Der Update-Hinweis zeigt „Was ist neu“. Wer Versionen übersprungen hat,
  sieht die Änderungen aller Versionen seit der installierten.

## 1.0.19 – 18.12.2026

### Neu
- Overlay-Ansicht „Minimal“ (Taste M): nur die Zahlen am Rand, flacher
  Trainingsverlauf unten, die Bildmitte bleibt frei für das Video.

## 1.0.17 – 18.12.2026

### Neu
- Workouts nach Cyclingintervals und Vekta in der Bibliothek.
- Trainingsverlauf in der App: Fitness, Ermüdung, Form, Wochen-TSS und
  Fahrten nach Monat.
- Overlay: durchsichtiger Hintergrund, Kacheln lassen sich verschieben und
  in der Größe ändern.

### Verbessert
- Strava-Aktivitäten tragen den Namen des Trainingsprogramms.

## 1.0.13 – 18.12.2026

### Neu
- Autostart beim Treten, sanfte Wattübergänge im ERG-Modus,
  Wiederanfahren nach einem Stopp.

### Verbessert
- Strava meldet „Verbunden“ erst, wenn die Anmeldung gespeichert ist.
- Ausgewählte Felder und Chips sind lesbar.

## 1.0.10 – 18.12.2026

### Neu
- Anmeldung mit dem mybrevet-Konto, FTP und Verlauf im Konto.
- Trainingsberater mit Strava-Verlauf, Schlaf und Tagesvorschlag.
- Overlay-Modus: Kellerkind über dem Video während der Fahrt.
- Einstellungsseite für Konto, Strava und Updates.

## 1.0.6 – 18.12.2026

### Behoben
- Workout-Liste lädt im installierten Build.

## 1.0.5 – 18.12.2026

### Neu
- Erste installierbare Version: Smarttrainer und Pulsgurt über Bluetooth,
  Workout-Bibliothek, Workout-Player mit ERG-Steuerung und Hinweisen,
  Export als FIT und zu Strava, Trainingsberater, automatische Updates.
