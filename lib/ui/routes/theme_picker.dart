import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'scene_theme.dart';

/// Chooses the look of the road. The choice is kept for the next ride.
class ThemePicker extends StatelessWidget {
  const ThemePicker({
    super.key,
    required this.theme,
    this.alignment = CrossAxisAlignment.start,
  });

  final ValueNotifier<RouteTheme> theme;
  final CrossAxisAlignment alignment;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: theme,
    builder: (context, chosen, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        Text('THEME', style: KkType.label),
        const SizedBox(height: KkSpace.xs),
        SegmentedButton<RouteTheme>(
          showSelectedIcon: false,
          segments: [
            for (final t in RouteTheme.values)
              ButtonSegment(value: t, label: Text(t.label)),
          ],
          selected: {chosen},
          onSelectionChanged: (s) => theme.value = s.single,
        ),
        const SizedBox(height: KkSpace.xs),
        Text(
          chosen.description,
          style: KkType.body.copyWith(color: KkColors.inkMuted),
          textAlign: alignment == CrossAxisAlignment.center
              ? TextAlign.center
              : null,
        ),
      ],
    ),
  );
}
