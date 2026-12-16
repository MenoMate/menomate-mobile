import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/content/local_insights_engine.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/daily_log_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/models/daily_log.dart';
import 'package:menomate_mobile/models/therapy.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/providers/auth_provider.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/providers/wearable_config_provider.dart';
import 'package:menomate_mobile/screens/device_screen.dart';
import 'package:menomate_mobile/screens/tabs/insights_tab.dart';
import 'package:menomate_mobile/services/ble_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_fake_api.dart';

void main() {
  group('DailyLogRepository.refreshLogsInRange', () {
    late AppDatabase db;
    late FakeApiService api;
    late DailyLogRepository repo;

    setUp(() {
      db = AppDatabase.memory();
      api = FakeApiService();
      repo = DailyLogRepository(db, api);
    });

    tearDown(() async => db.close());

    test(
      'pulls remote logs on fresh sign-in and preserves pain=0 vs null',
      () async {
        api.serverLogs['2026-12-10'] = DailyLogResponse(
          id: 1,
          userId: 'user-a',
          logDate: '2026-12-10',
          pain: 0,
          mood: ['calm'],
          symptoms: [SymptomItem(symptomType: 'headache', severity: 2)],
        );
        api.serverLogs['2026-12-11'] = DailyLogResponse(
          id: 2,
          userId: 'user-a',
          logDate: '2026-12-11',
          pain: null,
          mood: ['happy'],
          symptoms: [SymptomItem(symptomType: 'low_energy', severity: 3)],
        );

        final pulled = await repo.refreshLogsInRange(
          'user-a',
          start: '2026-12-01',
          end: '2026-12-16',
        );
        expect(pulled, hasLength(2));
        expect(pulled[0].pain, 0);
        expect(pulled[1].pain, isNull);
        expect(pulled[1].symptoms.first.symptomType, 'low_energy');
      },
    );

    test(
      'preserves pending local edit and falls back cleanly when offline',
      () async {
        api.offline = true;
        await repo.saveLog(
          'user-a',
          DailyLogCreate(logDate: '2026-12-12', pain: 6, mood: ['tired']),
        );

        api.offline = false;
        api.serverLogs['2026-12-12'] = DailyLogResponse(
          id: 3,
          userId: 'user-a',
          logDate: '2026-12-12',
          pain: 1,
          mood: ['calm'],
        );
        api.serverLogs['2026-12-13'] = DailyLogResponse(
          id: 4,
          userId: 'user-a',
          logDate: '2026-12-13',
          pain: 2,
          mood: ['calm'],
        );

        final refreshed = await repo.refreshLogsInRange(
          'user-a',
          start: '2026-12-01',
          end: '2026-12-16',
        );
        expect(refreshed, hasLength(2));
        expect(refreshed.firstWhere((l) => l.logDate == '2026-12-12').pain, 6);
        expect(refreshed.firstWhere((l) => l.logDate == '2026-12-13').pain, 2);

        api.offline = true;
        final offlineLogs = await repo.refreshLogsInRange(
          'user-a',
          start: '2026-12-01',
          end: '2026-12-16',
        );
        expect(offlineLogs, hasLength(2));
      },
    );
  });

  group('Synced patterns readability and details sheet', () {
    Widget buildInsightsWithSynced(ThemeData theme) {
      final insights = [
        const CareInsight(
          insightId: 'freq_low_energy',
          insightType: 'frequent_symptom',
          title: 'Most frequently logged symptom: low_energy',
          explanation: 'You logged low_energy on 14 of 36 logged days in the last 90 days.',
          timePeriod: 'last 90 days',
          confidence: 'high',
          caveat: 'Based only on 36 logged days; unlogged days are not assumed symptom-free.',
          supportingCounts: {
            'symptom': 'low_energy',
            'occurrences': 14,
            'logged_days': 36,
          },
          dataCompleteness: {
            'logged_days': 36,
            'window_days': 90,
            'coverage_ratio': 0.4,
          },
        ),
        const CareInsight(
          insightId: 'cycle_day_headache_days_6-12',
          insightType: 'cycle_day_pattern',
          title: 'Headache around days 6-12',
          explanation: 'Headache was recorded during days 6-12 in 3 of your 3 tracked cycles.',
          timePeriod: '3 tracked cycles',
          confidence: 'moderate',
          caveat: 'Denominator includes only cycles with logged days; untracked cycles are excluded.',
          supportingCounts: {
            'symptom': 'headache',
            'cycle_day_window': 'days 6-12',
            'cycles_with_symptom': 3,
            'tracked_cycles': 3,
          },
          dataCompleteness: {
            'logged_days': 36,
            'window_days': 90,
            'coverage_ratio': 0.4,
          },
        ),
        const CareInsight(
          insightId: 'cycle_day_cramps_days_1-5',
          insightType: 'cycle_day_pattern',
          title: 'Cramps around days 1-5',
          explanation: 'Cramps recorded during days 1-5.',
          timePeriod: '3 tracked cycles',
          confidence: 'moderate',
        ),
      ];

      return ProviderScope(
        overrides: [
          isOfflineTrackingProvider.overrideWithValue(false),
          currentCycleProvider.overrideWith(
            (ref) async => const Fresh<CurrentCycleResponse?>(null),
          ),
          cycleListProvider.overrideWith(
            (ref) async => const Fresh<List<CycleResponse>>([]),
          ),
          symptomFrequencyProvider.overrideWith(
            (ref) async => const <String, int>{},
          ),
          localLogsInRangeProvider.overrideWith(
            (ref, _) async => const <DailyLogResponse>[],
          ),
          localPatternSummaryProvider.overrideWith(
            (ref) async => computeLocalPatterns(
              cycles: const [],
              logs: const [],
              today: DateTime(2026, 12, 16),
            ),
          ),
          careServerInsightsProvider.overrideWith(
            (ref) async => (items: insights, serverUnavailable: false),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          home: const Scaffold(body: InsightsTab()),
        ),
      );
    }

    for (final entry in {
      'light': MenoMateTheme.sakuraTheme,
      'dark': MenoMateTheme.starryNightTheme,
    }.entries) {
      testWidgets(
        'formats plain-language findings and opens info sheet (${entry.key})',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(buildInsightsWithSynced(entry.value));
          await tester.pumpAndSettle();

          expect(find.text('Patterns from synced records'), findsOneWidget);
          expect(find.text('Low energy logged most often'), findsOneWidget);
          expect(find.text('Logged on 14 of 36 logged days.'), findsOneWidget);
          expect(find.text('Headache around cycle days 6–12'), findsOneWidget);
          expect(find.text('Logged in 3 of 3 tracked cycles.'), findsOneWidget);
          expect(find.text('Cramps around cycle days 1–5'), findsOneWidget);
          expect(find.textContaining('low_energy'), findsNothing);
          expect(find.textContaining(r'$'), findsNothing);

          await tester.tap(find.byTooltip('Synced pattern details'));
          await tester.pumpAndSettle();

          expect(find.text('Synced pattern details'), findsOneWidget);
          expect(find.text('Range: last 90 days'), findsOneWidget);
          expect(find.text('Coverage: 36/90 days (40%)'), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('DeviceScreen therapy history', () {
    testWidgets('displays synced therapy sessions under 10 minutes', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final fakeUser = User(
        id: 'user-a',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-12-01T00:00:00Z',
      );
      final sessions = [
        TherapySessionResponse(
          id: 1,
          userId: 'user-a',
          deviceId: 'MenoMate-Demo-Band',
          startedAt: DateTime.utc(2026, 12, 15, 14, 0),
          endedAt: DateTime.utc(2026, 12, 15, 14, 7),
          mode: 'deep_heat',
          targetTemperatureC: 41.0,
          vibrationIntensity: 70,
          vibrationMode: 'pulse',
          painBefore: 8,
          painAfter: 4,
          feedback: 'just_right',
          createdAt: DateTime.utc(2026, 12, 15, 14, 7),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(fakeUser)),
            wearableConfigProvider.overrideWith(WearableConfigNotifier.new),
            bleConnectionStatusProvider.overrideWith(
              (ref) => Stream.value(BleConnectionStatus.disconnected),
            ),
            discoveredWearablesProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            bleErrorProvider.overrideWith((ref) => Stream.value(null)),
            bleIsBusyProvider.overrideWith((ref) => Stream.value(false)),
            wearableStatusProvider.overrideWith(
              (ref) => Stream.value(const WearableDeviceStatus()),
            ),
            wearableSessionReviewProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            therapyHistoryProvider.overrideWith((ref) async => sessions),
          ],
          child: MaterialApp(
            theme: MenoMateTheme.sakuraTheme,
            home: const DeviceScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Therapy history'), findsOneWidget);
      expect(find.text('Heat + vibration session'), findsOneWidget);
      expect(find.textContaining('7 min'), findsOneWidget);
      expect(find.text('Heat 41 °C · Pulse vibration, 70%'), findsOneWidget);
      expect(find.text('Pain 8/10 → 4/10 · Felt just right'), findsOneWidget);
    });
  });
}
