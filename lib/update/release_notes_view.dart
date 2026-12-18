import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'update_service.dart';

/// "Was ist neu": the changelog of every version the update brings,
/// newest first. Understands the CHANGELOG.md subset: `### Gruppe`
/// headings and `- ` bullets (continuation lines indented); other lines
/// show as plain text.
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView({super.key, required this.changes});

  final List<ReleaseNotes> changes;

  @override
  Widget build(BuildContext context) {
    final showVersions = changes.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final c in changes) ...[
          if (showVersions)
            Padding(
              padding: const EdgeInsets.only(top: KkSpace.s),
              child: Text(
                'Version ${c.version}',
                style: KkType.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ..._blocks(c.notes),
        ],
      ],
    );
  }

  static List<Widget> _blocks(String markdown) {
    final out = <Widget>[];
    for (final b in parseNoteBlocks(markdown)) {
      switch (b) {
        case NoteHeading(:final text):
          out.add(
            Padding(
              padding: const EdgeInsets.only(top: KkSpace.s),
              child: Text(
                text.toUpperCase(),
                style: KkType.label.copyWith(color: KkColors.inkMuted),
              ),
            ),
          );
        case NoteBullet(:final text):
          out.add(
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(
                    width: 14,
                    child: Text('–', style: KkType.body),
                  ),
                  Expanded(child: Text(text, style: KkType.body)),
                ],
              ),
            ),
          );
        case NoteText(:final text):
          out.add(
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(text, style: KkType.body),
            ),
          );
      }
    }
    return out;
  }
}

sealed class NoteBlock {
  const NoteBlock(this.text);
  final String text;
}

class NoteHeading extends NoteBlock {
  const NoteHeading(super.text);
}

class NoteBullet extends NoteBlock {
  const NoteBullet(super.text);
}

class NoteText extends NoteBlock {
  const NoteText(super.text);
}

/// Splits release-note markdown into headings, bullets and text lines.
/// Indented lines continue the previous bullet; `**bold**` and backticks
/// are stripped. Pure, for tests.
List<NoteBlock> parseNoteBlocks(String markdown) {
  final out = <NoteBlock>[];
  String clean(String s) => s.replaceAll('**', '').replaceAll('`', '').trim();
  for (final raw in markdown.replaceAll('\r\n', '\n').split('\n')) {
    if (raw.trim().isEmpty) continue;
    final line = raw.trimRight();
    final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line);
    final bullet = RegExp(r'^[-*]\s+(.*)$').firstMatch(line);
    if (heading != null) {
      out.add(NoteHeading(clean(heading[1]!)));
    } else if (bullet != null) {
      out.add(NoteBullet(clean(bullet[1]!)));
    } else if (line.startsWith(' ') &&
        out.isNotEmpty &&
        out.last is NoteBullet) {
      out[out.length - 1] = NoteBullet('${out.last.text} ${clean(line)}');
    } else {
      out.add(NoteText(clean(line)));
    }
  }
  return out;
}
