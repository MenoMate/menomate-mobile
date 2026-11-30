import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/cycle_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/cycle.dart';

import 'offline_fake_api.dart';

class _PredictionApi extends FakeApiService {
  int predictedLength = 32;

  @override
  Future<CurrentCycleResponse> fetchCurrentCycle() async =>
      CurrentCycleResponse(
        hasData: true,
        phase: 'follicular',
        isBleeding: false,
        predictionConfidence: 'moderate',
        predictedCycleLength: predictedLength,
        predictedNextPeriod: DateTime(2026, 12, 18),
      );
}

void main() {
  test(
    'history averages preserve cached prediction until current refresh',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final api = _PredictionApi();
      final repo = CycleRepository(db, api);
      const user = 'user-a';

      final history = await repo.loadHistory(user);
      expect(history.dataOrNull!.averageCycleLength, 28);
      final cached = await db.select(db.predictionCache).getSingle();
      expect(cached.predictedCycleLength, 32);
      expect(cached.predictedNextPeriod, '2026-12-18');
      expect(cached.predictionConfidence, 'moderate');

      api.predictedLength = 34;
      await repo.loadCurrent(user);
      expect(
        (await db.select(db.predictionCache).getSingle()).predictedCycleLength,
        34,
      );
    },
  );
}
