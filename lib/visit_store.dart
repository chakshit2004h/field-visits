import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

enum VisitOutcome {
  orderPlaced('Order placed'),
  noOrder('No order'),
  shopClosed('Shop closed');

  const VisitOutcome(this.label);
  final String label;
}

class Visit {
  const Visit({
    required this.id,
    required this.shop,
    required this.outcome,
    required this.note,
    required this.visitedAt,
    required this.synced,
  });

  final String id;
  final String shop;
  final VisitOutcome outcome;
  final String note;
  final DateTime visitedAt;
  final bool synced;

  factory Visit.fromRow(Map<String, Object?> row) => Visit(
    id: row['id'] as String,
    shop: row['shop'] as String,
    outcome: VisitOutcome.values.byName(row['outcome'] as String),
    note: row['note'] as String,
    visitedAt: DateTime.fromMillisecondsSinceEpoch(row['visited_at'] as int),
    synced: row['synced'] == 1,
  );

  Map<String, Object> get payload => {
    'id': id,
    'shop': shop,
    'outcome': outcome.name,
    'note': note,
    'visited_at': visitedAt.millisecondsSinceEpoch,
  };
}

class VisitStore {
  VisitStore._(this._db);

  final Database _db;

  static Future<VisitStore> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE visits (
              id TEXT PRIMARY KEY,
              shop TEXT NOT NULL,
              outcome TEXT NOT NULL,
              note TEXT NOT NULL,
              visited_at INTEGER NOT NULL,
              synced INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE stub_receipts (
              visit_id TEXT PRIMARY KEY,
              payload TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    return VisitStore._(db);
  }

  Future<void> add({
    required String shop,
    required VisitOutcome outcome,
    required String note,
    required DateTime visitedAt,
  }) async {
    final visit = Visit(
      id: const Uuid().v4(),
      shop: shop.trim(),
      outcome: outcome,
      note: note.trim(),
      visitedAt: visitedAt,
      synced: false,
    );
    await _db.insert('visits', visit.payload);
  }

  Future<List<Visit>> forDay(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final rows = await _db.query(
      'visits',
      where: 'visited_at >= ? AND visited_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'visited_at DESC, rowid DESC',
    );
    return rows.map(Visit.fromRow).toList();
  }

  Future<List<Visit>> pending() async {
    final rows = await _db.query(
      'visits',
      where: 'synced = 0',
      orderBy: 'visited_at ASC, rowid ASC',
    );
    return rows.map(Visit.fromRow).toList();
  }

  Future<void> markSynced(String id) async {
    await _db.update('visits', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> recordStubReceipt(Visit visit) async {
    await _db.insert('stub_receipts', {
      'visit_id': visit.id,
      'payload': jsonEncode(visit.payload),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> close() => _db.close();
}
