import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ride_recording.dart';
import 'strava/strava_client.dart';
import 'strava_exporter.dart';

/// Shows the "save / upload ride" dialog after a ride.
///
/// The workout player calls this with the finished [RideRecording]. Styling
/// comes from the app theme, so the design work applies here too.
Future<void> showRideExportDialog(
  BuildContext context, {
  required RideRecording ride,
  required StravaExporter exporter,
}) => showDialog<void>(
  context: context,
  builder: (_) => RideExportDialog(ride: ride, exporter: exporter),
);

class RideExportDialog extends StatefulWidget {
  const RideExportDialog({
    super.key,
    required this.ride,
    required this.exporter,
  });

  final RideRecording ride;
  final StravaExporter exporter;

  @override
  State<RideExportDialog> createState() => _RideExportDialogState();
}

class _RideExportDialogState extends State<RideExportDialog> {
  late final _name = TextEditingController(
    text: widget.ride.name ?? 'Indoor-Training',
  );
  late final _description = TextEditingController(
    text: widget.ride.description ?? '',
  );
  String? _message;
  Uri? _activityUrl;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _message = null);
    try {
      await action();
    } on StravaDuplicateException catch (e) {
      setState(() {
        _message = e.message;
        if (e.activityId != null) {
          _activityUrl = StravaUploadResult(e.activityId!).activityUrl;
        }
      });
    } on StravaException catch (e) {
      setState(() => _message = e.message);
    }
  }

  Future<void> _upload() => _guard(() async {
    final r = await widget.exporter.upload(
      widget.ride,
      name: _name.text.trim(),
      description: _description.text.trim(),
    );
    setState(() {
      _activityUrl = r.activityUrl;
      _message = 'Auf Strava hochgeladen.';
    });
  });

  Future<void> _saveFit() async {
    final dir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final file = await StravaExporter.saveFit(widget.ride, dir);
    setState(() => _message = 'Gespeichert: ${file.path}');
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ride.summary;
    final minutes = widget.ride.timerTime.inMinutes;
    return ListenableBuilder(
      listenable: widget.exporter,
      builder: (context, _) {
        final ex = widget.exporter;
        return AlertDialog(
          title: const Text('Fahrt speichern'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    '$minutes min',
                    '${(widget.ride.distanceMeters / 1000).toStringAsFixed(1)} km',
                    if (s.avgPower != null) 'Ø ${s.avgPower} W',
                    if (s.normalizedPower != null) 'NP ${s.normalizedPower} W',
                    if (s.avgHeartRate != null) 'Ø ${s.avgHeartRate} bpm',
                    if (s.tss != null) 'TSS ${s.tss!.round()}',
                  ].join('  ·  '),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Titel'),
                ),
                TextField(
                  controller: _description,
                  decoration: const InputDecoration(labelText: 'Beschreibung'),
                  maxLines: 3,
                  minLines: 1,
                ),
                const SizedBox(height: 16),
                if (!ex.isAvailable)
                  const Text(
                    'Strava ist in diesem Build nicht eingerichtet. Die Fahrt '
                    'lässt sich als FIT-Datei speichern und dort hochladen.',
                  )
                else if (ex.isConnected)
                  Row(
                    children: [
                      Expanded(
                        child: Text('Strava: ${ex.athleteName ?? 'verbunden'}'),
                      ),
                      TextButton(
                        onPressed: ex.busy ? null : () => _guard(ex.disconnect),
                        child: const Text('Trennen'),
                      ),
                    ],
                  ),
                if (ex.busy) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 8),
                  Text(_message!),
                ],
                if (_activityUrl != null)
                  TextButton(
                    onPressed: () => launchUrl(
                      _activityUrl!,
                      mode: LaunchMode.externalApplication,
                    ),
                    child: const Text('Auf Strava ansehen'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Schließen'),
            ),
            OutlinedButton(
              onPressed: ex.busy ? null : _saveFit,
              child: const Text('FIT-Datei speichern'),
            ),
            if (ex.isAvailable && !ex.isConnected)
              FilledButton(
                onPressed: ex.busy ? null : () => _guard(ex.connect),
                child: const Text('Mit Strava verbinden'),
              )
            else if (ex.isAvailable)
              FilledButton(
                onPressed: ex.busy || _activityUrl != null ? null : _upload,
                child: const Text('Zu Strava hochladen'),
              ),
          ],
        );
      },
    );
  }
}
