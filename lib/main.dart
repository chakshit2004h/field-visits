import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'log_visit_screen.dart';
import 'visit_store.dart';
import 'visit_sync.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FieldVisitsApp());
}

class FieldVisitsApp extends StatefulWidget {
  const FieldVisitsApp({super.key});

  @override
  State<FieldVisitsApp> createState() => _FieldVisitsAppState();
}

class _FieldVisitsAppState extends State<FieldVisitsApp> {
  late Future<VisitStore> _store = _open();

  Future<VisitStore> _open() async => VisitStore.open(
    databaseFactory,
    p.join(await getDatabasesPath(), 'field_visits.db'),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Field Visits',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF12584D)),
      scaffoldBackgroundColor: const Color(0xFFF6F8F4),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF6F8F4)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    ),
    home: FutureBuilder<VisitStore>(
      future: _store,
      builder: (context, snapshot) {
        if (snapshot.hasData) return TodayScreen(store: snapshot.requireData);
        return Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Could not open the visit log.'),
                      TextButton(
                        onPressed: () => setState(() => _store = _open()),
                        child: const Text('Try again'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    ),
  );
}

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.store});

  final VisitStore store;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  final _connectivity = Connectivity();
  late final VisitSync _sync;
  late final StreamSubscription<List<ConnectivityResult>> _connectionUpdates;
  late Future<({List<Visit> visits, bool hasPending})> _visits;
  Timer? _midnightTimer;
  DateTime _day = DateTime.now();
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _visits = _loadVisits();
    _sync = VisitSync(
      store: widget.store,
      transport: LocalVisitTransport(widget.store, _connectivity),
      onSynced: _refresh,
    );
    WidgetsBinding.instance.addObserver(this);
    _connectionUpdates = _connectivity.onConnectivityChanged.listen(
      (connections) {
        if (connections.any(
          (connection) => connection != ConnectivityResult.none,
        )) {
          unawaited(_sync.retry());
        }
      },
      onError: (Object error, StackTrace stack) {
        // Startup, foreground, and timer retries also check connectivity.
      },
    );
    _scheduleMidnightRefresh();
    unawaited(_sync.retry());
  }

  Future<({List<Visit> visits, bool hasPending})> _loadVisits() async {
    final visits = await widget.store.forDay(_day);
    final pending = await widget.store.pending();
    return (visits: visits, hasPending: pending.isNotEmpty);
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _day = DateTime.now();
      _visits = _loadVisits();
    });
  }

  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(tomorrow.difference(now), () {
      _refresh();
      _scheduleMidnightRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _scheduleMidnightRefresh();
      _sync.setActive(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _midnightTimer?.cancel();
      _sync.setActive(false);
    }
  }

  Future<void> _logVisit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => LogVisitScreen(store: widget.store)),
    );
    if (!mounted || saved != true) return;
    _refresh();
    unawaited(_sync.retry());
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Visit saved on this phone.')));
  }

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await _sync.retry();
    if (!mounted) return;
    setState(() => _retrying = false);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    unawaited(_connectionUpdates.cancel());
    _sync.setActive(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Field Visits'),
        leading: Icon(
          Icons.storefront_rounded,
          color: theme.colorScheme.primary,
        ),
      ),
      body: FutureBuilder(
        future: _visits,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final visits = data?.visits ?? const <Visit>[];
          final pending = visits.where((visit) => !visit.synced).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Text(
                localizations.formatFullDate(_day),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Today’s visits',
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              if (data != null) ...[
                _VisitSummary(total: visits.length, pending: pending),
                const SizedBox(height: 12),
                if (data.hasPending)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _retrying ? null : _retry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(_retrying ? 'Retrying…' : 'Retry now'),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
              if (snapshot.hasError)
                Column(
                  children: [
                    const Text('Could not load visits.'),
                    TextButton(
                      onPressed: _refresh,
                      child: const Text('Try again'),
                    ),
                  ],
                )
              else if (data == null)
                const Center(child: CircularProgressIndicator())
              else if (visits.isEmpty)
                const _EmptyVisits()
              else
                for (final visit in visits)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _VisitCard(visit: visit),
                  ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton.icon(
          onPressed: _logVisit,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Log visit'),
        ),
      ),
    );
  }
}

class _VisitSummary extends StatelessWidget {
  const _VisitSummary({required this.total, required this.pending});

  final int total;
  final int pending;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          for (final (value, label) in [
            (total, 'Logged today'),
            (pending, 'Pending today'),
          ])
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$value',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: colors.onPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(label, style: TextStyle(color: colors.onPrimary)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyVisits extends StatelessWidget {
  const _EmptyVisits();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 12),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            color: theme.colorScheme.primary,
            size: 38,
          ),
          const SizedBox(height: 12),
          Text('No visits yet', style: theme.textTheme.titleLarge),
          const SizedBox(height: 5),
          const Text(
            'Visits can be logged with or without a connection.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.visit});

  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(visit.visitedAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(visit.shop, style: theme.textTheme.titleLarge),
            const SizedBox(height: 5),
            Text('${visit.outcome.label} · $time'),
            if (visit.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(visit.note),
            ],
            const SizedBox(height: 12),
            _SyncStatus(synced: visit.synced),
          ],
        ),
      ),
    );
  }
}

class _SyncStatus extends StatelessWidget {
  const _SyncStatus({required this.synced});

  final bool synced;

  @override
  Widget build(BuildContext context) {
    final background = synced
        ? const Color(0xFFD9F2E5)
        : const Color(0xFFFFEBC9);
    final foreground = synced
        ? const Color(0xFF15513C)
        : const Color(0xFF714707);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              synced ? Icons.check_rounded : Icons.schedule_rounded,
              size: 16,
              color: foreground,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                synced ? 'Synced' : 'Pending sync',
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
