import 'package:material_ui/material_ui.dart';

import '../../../theme/tokens.dart';

/// From where the rider sees the road.
enum RouteCamera {
  /// The road through the rider's own eyes.
  firstPerson('1st Person', Icons.visibility_outlined),

  /// The rider from behind.
  thirdPerson('3rd Person', Icons.directions_bike);

  const RouteCamera(this.label, this.icon);
  final String label;
  final IconData icon;

  RouteCamera get other => this == firstPerson ? thirdPerson : firstPerson;

  /// The saved name of a camera; anything unknown is null.
  static RouteCamera? byName(Object? name) {
    for (final c in values) {
      if (c.name == name) return c;
    }
    return null;
  }
}

/// Switches the camera during a ride.
class CameraButton extends StatelessWidget {
  const CameraButton({super.key, required this.camera});

  final ValueNotifier<RouteCamera> camera;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: camera,
    builder: (context, now, _) => IconButton(
      tooltip: 'Kamera: ${now.other.label} (C)',
      onPressed: () => camera.value = now.other,
      icon: Icon(now.other.icon),
    ),
  );
}

/// Chooses the camera. The choice is kept for the next ride.
class CameraPicker extends StatelessWidget {
  const CameraPicker({
    super.key,
    required this.camera,
    this.alignment = CrossAxisAlignment.start,
  });

  final ValueNotifier<RouteCamera> camera;
  final CrossAxisAlignment alignment;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: camera,
    builder: (context, chosen, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        Text('KAMERA', style: KkType.label),
        const SizedBox(height: KkSpace.xs),
        SegmentedButton<RouteCamera>(
          showSelectedIcon: false,
          segments: [
            for (final c in RouteCamera.values)
              ButtonSegment(value: c, label: Text(c.label), icon: Icon(c.icon)),
          ],
          selected: {chosen},
          onSelectionChanged: (s) => camera.value = s.single,
        ),
      ],
    ),
  );
}
