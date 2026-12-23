import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../export/strava/strava_client.dart';
import '../../routes/environment/environment_loader.dart';
import '../../routes/route_aligner.dart';
import '../../routes/route_cues.dart';
import '../../routes/route_player.dart';
import '../../routes/route_profile.dart';
import '../../routes/route_store.dart';
import '../../routes/strava_routes.dart';
import '../../routes/workout_route.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';
import '../main_actions.dart';
import '../ride_screen.dart';
import 'rider/route_camera.dart';
import 'route_elevation.dart';
import 'route_ride_screen.dart';
import 'route_scene.dart';
import 'theme_picker.dart';

String _day(DateTime d) {
  String two(int x) => x.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

/// `42 min` or `1:45 h`
String _hours(double seconds) {
  final min = (seconds / 60).round();
  return min < 60
      ? '$min min'
      : '${min ~/ 60}:${(min % 60).toString().padLeft(2, '0')} h';
}

/// Strecken: own rides and saved routes from Strava, to ride indoors. With a
/// [workout] the rider picks the route for it.
class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key, required this.app, this.workout});
  final AppState app;
  final Workout? workout;

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

/// What was loaded of one kind so far.
class _Listing {
  final List<RouteSummary> routes = [];
  int page = 0;
  bool hasMore = true;
  bool loading = false;
  String? error;
}

class _RoutesScreenState extends State<RoutesScreen> {
  late final StravaRoutes _source = StravaRoutes(widget.app.strava.client);
  RouteKind _kind = RouteKind.activity;
  Map<RouteKind, _Listing> _listings = {};
  List<StoredRoute> _recent = const [];
  String _query = '';
  bool _wasConnected = false;

  _Listing get _listing => _listings.putIfAbsent(_kind, _Listing.new);

  @override
  void initState() {
    super.initState();
    widget.app.strava.addListener(_stravaChanged);
    unawaited(_init());
  }

  @override
  void dispose() {
    widget.app.strava.removeListener(_stravaChanged);
    super.dispose();
  }

  Future<void> _init() async {
    // Strava may have been connected elsewhere in the app meanwhile; this
    // ends up in [_stravaChanged].
    await widget.app.strava.refresh();
    if (!widget.app.strava.isConnected) await widget.app.routes.clear();
    await _loadRecent();
  }

  void _stravaChanged() {
    if (!mounted) return;
    final connected = widget.app.strava.isConnected;
    if (connected != _wasConnected) {
      _wasConnected = connected;
      _listings = {};
      if (connected) {
        unawaited(_loadMore());
      } else {
        // Without the connection the rider's Strava data goes as well.
        _recent = const [];
        unawaited(widget.app.routes.clear());
      }
    }
    setState(() {});
  }

  Future<void> _loadRecent() async {
    final recent = await widget.app.routes.load();
    if (mounted) setState(() => _recent = recent);
  }

  Future<void> _loadMore() async {
    final l = _listing;
    final kind = _kind;
    if (l.loading || !l.hasMore) return;
    setState(() {
      l.loading = true;
      l.error = null;
    });
    try {
      final next = await _source.list(kind, page: l.page + 1);
      l.page++;
      l.routes.addAll(next.routes);
      l.hasMore = next.hasMore;
    } on StravaException catch (e) {
      l.error = e.message;
    } on Object catch (e) {
      l.error = 'Strecken konnten nicht geladen werden: $e';
    } finally {
      l.loading = false;
      if (mounted) setState(() {});
    }
  }

  void _select(RouteKind kind) {
    setState(() => _kind = kind);
    if (_listing.page == 0) unawaited(_loadMore());
  }

  Future<void> _open(RouteSummary s) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RouteDetailScreen(
          app: widget.app,
          summary: s,
          source: _source,
          workout: widget.workout,
        ),
      ),
    );
    if (mounted) await _loadRecent();
  }

  Future<void> _connect() async {
    try {
      await widget.app.strava.connect();
    } on StravaException {
      // Shown from strava.lastError.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strava = widget.app.strava;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.workout == null
              ? 'Strecken'
              : 'Strecke für „${widget.workout!.name}“',
        ),
        actions: [
          FtpChip(app: widget.app),
          const SizedBox(width: KkSpace.l),
        ],
      ),
      body: strava.isConnected ? _list() : _connectHint(),
    );
  }

  Widget _connectHint() {
    final strava = widget.app.strava;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Deine Strecken aus Strava', style: KkType.title),
            const SizedBox(height: KkSpace.s),
            Text(
              strava.isAvailable
                  ? 'Verbinde Strava, dann kannst du deine gefahrenen Touren '
                        'und gespeicherten Routen hier nachfahren. '
                        '${widget.workout == null ? 'Der Trainer stellt dabei die Steigung ein.' : 'Der Trainer hält dabei die Watt des Workouts.'}'
                  : 'Strava ist in diesem Build nicht eingerichtet.',
              textAlign: TextAlign.center,
            ),
            if (strava.lastError != null) ...[
              const SizedBox(height: KkSpace.s),
              Text(
                strava.lastError!,
                style: KkType.body.copyWith(color: KkColors.danger),
                textAlign: TextAlign.center,
              ),
            ],
            if (strava.isAvailable) ...[
              const SizedBox(height: KkSpace.l),
              FilledButton(
                onPressed: strava.busy ? null : _connect,
                child: const Text('Mit Strava verbinden'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _list() {
    final l = _listing;
    final q = _query.trim().toLowerCase();
    bool matches(RouteSummary s) =>
        q.isEmpty || s.name.toLowerCase().contains(q);
    final routes = l.routes.where(matches).toList();
    // Without a connection the stored routes are all there is to choose from.
    final recent = _recent
        .where((r) => matches(r.summary))
        .take(l.error == null ? 5 : RouteStore.maxRoutes)
        .toList();
    return ListView(
      padding: const EdgeInsets.all(KkSpace.l),
      children: [
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Strecke suchen',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        if (recent.isNotEmpty) ...[
          const _Heading('Zuletzt geöffnet'),
          for (final r in recent)
            _RouteTile(
              summary: r.summary,
              profile: r.profile,
              onTap: () => _open(r.summary),
            ),
        ],
        const _Heading('Von Strava'),
        Wrap(
          spacing: KkSpace.s,
          children: [
            for (final k in RouteKind.values)
              ChoiceChip(
                label: Text(k.label),
                selected: _kind == k,
                onSelected: (_) => _select(k),
              ),
          ],
        ),
        const SizedBox(height: KkSpace.s),
        for (final s in routes) _RouteTile(summary: s, onTap: () => _open(s)),
        if (l.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KkSpace.m),
            child: Text(
              l.error!,
              style: KkType.body.copyWith(color: KkColors.danger),
            ),
          )
        else if (!l.loading && routes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KkSpace.m),
            child: Text(
              q.isNotEmpty
                  ? 'Nichts gefunden. Durchsucht sind nur die bisher '
                        'geladenen Strecken.'
                  : _kind == RouteKind.activity
                  ? 'Hier sind keine Radfahrten mit Strecke dabei.'
                  : 'Keine gespeicherten Routen gefunden. Fehlen private '
                        'Routen, trenne Strava in den Einstellungen und '
                        'verbinde es neu, damit Kellerkind sie lesen darf.',
            ),
          ),
        if (l.loading)
          const Padding(
            padding: EdgeInsets.all(KkSpace.l),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (l.hasMore)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _loadMore,
              child: Text(l.error == null ? 'Mehr laden' : 'Erneut versuchen'),
            ),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KkSpace.xl, bottom: KkSpace.s),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _RouteTile extends StatelessWidget {
  const _RouteTile({required this.summary, required this.onTap, this.profile});
  final RouteSummary summary;
  final RouteProfile? profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: KkSpace.s),
      title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (s.date != null) _day(s.date!.toLocal()),
          formatDistance(s.distanceM),
          '${s.gainM.round()} Hm',
        ].join(' · '),
      ),
      trailing: profile == null
          ? const Icon(Icons.chevron_right)
          : SizedBox(
              width: 160,
              height: 36,
              child: RouteElevation(route: profile!),
            ),
      onTap: onTap,
    );
  }
}

/// One route: a look at the road, the elevation profile and the climbs.
class RouteDetailScreen extends StatefulWidget {
  const RouteDetailScreen({
    super.key,
    required this.app,
    required this.summary,
    required this.source,
    this.workout,
  });

  final AppState app;
  final RouteSummary summary;
  final StravaRoutes source;
  final Workout? workout;

  @override
  State<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends State<RouteDetailScreen> {
  RouteProfile? _route;
  String? _error;
  bool _aligning = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final stored = await widget.app.routes.find(widget.summary.id);
      var route = stored?.profile;
      if (route == null) {
        route = await widget.source.load(widget.summary);
        await widget.app.routes.save(widget.summary, route);
      }
      final map = widget.app.environmentSource;
      if (route.track != null &&
          (route.roadShare == null || route.surveyedShare == null) &&
          map != null) {
        if (mounted) setState(() => _aligning = true);
        // Without a connection the route is ridden as recorded; opening it
        // again tries once more.
        final aligned = await alignToRoads(route, map);
        if (aligned != null) {
          final sameTrack = identical(aligned.track, route.track);
          route = aligned;
          // Strava's data still has to go seven days after it was loaded.
          await widget.app.routes.save(
            widget.summary,
            route,
            loadedAt: stored?.loadedAt,
            sameTrack: sameTrack,
          );
        }
      }
      if (mounted) setState(() => _route = route);
    } on StravaException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on RouteDataException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = 'Strecke konnte nicht geladen werden: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.summary.name),
        actions: [
          TextButton.icon(
            onPressed: () => launchUrl(
              widget.summary.stravaUrl,
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Auf Strava ansehen'),
          ),
          const SizedBox(width: KkSpace.s),
        ],
      ),
      body: route != null
          ? RouteDetails(app: widget.app, route: route, workout: widget.workout)
          : Center(
              child: _error == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        if (_aligning) ...[
                          const SizedBox(height: KkSpace.m),
                          const Text(
                            'Die Strecke wird an Straßen und Wege angeglichen …',
                          ),
                        ],
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: KkSpace.m),
                        OutlinedButton(
                          onPressed: _load,
                          child: const Text('Erneut versuchen'),
                        ),
                      ],
                    ),
            ),
    );
  }
}

/// What the detail screen shows once the route is loaded.
class RouteDetails extends StatefulWidget {
  const RouteDetails({
    super.key,
    required this.app,
    required this.route,
    this.workout,
  });
  final AppState app;
  final RouteProfile route;

  /// The workout to ride here; null rides the route by its grade.
  final Workout? workout;

  @override
  State<RouteDetails> createState() => _RouteDetailsState();
}

class _RouteDetailsState extends State<RouteDetails> {
  /// Easy endurance pace, as fraction of FTP, for the estimated time.
  static const _paceOfFtp = 0.7;

  /// Shows what earlier rides stored; new surroundings come while riding.
  late final EnvironmentLoader _surroundings = EnvironmentLoader(
    route: widget.route,
    store: widget.app.routes,
    source: null,
  );
  late final RouteScenery _scenery = RouteScenery(
    widget.route,
    _surroundings.environment,
  );
  final ValueNotifier<double> _start = ValueNotifier(0);
  late final int _watts = (widget.app.ftp.value * _paceOfFtp).round();
  late final double _seconds = estimateRouteSeconds(
    widget.route,
    widget.app.speedProfile.value,
    _watts,
  );

  /// How far the workout gets here.
  late final double _workoutM = estimateWorkoutDistance(
    widget.workout!,
    widget.route,
    widget.app.speedProfile.value,
    widget.app.ftp.value,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_surroundings.loadStored());
  }

  Future<void> _ride() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => switch (widget.workout) {
          final w? => RideScreen(
            app: widget.app,
            workout: w,
            ftp: widget.app.ftp.value,
            route: widget.route,
          ),
          null => RouteRideScreen(app: widget.app, route: widget.route),
        },
      ),
    );
    if (mounted) await _surroundings.loadStored();
  }

  /// What is known about the surroundings, and how long all this is kept.
  String _storageText() {
    final e = _surroundings.environment;
    final percent = (e.loadedCount * 100 / e.sectionCount).floor();
    final surroundings = widget.route.track == null
        ? 'Zu dieser Strecke gibt es keinen GPS-Verlauf, deshalb ist die '
              'Landschaft erfunden.'
        : e.complete
        ? 'Die echte Umgebung ist gespeichert. Du kannst die Strecke ohne '
              'Internet fahren.'
        : e.isEmpty
        ? 'Die echte Umgebung entsteht beim ersten Fahren aus Kartendaten und '
              'wird gespeichert. Bis dahin ist die Landschaft erfunden.'
        : 'Die echte Umgebung ist zu $percent % gespeichert, der Rest folgt '
              'beim nächsten Fahren.';
    final course = switch (widget.route.roadShare) {
      null => '',
      final share when share > 0.995 =>
        'Der Verlauf folgt den Straßen und Wegen der Karte. ',
      final share =>
        'Der Verlauf folgt zu ${(share * 100).round()} % den Straßen und '
            'Wegen der Karte, sonst der GPS-Aufzeichnung. ',
    };
    final heights = switch (widget.route.surveyedShare) {
      null || 0 => 'Die Höhen kommen von Strava. ',
      final share when share > 0.995 =>
        'Die Höhen kommen aus der Geländevermessung. ',
      final share =>
        'Die Höhen kommen zu ${(share * 100).round()} % aus der '
            'Geländevermessung, sonst von Strava. ',
    };
    return '$course$heights$surroundings Strecken von Strava bleiben sieben Tage auf diesem '
        'Computer, danach lädt Kellerkind sie beim Öffnen neu.';
  }

  @override
  void dispose() {
    _start.dispose();
    _surroundings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.route;
    final muted = KkType.body.copyWith(color: KkColors.inkMuted);
    return ListView(
      padding: const EdgeInsets.all(KkSpace.l),
      children: [
        SizedBox(
          height: 260,
          child: RepaintBoundary(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.app.settings.routeTheme,
                widget.app.settings.routeCamera,
              ]),
              builder: (context, _) => CustomPaint(
                painter: RouteScenePainter(
                  _scenery,
                  _start,
                  theme: widget.app.settings.routeTheme.value,
                  camera: widget.app.settings.routeCamera.value,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: KkSpace.l),
        Wrap(
          spacing: KkSpace.xxl,
          runSpacing: KkSpace.m,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            _Fact('Distanz', formatDistance(r.lengthM)),
            _Fact('Höhenmeter', '${r.gainM.round()} m'),
            _Fact('Steilste Stelle', formatGrade(r.steepest)),
            if (widget.workout case final w?)
              _Fact(
                'Dein Workout, ${_hours(w.durationSec.toDouble())}',
                'ca. ${formatDistance(_workoutM)}',
              )
            else
              _Fact('Dauer bei $_watts W', 'ca. ${_hours(_seconds)}'),
            FilledButton.icon(
              onPressed: _ride,
              icon: const Icon(Icons.play_arrow),
              label: Text(
                widget.workout == null
                    ? 'Strecke fahren'
                    : 'Workout hier fahren',
              ),
            ),
          ],
        ),
        if (widget.workout != null) ...[
          const SizedBox(height: KkSpace.m),
          Text(
            'Der Trainer hält die Watt des Workouts, die Steigung ändert nur '
            'dein Tempo.'
            '${_workoutM > r.lengthM ? ' Ist die Strecke zu Ende, beginnt sie von vorn.' : ''}',
            style: muted,
          ),
        ],
        const SizedBox(height: KkSpace.l),
        Wrap(
          spacing: KkSpace.xxl,
          runSpacing: KkSpace.m,
          children: [
            ThemePicker(theme: widget.app.settings.routeTheme),
            CameraPicker(camera: widget.app.settings.routeCamera),
          ],
        ),
        const SizedBox(height: KkSpace.xl),
        SizedBox(height: 150, child: RouteElevation(route: r)),
        const SizedBox(height: KkSpace.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('0 km', style: muted),
            Text(
              '${r.lowest.round()} bis ${r.highest.round()} m Höhe',
              style: muted,
            ),
            Text(formatDistance(r.lengthM), style: muted),
          ],
        ),
        const _Heading('Anstiege'),
        if (r.climbs.isEmpty)
          Text('Kein längerer Anstieg auf dieser Strecke.', style: muted),
        for (final c in r.climbs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Container(
              width: 6,
              height: 32,
              color: gradeZone(c.grade).color,
            ),
            title: Text(
              '${formatDistance(c.lengthM)} mit ${formatGrade(c.grade)}',
            ),
            subtitle: Text(
              'ab ${formatDistance(c.startM)} · ${c.gainM.round()} Höhenmeter',
            ),
          ),
        const SizedBox(height: KkSpace.l),
        ListenableBuilder(
          listenable: _surroundings.environment,
          builder: (context, _) => Text(_storageText(), style: muted),
        ),
        const SizedBox(height: KkSpace.s),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _showSources(context),
            child: const Text('Quellen der Karten- und Höhendaten'),
          ),
        ),
      ],
    );
  }
}

/// The credits the providers of the map and terrain data ask for.
Future<void> _showSources(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Karten- und Höhendaten'),
    content: const SizedBox(
      width: 560,
      child: SingleChildScrollView(child: SelectableText(_sources)),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Schließen'),
      ),
    ],
  ),
);

const _sources = '''
Karte: OpenFreeMap © OpenMapTiles, Daten von OpenStreetMap (openstreetmap.org/copyright), Lizenz ODbL.

Höhen der Strecke: Mapterhorn, aus den offenen Geländevermessungen vieler Länder und Bundesländer. Alle Quellen und Lizenzen: mapterhorn.com/attribution

Gelände: Terrain Tiles von Mapzen (Registry of Open Data on AWS), mit:
• ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and funded under National Science Foundation awards 1043681, 1559691, and 1542736
• Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017
• Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM) Österreich
• Canada terrain data contains information licensed under the Open Government Licence – Canada
• Europe terrain data produced using Copernicus data and information funded by the European Union – EU-DEM layers
• Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration
• Mexico terrain data source: INEGI, Continental relief, 2016
• New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New Zealand and the New Zealand Government (All rights reserved)
• Norway terrain data © Kartverket
• United Kingdom terrain data © Environment Agency copyright and/or database right 2015. All rights reserved
• United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey''';

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label.toUpperCase(), style: KkType.label),
      const SizedBox(height: KkSpace.xs),
      Text(value, style: KkType.metricM),
    ],
  );
}
