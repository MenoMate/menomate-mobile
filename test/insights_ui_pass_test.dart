import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/content/local_insights_engine.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/models/daily_log.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/screens/tabs/insights_tab.dart';

void main() {
  Widget buildInsights({
    required List<CycleResponse> cycles,
    required List<DailyLogResponse> logs,
    CurrentCycleResponse? current,
    List<CareInsight> serverInsights = const [],
    bool serverUnavailable = false,
    ThemeData? theme,
  }) {
    final now = DateTime.now();
    final summary = (cycles.isEmpty && logs.isEmpty)
        ? null
        : computeLocalPatterns(
            cycles: cycles,
            logs: logs,
            today: now,
            windowDays: 90,
          );
    final freqs = <String, int>{};
    for (final l in logs) {
      for (final s in l.symptoms) {
        freqs[s.symptomType] = (freqs[s.symptomType] ?? 0) + 1;
      }
    }

    return ProviderScope(
      overrides: [
        isOfflineTrackingProvider.overrideWithValue(false),
        currentCycleProvider.overrideWith(
          (ref) async => Fresh<CurrentCycleResponse?>(current),
        ),
        cycleListProvider.overrideWith(
          (ref) async => Fresh<List<CycleResponse>>(cycles),
        ),
        symptomFrequencyProvider.overrideWith((ref) async => freqs),
        localPatternSummaryProvider.overrideWith((ref) async => summary),
        careServerInsightsProvider.overrideWith(
          (ref) async =>
              (items: serverInsights, serverUnavailable: serverUnavailable),
        ),
      ],
      child: MaterialApp(
        theme: theme ?? MenoMateTheme.sakuraTheme,
        home: const InsightsTab(),
      ),
    );
  }

  group('Insights UI pass — synthetic fixtures', () {
    testWidgets(
      'no history leads with concise empty summary and educational topics',
      (tester) async {
        await tester.pumpWidget(
          buildInsights(cycles: const [], logs: const []),
        );
        await tester.pumpAndSettle();

        expect(find.text('No cycles or daily logs yet'), findsOneWidget);
        expect(find.text('Charts & pattern details'), findsNothing);
        expect(find.text('Most frequently logged symptoms'), findsNothing);
        expect(find.text('Understand your cycle'), findsOneWidget);
      },
    );

    testWidgets(
      'a few logs leads with supported symptom observation, reveals charts in details, and deduplicates synced card',
      (tester) async {
        final now = DateTime.now();
        String isoDaysAgo(int d) =>
            now.subtract(Duration(days: d)).toIso8601String().substring(0, 10);

        final logs = [
          DailyLogResponse(
            id: 1,
            userId: 'u1',
            logDate: isoDaysAgo(2),
            pain: 4,
            symptoms: [SymptomItem(symptomType: 'cramps', severity: 3)],
          ),
          DailyLogResponse(
            id: 2,
            userId: 'u1',
            logDate: isoDaysAgo(1),
            pain: 6,
            symptoms: [SymptomItem(symptomType: 'cramps', severity: 4)],
          ),
        ];

        await tester.pumpWidget(
          buildInsights(
            cycles: [
              CycleResponse(
                id: 1,
                userId: 'u1',
                periodStart: now.subtract(const Duration(days: 3)),
                createdAt: now,
                updatedAt: now,
              ),
            ],
            logs: logs,
            serverInsights: const [
              CareInsight(
                insightId: 'ins-1',
                insightType: 'frequent_symptom',
                title: 'Frequent cramps',
                explanation: 'Duplicate local symptom observation',
                timePeriod: 'Last 90 days',
                confidence: 'medium',
              ),
              CareInsight(
                insightId: 'ins-2',
                insightType: 'mood_pain_cooccurrence',
                title: 'Mood & pain link',
                explanation: 'Unique synced observation',
                timePeriod: 'Last 90 days',
                confidence: 'low',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Lead observation
        expect(find.text('Cramps logged on 2 days'), findsOneWidget);

        // Duplicate synced insight suppressed; non-duplicate kept
        expect(find.text('Frequent cramps'), findsNothing);
        expect(find.text('Mood & pain link'), findsOneWidget);

        // Charts live inside expandable details
        expect(
          find.text('Recent pain scores (0\u201310 fixed scale · last 2)'),
          findsNothing,
        );
        await tester.tap(find.text('Charts & pattern details'));
        await tester.pumpAndSettle();
        expect(
          find.text('Recent pain scores (0\u201310 fixed scale · last 2)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'several cycles leads with cycle pain comparison and suppresses duplicate synced pain_trend',
      (tester) async {
        final now = DateTime.now();
        final cycles = [
          CycleResponse(
            id: 1,
            userId: 'u1',
            periodStart: now.subtract(const Duration(days: 60)),
            periodEnd: now.subtract(const Duration(days: 56)),
            createdAt: now,
            updatedAt: now,
          ),
          CycleResponse(
            id: 2,
            userId: 'u1',
            periodStart: now.subtract(const Duration(days: 31)),
            periodEnd: now.subtract(const Duration(days: 27)),
            createdAt: now,
            updatedAt: now,
          ),
          CycleResponse(
            id: 3,
            userId: 'u1',
            periodStart: now.subtract(const Duration(days: 2)),
            createdAt: now,
            updatedAt: now,
          ),
        ];
        String isoDaysAgo(int d) =>
            now.subtract(Duration(days: d)).toIso8601String().substring(0, 10);
        final logs = [
          DailyLogResponse(
            id: 1,
            userId: 'u1',
            logDate: isoDaysAgo(30),
            pain: 4,
          ),
          DailyLogResponse(
            id: 2,
            userId: 'u1',
            logDate: isoDaysAgo(1),
            pain: 6,
          ),
        ];

        await tester.pumpWidget(
          buildInsights(
            theme: MenoMateTheme.starryNightTheme,
            cycles: cycles,
            logs: logs,
            serverInsights: const [
              CareInsight(
                insightId: 'ins-3',
                insightType: 'pain_trend',
                title: 'Pain comparison',
                explanation: 'Duplicate pain comparison',
                timePeriod: 'Last 90 days',
                confidence: 'medium',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Cycle pain comparison'), findsOneWidget);
        expect(find.text('Synced Care insights'), findsNothing);

        await tester.tap(find.text('Charts & pattern details'));
        await tester.pumpAndSettle();
        expect(
          find.text('Latest 2 observed cycle lengths (days, start to start)'),
          findsOneWidget,
        );
      },
    );
  });
}
