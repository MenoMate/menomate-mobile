import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/content/local_insights_engine.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/models/daily_log.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/services/api_service.dart';

import 'offline_fake_api.dart';

class _InsightsApi extends FakeApiService {
  int requests = 0;

  @override
  Future<List<CareInsight>> fetchCareInsights() async {
    requests++;
    return const [];
  }
}

void main() {
  test('cycle pain comparisons use only shared observed days', () {
    final today = DateTime(2026, 11, 30);
    CycleResponse period(int id, String start) => CycleResponse(
      id: id,
      userId: 'user-a',
      periodStart: DateTime.parse(start),
      createdAt: today,
      updatedAt: today,
    );
    DailyLogResponse log(String date, int? pain) => DailyLogResponse(
      id: date.hashCode,
      userId: 'user-a',
      logDate: date,
      pain: pain,
      symptoms: const [],
    );
    final summary = computeLocalPatterns(
      cycles: [period(1, '2026-10-01'), period(2, '2026-10-29')],
      logs: [
        log('2026-10-02', 2),
        log('2026-10-30', 0),
        log('2026-11-01', null),
        log('2026-11-28', 9),
      ],
      today: today,
    );
    final comparison = summary.cycleComparison!;
    expect(comparison.currentDay, 28);
    expect(comparison.currentRange, (start: '2026-10-29', end: '2026-11-25'));
    expect(comparison.previousRange, (start: '2026-10-01', end: '2026-10-28'));
    expect(comparison.currentPainAvg, 0);
    expect(comparison.currentPainCount, 1);
    expect(comparison.currentLogCount, 2);
    expect(comparison.previousPainAvg, 2);
    expect(summary.painSeries.map((sample) => sample.pain), [2, 0, 9]);
  });

  test(
    'a cycle read error leaves older symptom-free log history available',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      await db
          .into(db.localDailyLogs)
          .insert(
            LocalDailyLogsCompanion.insert(
              userId: 'user-a',
              logDate: '2000-01-01',
            ),
          );
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          currentUserIdProvider.overrideWithValue('user-a'),
          cycleListProvider.overrideWith(
            (ref) async => throw const AuthFailure(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final summary = (await container.read(
        localPatternSummaryProvider.future,
      ))!;
      expect(summary.loggedDays, 0);
      expect(summary.hasOlderLogs, isTrue);
      expect(summary.cycleComparison, isNull);
    },
  );

  testWidgets('log changes invalidate local and synced Insights', (
    tester,
  ) async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final api = _InsightsApi();
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          currentUserIdProvider.overrideWithValue('user-a'),
          isOfflineTrackingProvider.overrideWithValue(false),
          apiServiceProvider.overrideWithValue(api),
        ],
        child: Consumer(
          builder: (context, watch, child) {
            ref = watch;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      expect(
        (await ref.read(localPatternSummaryProvider.future))!.painSeries,
        isEmpty,
      );
      await ref.read(careServerInsightsProvider.future);
      expect(api.requests, 1);
      final repo = ref.read(dailyLogRepositoryProvider);
      api.offline = true;
      await repo.saveLog(
        'user-a',
        DailyLogCreate(logDate: todayIso(), pain: 5),
      );
      refreshAllAppData(ref);
      expect(
        (await ref.read(localPatternSummaryProvider.future))!
            .painSeries
            .single
            .pain,
        5,
      );
      await ref.read(careServerInsightsProvider.future);
      expect(api.requests, 2);

      api.offline = false;
      await repo.syncPending('user-a');
      await repo.saveLog('user-a', DailyLogCreate(logDate: todayIso()));
      refreshAllAppData(ref);
      expect(
        (await ref.read(localPatternSummaryProvider.future))!.painSeries,
        isEmpty,
      );
      await ref.read(careServerInsightsProvider.future);
      expect(api.requests, 3);
    });
  });
}
