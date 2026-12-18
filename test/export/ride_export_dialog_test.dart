import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:kellerkind/export/ride_export_dialog.dart';
import 'package:kellerkind/export/strava/strava_client.dart';
import 'package:kellerkind/export/strava/strava_config.dart';
import 'package:kellerkind/export/strava/strava_token.dart';
import 'package:kellerkind/export/strava_exporter.dart';
import 'package:material_ui/material_ui.dart';

import 'fit_test_helpers.dart';

StravaExporter exporter(StravaConfig config, {StravaToken? token}) =>
    StravaExporter(
      StravaClient(
        config: config,
        tokenStore: MemoryTokenStore(token),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      ),
    );

Future<void> pump(WidgetTester t, StravaExporter ex) async {
  await ex.refresh();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RideExportDialog(ride: sampleRide(), exporter: ex),
      ),
    ),
  );
}

void main() {
  testWidgets('without Strava credentials only FIT save is offered', (t) async {
    await pump(t, exporter(const StravaConfig(clientId: '', clientSecret: '')));
    expect(find.text('FIT-Datei speichern'), findsOneWidget);
    expect(find.text('Mit Strava verbinden'), findsNothing);
    expect(find.textContaining('nicht eingerichtet'), findsOneWidget);
    expect(find.textContaining('NP 200 W'), findsOneWidget);
    // Title field starts with the workout name.
    expect(find.text('Sweet Spot 2x10'), findsOneWidget);
  });

  testWidgets('offers connect, then upload once connected', (t) async {
    const cfg = StravaConfig(clientId: '1', clientSecret: 's');
    await pump(t, exporter(cfg));
    expect(find.text('Mit Strava verbinden'), findsOneWidget);

    await pump(
      t,
      exporter(
        cfg,
        token: StravaToken(
          accessToken: 'a',
          refreshToken: 'r',
          expiresAt: DateTime.utc(2100),
          athleteName: 'Markus K',
        ),
      ),
    );
    expect(find.text('Zu Strava hochladen'), findsOneWidget);
    expect(find.text('Strava: Markus K'), findsOneWidget);
  });
}
