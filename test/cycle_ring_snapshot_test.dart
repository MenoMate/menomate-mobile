import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/cycle_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/widgets/interactive_cycle_ring.dart';

import 'offline_fake_api.dart';

void main() {
  test('upgrading v6 preserves forecasts and logs with unknown impact', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute(
            'CREATE TABLE prediction_cache (user_id TEXT NOT NULL PRIMARY KEY, '
            'phase TEXT, predicted_next_period TEXT, days_until_next_period INTEGER, '
            'prediction_status TEXT, prediction_confidence TEXT, predicted_cycle_length INTEGER, '
            'average_cycle_length REAL, average_period_length REAL, fetched_at INTEGER NOT NULL)',
          );
          raw.execute(
            "INSERT INTO prediction_cache (user_id, phase, predicted_cycle_length, fetched_at) "
            "VALUES ('user-a', 'follicular', 28, 0)",
          );
          raw.execute('''
            CREATE TABLE local_daily_logs (
              id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL,
              log_date TEXT NOT NULL, pain INTEGER, mood TEXT, flow TEXT,
              discharge TEXT, notes TEXT, sync_state INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL DEFAULT 0, UNIQUE (user_id, log_date)
            );
            INSERT INTO local_daily_logs (user_id, log_date, pain) VALUES
              ('user-a', '2026-01-01', 0);
          ''');
          raw.execute('PRAGMA user_version = 6');
        },
      ),
    );
    addTearDown(db.close);
    final cached = await db.select(db.predictionCache).getSingle();
    expect(cached.predictedCycleLength, 28);
    expect(cached.phaseCycleDay, isNull);
    expect(cached.phaseCycleStart, isNull);
    final log = await db.select(db.localDailyLogs).getSingle();
    expect(log.pain, 0);
    expect(log.dailyImpact, isNull);
  });

  test(
    'cached phase belongs to the same start and user-local cycle day',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final now = DateTime.now();
      final start = toIsoDate(DateTime(now.year, now.month, now.day - 13));
      final end = toIsoDate(DateTime(now.year, now.month, now.day - 9));
      await db
          .into(db.localCycles)
          .insert(
            LocalCyclesCompanion.insert(
              localId: 'period',
              userId: 'user-a',
              periodStart: start,
              periodEnd: Value(end),
              syncState: const Value(SyncState.synced),
            ),
          );
      final repo = CycleRepository(db, FakeApiService()..offline = true);
      Future<void> cachePhase(String phase, int day, String cycleStart) => db
          .into(db.predictionCache)
          .insertOnConflictUpdate(
            PredictionCacheCompanion.insert(
              userId: 'user-a',
              phase: Value(phase),
              phaseCycleDay: Value(day),
              phaseCycleStart: Value(cycleStart),
              predictedCycleLength: const Value(28),
              predictionConfidence: const Value('low'),
            ),
          );

      await cachePhase('follicular', 12, start);
      var view = (await repo.loadCurrentLocal('user-a')).dataOrNull!;
      expect(view.currentCycleDay, 14);
      expect(view.predictedCycleLength, 28);
      expect(view.phase, 'unknown');

      await cachePhase('ovulation', 14, start);
      expect(
        (await repo.loadCurrentLocal('user-a')).dataOrNull!.phase,
        'ovulation',
      );
      await cachePhase('ovulation', 14, end);
      expect(
        (await repo.loadCurrentLocal('user-a')).dataOrNull!.phase,
        'unknown',
      );
    },
  );

  testWidgets(
    'ring separates an estimated timeline from unavailable current phase',
    (tester) async {
      for (final day in [13, 14, 15]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InteractiveCycleRing(
                currentDay: day,
                cycleLength: 28,
                phase: 'ovulation',
              ),
            ),
          ),
        );
        expect(find.text('Day $day'), findsOneWidget);
        expect(find.text('Est. Ovulation'), findsOneWidget);
        expect(find.text('Estimated cycle timeline'), findsOneWidget);
      }
      expect(CycleRingPainter.dayFraction(12, 28), lessThan(12 / 28));
      expect(CycleRingPainter.dayFraction(13, 28), greaterThan(12 / 28));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InteractiveCycleRing(
              currentDay: 33,
              cycleLength: 0,
              phase: 'unknown',
            ),
          ),
        ),
      );
      expect(find.text('Day 33'), findsOneWidget);
      expect(find.text('Phase unavailable'), findsOneWidget);
      expect(find.text('Estimated cycle timeline'), findsNothing);
    },
  );
}
