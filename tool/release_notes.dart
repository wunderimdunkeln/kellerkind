// Prints the CHANGELOG.md section for a version, as release notes.
//
//   dart tool/release_notes.dart 1.1.0 [--after v1.0.17]
//
// Exits with an error when the section is missing or empty, or when the
// version is not newer than the one after `--after` (the last release), so
// the release workflow cannot publish an update without a changelog.
import 'dart:io';

import 'package:kellerkind/update/app_version.dart';
import 'package:kellerkind/update/changelog.dart';

Never fail(String message) {
  // stdout is the notes file, so errors go to stderr only.
  stderr.writeln(message);
  exit(1);
}

void main(List<String> args) {
  final rest = [...args];
  String? after;
  final i = rest.indexOf('--after');
  if (i >= 0) {
    after = i + 1 < rest.length ? rest[i + 1] : '';
    rest.removeRange(i, i + 1 < rest.length ? i + 2 : i + 1);
  }
  if (rest.length != 1) {
    stderr.writeln(
      'Aufruf: dart tool/release_notes.dart <version> [--after <tag>]',
    );
    exit(64);
  }
  final version = rest.single;
  final v =
      AppVersion.tryParse(version) ??
      fail('"$version" ist keine Versionsnummer.');
  final last = AppVersion.tryParse(after);
  if (last != null && !(v > last)) {
    fail(
      'Version $v in pubspec.yaml ist nicht neuer als das letzte Release '
      '$last. Erst den Release-PR mit der neuen Version mergen.',
    );
  }
  final section = changelogSectionFor(
    File('CHANGELOG.md').readAsStringSync(),
    v.toString(),
  );
  if (section == null) {
    fail(
      'CHANGELOG.md hat keinen Abschnitt "## $v". '
      'Erst "## $kUnreleasedHeading" in "## $v – <Datum>" umbenennen.',
    );
  }
  if (section.isEmpty) fail('Der Abschnitt "## $v" in CHANGELOG.md ist leer.');
  stdout.writeln(section.body);
}
