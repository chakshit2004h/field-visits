import 'dart:async';
import 'dart:io';

import 'package:field_visits/visit_store.dart';
import 'package:field_visits/visit_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late String databasePath;
  final today = DateTime(2026, 12, 20, 10);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('field-visits-test-');
    databasePath = p.join(directory.path, 'visits.db');
  });

  tearDown(() => directory.delete(recursive: true));

  test('failed sync stays pending until a retry is acknowledged', () async {
    final store = await VisitStore.open(databaseFactoryFfi, databasePath);
    addTearDown(store.close);
    await store.add(
      shop: 'Corner Grocer',
      outcome: VisitOutcome.orderPlaced,
      note: 'Deliver Friday',
      visitedAt: today,
    );
    final visit = (await store.pending()).single;
    final transport = _FailsOnce();
    final synced = Completer<void>();
    final sync = VisitSync(
      store: store,
      transport: transport,
      retryDelays: const [Duration(milliseconds: 20)],
      onSynced: synced.complete,
    );
    addTearDown(() => sync.setActive(false));

    await sync.retry();
    expect((await store.forDay(today)).single.synced, isFalse);

    await transport.retryStarted.future.timeout(const Duration(seconds: 2));
    final manualRetry = sync.retry();
    expect((await store.pending()).single.id, visit.id);
    transport.acknowledge.complete();
    await synced.future.timeout(const Duration(seconds: 2));
    await manualRetry;

    final saved = (await store.forDay(today)).single;
    expect(saved.id, visit.id);
    expect(saved.synced, isTrue);
    expect(await store.pending(), isEmpty);
    expect(transport.sentIds, [visit.id, visit.id]);
  });

  test('pending visits and their details survive reopening SQLite', () async {
    final store = await VisitStore.open(databaseFactoryFfi, databasePath);
    await store.add(
      shop: ' Corner Grocer ',
      outcome: VisitOutcome.shopClosed,
      note: ' Return tomorrow ',
      visitedAt: today,
    );
    await store.add(
      shop: 'Earlier shop',
      outcome: VisitOutcome.noOrder,
      note: '',
      visitedAt: DateTime(2026, 12, 19, 23, 59),
    );
    final saved = (await store.forDay(today)).single;
    await store.close();

    final reopened = await VisitStore.open(databaseFactoryFfi, databasePath);
    addTearDown(reopened.close);
    final visit = (await reopened.forDay(today)).single;
    expect(visit.id, saved.id);
    expect(visit.shop, 'Corner Grocer');
    expect(visit.outcome, VisitOutcome.shopClosed);
    expect(visit.note, 'Return tomorrow');
    expect(visit.visitedAt, today);
    expect(visit.synced, isFalse);
    expect((await reopened.pending()).map((visit) => visit.shop), [
      'Earlier shop',
      'Corner Grocer',
    ]);
  });
}

class _FailsOnce implements VisitTransport {
  final sentIds = <String>[];
  final retryStarted = Completer<void>();
  final acknowledge = Completer<void>();

  @override
  Future<void> send(Visit visit) async {
    sentIds.add(visit.id);
    if (sentIds.length == 1) throw const SocketException('Offline');
    retryStarted.complete();
    await acknowledge.future;
  }
}
