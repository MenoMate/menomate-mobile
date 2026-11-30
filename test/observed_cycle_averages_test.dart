import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/cycle_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';

import 'offline_fake_api.dart';

void main() {
  test('cached usual lengths cannot masquerade as observed averages', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final repo = CycleRepository(db, FakeApiService()..offline = true);
    const user = 'user-a';
    Future<void> period(String start, String? end) => db
        .into(db.localCycles)
        .insert(
          LocalCyclesCompanion.insert(
            localId: start,
            userId: user,
            periodStart: start,
            periodEnd: Value(end),
          ),
        );
    await db
        .into(db.predictionCache)
        .insert(
          PredictionCacheCompanion.insert(
            userId: user,
            phase: const Value('follicular'),
            predictedCycleLength: const Value(31),
            averageCycleLength: const Value(31),
            averagePeriodLength: const Value(9),
          ),
        );
    await period('2025-01-01', null);
    var current = (await repo.loadCurrentLocal(user)).dataOrNull!;
    expect(current.averageCycleLength, isNull);
    expect(current.averagePeriodLength, isNull);
    expect(current.predictedCycleLength, 31);
    final sparse = (await repo.loadHistoryLocal(user)).dataOrNull!;
    expect(sparse.averageCycleLength, isNull);
    expect(sparse.averagePeriodLength, isNull);

    await period('2025-01-31', '2025-02-04');
    await period('2025-03-03', null);
    await period('2099-02-05', '2099-02-16');
    current = (await repo.loadCurrentLocal(user)).dataOrNull!;
    expect(current.averageCycleLength, 30);
    expect(current.averagePeriodLength, 5);
    expect(current.predictedCycleLength, 31);
    final observed = (await repo.loadHistoryLocal(user)).dataOrNull!;
    expect(observed.averageCycleLength, 30.5);
    expect(observed.averagePeriodLength, 5);
  });
}
