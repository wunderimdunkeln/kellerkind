import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/kellerkind_theme.dart';
import 'training/hud_data.dart';
import 'training/training_hud.dart';
import 'training/workout_profile.dart';

/// Example workout used by the design preview and the mockup renderer.
const sampleSegments = [
  HudSegment(Duration(minutes: 8), 0.45, 0.70),
  HudSegment(Duration(minutes: 3), 0.60),
  HudSegment(Duration(minutes: 5), 0.95),
  HudSegment(Duration(minutes: 3), 0.55),
  HudSegment(Duration(minutes: 5), 0.95),
  HudSegment(Duration(minutes: 3), 0.55),
  HudSegment(Duration(minutes: 5), 0.95),
  HudSegment(Duration(minutes: 3), 0.55),
  HudSegment(Duration(seconds: 30), 1.30),
  HudSegment(Duration(seconds: 90), 0.50),
  HudSegment(Duration(seconds: 30), 1.30),
  HudSegment(Duration(seconds: 90), 0.50),
  HudSegment(Duration(minutes: 6), 0.65, 0.40),
];

final sampleHudData = TrainingHudData(
  workoutName: 'Schwelle 3×5',
  ftp: 250,
  segments: sampleSegments,
  elapsed: const Duration(minutes: 20, seconds: 42),
  intervalName: 'Schwelle 2 von 3',
  intervalRemaining: const Duration(minutes: 3, seconds: 18),
  targetPower: 238,
  nextIntervalName: 'Locker rollen',
  nextTargetPower: 138,
  power: 241,
  heartRate: 158,
  cadence: 92,
  cue:
      'Halbzeit im zweiten Block. Schultern locker lassen und ruhig durch '
      'die Nase atmen – die Beine machen die Arbeit.',
  trace: sampleTrace(250, const Duration(minutes: 20, seconds: 42)),
);

/// Made-up measurements for [sampleSegments]: power wobbles around the plan,
/// heart rate follows it with a delay.
List<HudSample> sampleTrace(int ftp, Duration ridden) {
  final out = <HudSample>[];
  var hr = 95.0;
  var t = 0;
  for (final s in sampleSegments) {
    final len = s.duration.inSeconds;
    for (var i = 0; i < len; i++, t++) {
      if (t >= ridden.inSeconds) return out;
      final plan = s.start + (s.end - s.start) * i / len;
      final wobble = 0.03 * math.sin(t / 3) + 0.03 * math.sin(t / 7.3);
      hr += (85 + 80 * plan - hr) / 45;
      out.add(
        HudSample(
          t,
          power: ((plan + wobble) * ftp).round(),
          heartRate: hr.round(),
        ),
      );
    }
  }
  return out;
}

/// Shows the design system: the training overlay over a stand-in video, and
/// a sheet of the basic components. Reachable from the devices screen.
class DesignPreviewScreen extends StatelessWidget {
  const DesignPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Designsprache'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: KkColors.accent,
            labelColor: KkColors.ink,
            unselectedLabelColor: KkColors.inkMuted,
            dividerColor: KkColors.line,
            tabs: [
              Tab(text: 'Training-Overlay'),
              Tab(text: 'Komponenten'),
            ],
          ),
        ),
        body: TabBarView(
          physics: NeverScrollableScrollPhysics(),
          children: [
            TrainingHud(data: sampleHudData, background: const VideoStandIn()),
            const ComponentSheet(),
          ],
        ),
      ),
    );
  }
}

/// Paints a dusky landscape so screenshots show how the HUD sits on top of
/// a video. Not used in the real ride.
class VideoStandIn extends StatelessWidget {
  const VideoStandIn({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _LandscapePainter(), child: SizedBox.expand());
}

class _LandscapePainter extends CustomPainter {
  const _LandscapePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3B5B86), Color(0xFFE59A6B), Color(0xFFF2C58F)],
          stops: [0, 0.55, 0.7],
        ).createShader(rect),
    );
    canvas.drawCircle(
      Offset(size.width * 0.62, size.height * 0.52),
      size.height * 0.07,
      Paint()..color = const Color(0xFFFFE2B8),
    );
    void hills(double base, double amp, double phase, Color c) {
      final p = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 8) {
        final t = x / size.width;
        final yy =
            size.height * base -
            amp *
                size.height *
                (0.6 * _wave(t * 3 + phase) + 0.4 * _wave(t * 7 + phase * 2));
        p.lineTo(x, yy);
      }
      p
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(p, Paint()..color = c);
    }

    hills(0.62, 0.06, 0.3, const Color(0xFF8A6A7A));
    hills(0.72, 0.07, 1.1, const Color(0xFF5B4A63));
    hills(0.84, 0.05, 2.0, const Color(0xFF2F2A3B));
    // Road.
    final road = Path()
      ..moveTo(size.width * 0.47, size.height * 0.80)
      ..lineTo(size.width * 0.53, size.height * 0.80)
      ..lineTo(size.width * 0.80, size.height)
      ..lineTo(size.width * 0.20, size.height)
      ..close();
    canvas.drawPath(road, Paint()..color = const Color(0xFF1F1C26));
  }

  static double _wave(double x) {
    // Cheap smooth periodic function without dart:math import noise.
    final f = x - x.floorToDouble();
    final t = f < 0.5 ? f * 2 : (1 - f) * 2;
    return t * t * (3 - 2 * t);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A sheet of the basic components in the Kellerkind style.
class ComponentSheet extends StatelessWidget {
  const ComponentSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(KkSpace.xxl),
      children: [
        const _Section('Farben'),
        const Wrap(
          spacing: KkSpace.s,
          runSpacing: KkSpace.s,
          children: [
            _Swatch('Papier', KkColors.paper),
            _Swatch('Fläche', KkColors.surface),
            _Swatch('Vertieft', KkColors.sunken),
            _Swatch('Linie', KkColors.line),
            _Swatch('Tinte', KkColors.ink),
            _Swatch('Tinte matt', KkColors.inkMuted),
            _Swatch('Signal', KkColors.accent),
          ],
        ),
        const SizedBox(height: KkSpace.xl),
        const _Section('Leistungszonen (% FTP)'),
        Wrap(
          spacing: KkSpace.s,
          runSpacing: KkSpace.s,
          children: [
            for (final z in PowerZone.values)
              _Swatch(
                '${z.short} ${z.label}\nab ${(z.from * 100).round()} %',
                z.color,
                tint: z.tint,
              ),
          ],
        ),
        const SizedBox(height: KkSpace.xl),
        const _Section('Typografie'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(KkSpace.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text('241', style: KkType.metricXL),
                    SizedBox(width: KkSpace.xs),
                    Text('W', style: KkType.unit),
                    SizedBox(width: KkSpace.xxl),
                    Text('158', style: KkType.metricL),
                    SizedBox(width: KkSpace.xs),
                    Text('bpm', style: KkType.unit),
                    SizedBox(width: KkSpace.xxl),
                    Text('3:18', style: KkType.metricM),
                  ],
                ),
                const SizedBox(height: KkSpace.m),
                const Text('LABEL ÜBER EINEM WERT', style: KkType.label),
                const SizedBox(height: KkSpace.s),
                const Text('Titel einer Seite', style: KkType.title),
                const SizedBox(height: KkSpace.xs),
                const Text(
                  'Fließtext in Inter 14 px. Zahlen haben überall feste Breite, '
                  'damit Werte beim Hochzählen nicht springen.',
                  style: KkType.body,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: KkSpace.xl),
        const _Section('Bedienelemente'),
        Wrap(
          spacing: KkSpace.m,
          runSpacing: KkSpace.m,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              onPressed: () {},
              child: const Text('Training starten'),
            ),
            OutlinedButton(
              onPressed: () {},
              child: const Text('Workout wählen'),
            ),
            TextButton(onPressed: () {}, child: const Text('Abbrechen')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: KkColors.accent),
              onPressed: () {},
              child: const Text('Los'),
            ),
            const SizedBox(
              width: 220,
              child: TextField(
                decoration: InputDecoration(labelText: 'FTP in Watt'),
              ),
            ),
            Switch(value: true, onChanged: (_) {}),
            FilterChip(
              label: const Text('Schwelle'),
              selected: false,
              onSelected: (_) {},
            ),
            ChoiceChip(
              label: const Text('60 min'),
              selected: true,
              onSelected: (_) {},
            ),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('Ruhig')),
                ButtonSegment(value: 2, label: Text('Normal')),
              ],
              selected: const {2},
              onSelectionChanged: (_) {},
            ),
          ],
        ),
        const SizedBox(height: KkSpace.xl),
        const _Section('Workout-Profil'),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(KkSpace.l),
            child: SizedBox(
              height: 96,
              child: WorkoutProfile(segments: sampleSegments),
            ),
          ),
        ),
        const SizedBox(height: KkSpace.xl),
        const _Section('Coach-Hinweis'),
        const Align(
          alignment: Alignment.centerLeft,
          child: CuePanel(
            text: 'Letzte Minute. Trittfrequenz über 90 halten.',
            opacity: 1,
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KkSpace.m),
    child: Text(title.toUpperCase(), style: KkType.label),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.name, this.color, {this.tint});
  final String name;
  final Color color;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 132,
      decoration: BoxDecoration(
        color: KkColors.surface,
        border: Border.all(color: KkColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 48, color: color),
          if (tint != null) Container(height: 16, color: tint),
          Padding(
            padding: const EdgeInsets.all(KkSpace.s),
            child: Text(name, style: KkType.body.copyWith(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
