/// Reads `CHANGELOG.md`. Pure Dart: the release workflow uses it through
/// `tool/release_notes.dart`, so it must not import Flutter.
///
/// Format (one section per version, newest first):
///
/// ```markdown
/// ## Unveröffentlicht
/// - noch nicht veröffentlicht
///
/// ## 1.1.0 – 19.12.2026
/// ### Neu
/// - Punkt
/// ```
library;

/// Heading of the section that collects changes until the next update.
const kUnreleasedHeading = 'Unveröffentlicht';

class ChangelogSection {
  const ChangelogSection(this.title, this.body);

  /// Heading text after `## `, e.g. `1.1.0 – 19.12.2026`.
  final String title;

  /// Markdown below the heading, trimmed.
  final String body;

  /// The version at the start of [title], or null (e.g. "Unveröffentlicht").
  String? get version => RegExp(r'^v?(\d+(?:\.\d+)*)\b').firstMatch(title)?[1];

  bool get isEmpty => body.trim().isEmpty;
}

/// All `## ` sections in file order. Text above the first one is skipped.
List<ChangelogSection> parseChangelog(String markdown) {
  final sections = <ChangelogSection>[];
  String? title;
  final body = StringBuffer();
  void flush() {
    if (title != null) {
      sections.add(ChangelogSection(title, body.toString().trim()));
    }
    body.clear();
  }

  for (final line in markdown.replaceAll('\r\n', '\n').split('\n')) {
    if (line.startsWith('## ')) {
      flush();
      title = line.substring(3).trim();
    } else if (title != null) {
      body.writeln(line);
    }
  }
  flush();
  return sections;
}

/// The section for [version] (`1.1.0` or `v1.1.0`), or null.
ChangelogSection? changelogSectionFor(String markdown, String version) {
  final v = version.startsWith('v') ? version.substring(1) : version;
  for (final s in parseChangelog(markdown)) {
    if (s.version == v) return s;
  }
  return null;
}
