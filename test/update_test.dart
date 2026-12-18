import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/update/app_version.dart';
import 'package:kellerkind/update/update_overlay.dart';
import 'package:kellerkind/update/update_service.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> release(String tag, {bool prerelease = false}) => {
  'tag_name': tag,
  'draft': false,
  'prerelease': prerelease,
  'body': 'Neu: Workouts',
  'assets': [
    {
      'name': 'kellerkind-windows.zip',
      'browser_download_url': 'https://example.com/zip',
    },
    {
      'name': 'kellerkind-setup-${tag.substring(1)}.exe',
      'browser_download_url': 'https://example.com/setup.exe',
      'size': 1234,
    },
  ],
};

class FakeUpdateService extends UpdateService {
  FakeUpdateService(this.result) : super(currentVersion: '1.0.1');
  final UpdateInfo? result;
  @override
  bool get enabled => true;
  @override
  Future<UpdateInfo?> check() async => result;
  @override
  Future<File> download(
    UpdateInfo info, {
    void Function(double?)? onProgress,
  }) => throw const HttpException('offline');
}

void main() {
  group('AppVersion', () {
    test('parses tags and build suffixes', () {
      expect(AppVersion.tryParse('v1.0.42').toString(), '1.0.42');
      expect(AppVersion.tryParse('1.0.42+42').toString(), '1.0.42');
      expect(AppVersion.tryParse(''), isNull);
      expect(AppVersion.tryParse('main'), isNull);
    });

    test('compares numerically, not as text', () {
      expect(
        AppVersion.tryParse('1.0.10')! > AppVersion.tryParse('1.0.9')!,
        isTrue,
      );
      expect(
        AppVersion.tryParse('1.1')! > AppVersion.tryParse('1.0.99')!,
        isTrue,
      );
      expect(AppVersion.tryParse('1.0'), AppVersion.tryParse('1.0.0'));
    });
  });

  group('UpdateService.parseRelease', () {
    final current = AppVersion.tryParse('1.0.5')!;

    test('finds the installer of a newer release', () {
      final info = UpdateService.parseRelease(release('v1.0.6'), current)!;
      expect(info.version.toString(), '1.0.6');
      expect(info.assetName, 'kellerkind-setup-1.0.6.exe');
      expect(info.downloadUrl.toString(), 'https://example.com/setup.exe');
      expect(info.size, 1234);
    });

    test('ignores same, older and pre-releases', () {
      expect(UpdateService.parseRelease(release('v1.0.5'), current), isNull);
      expect(UpdateService.parseRelease(release('v1.0.4'), current), isNull);
      expect(
        UpdateService.parseRelease(
          release('v1.0.9', prerelease: true),
          current,
        ),
        isNull,
      );
    });

    test('ignores releases without installer', () {
      final r = release('v1.0.6')..['assets'] = <dynamic>[];
      expect(UpdateService.parseRelease(r, current), isNull);
    });
  });

  test('dev builds without version never check', () {
    expect(UpdateService(currentVersion: '').enabled, isFalse);
  });

  testWidgets('overlay offers the update and survives a failed download', (
    tester,
  ) async {
    final info = UpdateInfo(
      version: AppVersion.tryParse('1.0.2')!,
      downloadUrl: Uri.parse('https://example.com/setup.exe'),
      assetName: 'kellerkind-setup-1.0.2.exe',
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => UpdateOverlay(
          service: FakeUpdateService(info),
          checkDelay: Duration.zero,
          child: child!,
        ),
        home: const Scaffold(body: Text('Home')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(find.text('Version 1.0.2 ist verfügbar'), findsOneWidget);

    await tester.tap(find.text('Jetzt aktualisieren'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Update fehlgeschlagen'), findsOneWidget);

    await tester.tap(find.text('Später'));
    await tester.pump();
    expect(find.textContaining('ist verfügbar'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });
}
