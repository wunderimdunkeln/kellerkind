import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/update/app_version.dart';
import 'package:kellerkind/update/changelog.dart';
import 'package:kellerkind/update/release_notes_view.dart';
import 'package:kellerkind/update/update_overlay.dart';
import 'package:kellerkind/update/update_service.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> release(
  String tag, {
  bool prerelease = false,
  String? body,
}) => {
  'tag_name': tag,
  'draft': false,
  'prerelease': prerelease,
  'body': body ?? 'Neu in $tag',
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

  group('UpdateService.parseReleases', () {
    final current = AppVersion.tryParse('1.0.5')!;

    test('finds the installer of the newest release', () {
      final info = UpdateService.parseReleases([
        release('v1.0.6'),
        release('v1.1.0'),
        release('v1.0.4'),
      ], current)!;
      expect(info.version.toString(), '1.1.0');
      expect(info.assetName, 'kellerkind-setup-1.1.0.exe');
      expect(info.downloadUrl.toString(), 'https://example.com/setup.exe');
      expect(info.size, 1234);
    });

    test('collects the notes of every skipped version, newest first', () {
      final info = UpdateService.parseReleases([
        release('v1.0.4'),
        release('v1.0.5'),
        release('v1.0.6'),
        release('v1.0.7', body: '  '),
        release('v1.1.0', body: '### Neu\n- Changelog'),
      ], current)!;
      expect(info.changes.map((c) => c.version.toString()), ['1.1.0', '1.0.6']);
      expect(info.changes.first.notes, '### Neu\n- Changelog');
    });

    test('ignores same, older and pre-releases', () {
      expect(
        UpdateService.parseReleases([
          release('v1.0.5'),
          release('v1.0.4'),
          release('v1.0.9', prerelease: true),
        ], current),
        isNull,
      );
    });

    test('falls back to the newest release that has an installer', () {
      final broken = release('v1.0.8')..['assets'] = <dynamic>[];
      final info = UpdateService.parseReleases([
        broken,
        release('v1.0.7'),
      ], current)!;
      expect(info.version.toString(), '1.0.7');
      expect(
        UpdateService.parseReleases([
          release('v1.0.6')..['assets'] = <dynamic>[],
        ], current),
        isNull,
      );
    });
  });

  group('Changelog', () {
    const md = """# Changelog

Intro text.

## Unveröffentlicht

## 1.1.0 – 19.12.2026

### Neu
- Gebündelte Updates
  mit Changelog

## 1.0.17 – 18.12.2026
- Alt
""";

    test('finds the section of a version', () {
      final s = changelogSectionFor(md, 'v1.1.0')!;
      expect(s.title, '1.1.0 – 19.12.2026');
      expect(s.body, startsWith('### Neu'));
      expect(s.body, isNot(contains('Alt')));
      expect(changelogSectionFor(md, '1.0.17')!.body, '- Alt');
      expect(changelogSectionFor(md, '1.2.0'), isNull);
      expect(parseChangelog(md).first.isEmpty, isTrue);
    });

    test(
      'CHANGELOG.md starts with "Unveröffentlicht", releases are filled',
      () {
        final sections = parseChangelog(
          File('CHANGELOG.md').readAsStringSync(),
        );
        expect(sections.first.title, kUnreleasedHeading);
        for (final s in sections.skip(1)) {
          expect(s.version, isNotNull, reason: s.title);
          expect(s.isEmpty, isFalse, reason: s.title);
        }
      },
    );

    test('note blocks: headings, bullets with continuation lines', () {
      final blocks = parseNoteBlocks(changelogSectionFor(md, '1.1.0')!.body);
      expect(blocks.length, 2);
      expect(blocks[0], isA<NoteHeading>());
      expect(blocks[1], isA<NoteBullet>());
      expect(blocks[1].text, 'Gebündelte Updates mit Changelog');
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
      changes: [
        ReleaseNotes(
          AppVersion.tryParse('1.0.2')!,
          '### Neu\n- Trainingspläne',
        ),
      ],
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
    expect(find.text('Was ist neu'), findsOneWidget);
    expect(find.text('Trainingspläne'), findsOneWidget);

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
