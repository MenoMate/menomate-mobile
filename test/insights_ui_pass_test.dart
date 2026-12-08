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
    DateTime? today,
    bool cyclesUnavailable = false,
    bool logsUnavailable = false,
  }) {
    final summary = computeLocalPatterns(
      cycles: cycles,
      logs: logs,
      today: today ?? DateTime.now(),
      windowDays: 90,
    );
    final freqs = <String, int>{};
    for (final l in logs) {
      for (final s in l.symptoms) {
        freqs[s.symptomType] = (freqs[s.symptomType] ?? 0) + 1;
      }
    }

    return ProviderScope(
      retry: (_, _) => null,
      overrides: [
        isOfflineTrackingProvider.overrideWithValue(false),
        currentCycleProvider.overrideWith(
          (ref) async => Fresh<CurrentCycleResponse?>(current),
        ),
        cycleListProvider.overrideWith(
          (ref) async => cyclesUnavailable
              ? const Unavailable<List<CycleResponse>>('Couldn’t load cycles')
              : Fresh<List<CycleResponse>>(cycles),
        ),
        symptomFrequencyProvider.overrideWith((ref) async => freqs),
        localLogsInRangeProvider.overrideWith(
          (ref, range) async => [
            for (final log in logs)
              if (log.logDate.compareTo(range.start) >= 0 &&
                  log.logDate.compareTo(range.end) <= 0)
                log,
          ],
        ),
        localPatternSummaryProvider.overrideWith((ref) async {
          if (logsUnavailable) throw StateError('Couldn’t load logs');
          return summary;
        }),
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

    for (final cyclesUnavailable in [true, false]) {
      testWidgets(
        cyclesUnavailable
            ? 'unavailable cycle history does not present as empty'
            : 'failed daily history does not present as empty',
        (tester) async {
          await tester.pumpWidget(
            buildInsights(
              cycles: const [],
              logs: const [],
              cyclesUnavailable: cyclesUnavailable,
              logsUnavailable: !cyclesUnavailable,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('History unavailable'), findsOneWidget);
          expect(find.text('No cycles or daily logs yet'), findsNothing);
        },
      );
    }

    testWidgets(
      'local log observations remain visible when cycle history is unavailable',
      (tester) async {
        await tester.pumpWidget(
          buildInsights(
            cycles: const [],
            cyclesUnavailable: true,
            today: DateTime(2026, 11, 30),
            logs: [
              for (final (id, date) in [(1, '2026-11-28'), (2, '2026-11-29')])
                DailyLogResponse(
                  id: id,
                  userId: 'u1',
                  logDate: date,
                  symptoms: [SymptomItem(symptomType: 'cramps', severity: 3)],
                ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cramps logged on 2 days'), findsOneWidget);
        expect(find.text('History unavailable'), findsNothing);
        expect(find.text('No cycles or daily logs yet'), findsNothing);

        expect(find.textContaining('2 of 2 saved log days'), findsOneWidget);
        await tester.tap(find.text('View matching entries'));
        await tester.pumpAndSettle();
        expect(find.text('Nov 28, 2026'), findsOneWidget);
        expect(find.text('Nov 29, 2026'), findsOneWidget);
      },
    );

    testWidgets(
      'a few logs lead with a symptom observation and keep an unverified synced finding',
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
                explanation: 'Cramps recorded in the synced history.',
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

        final charts = find.text('Charts & pattern details');
        await tester.scrollUntilVisible(charts, 200);
        expect(
          find.text('Recent pain scores (0\u201310 fixed scale · last 2)'),
          findsNothing,
        );
        await tester.tap(charts);
        await tester.pumpAndSettle();
        expect(
          find.text('Recent pain scores (0\u201310 fixed scale · last 2)'),
          findsOneWidget,
        );

        // A matching symptom and duration do not identify the same dates.
        await tester.scrollUntilVisible(
          find.text('Frequent cramps'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Frequent cramps'), findsOneWidget);
        expect(find.text('Mood & pain link'), findsOneWidget);
      },
    );

    testWidgets(
      'same-day pain comparison keeps a synced trend over full cycles',
      (tester) async {
        final now = DateTime(2026, 11, 30);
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
            today: now,
            cycles: cycles,
            logs: logs,
            serverInsights: const [
              CareInsight(
                insightId: 'ins-3',
                insightType: 'pain_trend',
                title: 'Pain over the full previous cycle',
                explanation:
                    'Synced average includes more days of the previous cycle.',
                timePeriod: 'Oct 30–Nov 27 vs Nov 28–30',
                confidence: 'medium',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Cycle pain comparison'), findsOneWidget);
        expect(
          find.textContaining('Nov 28, 2026 – Nov 30, 2026'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Oct 30, 2026 – Nov 1, 2026'),
          findsOneWidget,
        );
        expect(find.text('Pain over the full previous cycle'), findsOneWidget);
        expect(find.text('Patterns from synced records'), findsOneWidget);
        expect(
          find.text('Calculated from your synced account records.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Oct 30–Nov 27 vs Nov 28–30'),
          findsOneWidget,
        );
        // Active-day coverage and pain breakdown live inside details, not lead card
        expect(find.textContaining('active days'), findsNothing);
        expect(find.textContaining('unrated'), findsNothing);

        await tester.tap(find.text('Charts & pattern details'));
        await tester.pumpAndSettle();
        expect(
          find.text('Latest 2 observed cycle lengths (days, start to start)'),
          findsOneWidget,
        );
        expect(find.textContaining('active days'), findsOneWidget);
        expect(find.textContaining('unrated'), findsOneWidget);
      },
    );

    testWidgets(
      'explains single-entry pattern limit once across multiple symptoms and opens info sheet',
      (tester) async {
        final now = DateTime(2026, 11, 30);
        await tester.pumpWidget(
          buildInsights(
            today: now,
            cycles: const [],
            logs: [
              DailyLogResponse(
                id: 1,
                userId: 'u1',
                logDate: '2026-11-29',
                symptoms: [
                  SymptomItem(symptomType: 'cramps', severity: 3),
                  SymptomItem(symptomType: 'headache', severity: 2),
                ],
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 day (single entry)'), findsNWidgets(2));
        expect(
          find.text(
            'A single entry needs repeated entries across cycles to form a pattern.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('How patterns work'));
        await tester.pumpAndSettle();
        expect(find.text('How patterns work'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
      },
    );
  });
}
