import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/models/profile.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/providers/profile_provider.dart';
import 'package:menomate_mobile/screens/symptom_logger_screen.dart';
import 'package:menomate_mobile/services/api_service.dart';

import 'offline_fake_api.dart';

class _QuietProfileNotifier extends ProfileNotifier {
  @override
  Future<DataState<Profile?>> build() async => const NoData();
}

void main() {
  group('Daily Wellness UI pass — synthetic fixtures', () {
    testWidgets(
      'no history: wellbeing appears first and Cycle details is collapsed yet accessible on any date',
      (tester) async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        final api = FakeApiService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              apiServiceProvider.overrideWithValue(api),
              currentUserIdProvider.overrideWithValue('u1'),
              isOfflineTrackingProvider.overrideWithValue(true),
              profileProvider.overrideWith(() => _QuietProfileNotifier()),
              cycleListProvider.overrideWith(
                (ref) async => const Fresh<List<CycleResponse>>([]),
              ),
              currentCycleProvider.overrideWith(
                (ref) async => Fresh<CurrentCycleResponse?>(
                  CurrentCycleResponse(
                    hasData: true,
                    currentCycleDay: 2,
                    phase: 'menstrual',
                    isBleeding: true,
                    predictionConfidence: 'low',
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.sakuraTheme,
              home: const SymptomLoggerScreen(initialDate: '2026-11-15'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Wellbeing appears before Cycle details
        final wellbeingY = tester.getTopLeft(find.text('WELLBEING')).dy;
        final cycleY = tester.getTopLeft(find.text('Cycle details')).dy;
        expect(wellbeingY, lessThan(cycleY));

        // Even though phase estimate is 'menstrual', there is no recorded period
        // covering 2026-11-15, so Cycle details remains collapsed.
        expect(find.text('Menstrual flow'), findsNothing);

        // Accessible on any date when tapped
        await tester.ensureVisible(find.text('Cycle details'));
        await tester.tap(find.text('Cycle details'));
        await tester.pumpAndSettle();
        expect(find.text('Menstrual flow'), findsOneWidget);
        expect(find.text('Discharge'), findsOneWidget);
      },
    );

    testWidgets(
      'recorded period day auto-opens Cycle details even when phase estimate is luteal',
      (tester) async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        final api = FakeApiService();
        final now = DateTime.now();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              apiServiceProvider.overrideWithValue(api),
              currentUserIdProvider.overrideWithValue('u1'),
              isOfflineTrackingProvider.overrideWithValue(true),
              profileProvider.overrideWith(() => _QuietProfileNotifier()),
              cycleListProvider.overrideWith(
                (ref) async => Fresh<List<CycleResponse>>([
                  CycleResponse(
                    id: 1,
                    userId: 'u1',
                    periodStart: DateTime(2026, 11, 10),
                    periodEnd: DateTime(2026, 11, 14),
                    createdAt: now,
                    updatedAt: now,
                  ),
                ]),
              ),
              currentCycleProvider.overrideWith(
                (ref) async => Fresh<CurrentCycleResponse?>(
                  CurrentCycleResponse(
                    hasData: true,
                    currentCycleDay: 20,
                    phase: 'luteal',
                    isBleeding: false,
                    predictionConfidence: 'high',
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.starryNightTheme,
              home: const SymptomLoggerScreen(initialDate: '2026-11-12'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Recorded period day · Flow & discharge'),
          findsOneWidget,
        );
        expect(find.text('Menstrual flow'), findsOneWidget);
      },
    );

    testWidgets(
      'existing flow entry auto-opens Cycle details and collapsing preserves flow & discharge on save',
      (tester) async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        final api = FakeApiService();
        const targetDate = '2026-11-20';

        await db
            .into(db.localDailyLogs)
            .insert(
              LocalDailyLogsCompanion.insert(
                userId: 'u1',
                logDate: targetDate,
                flow: const Value('medium'),
                discharge: const Value('creamy'),
                pain: const Value(3),
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              apiServiceProvider.overrideWithValue(api),
              currentUserIdProvider.overrideWithValue('u1'),
              isOfflineTrackingProvider.overrideWithValue(true),
              profileProvider.overrideWith(() => _QuietProfileNotifier()),
              cycleListProvider.overrideWith(
                (ref) async => const Fresh<List<CycleResponse>>([]),
              ),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.sakuraTheme,
              home: const SymptomLoggerScreen(initialDate: targetDate),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Auto-opened because existing flow entry is present
        expect(find.text('Menstrual flow'), findsOneWidget);

        // Collapse Cycle details
        await tester.ensureVisible(find.text('Cycle details'));
        await tester.tap(find.text('Cycle details'));
        await tester.pumpAndSettle();
        expect(find.text('Menstrual flow'), findsNothing);
        expect(find.text('Flow: Medium · Discharge: Creamy'), findsOneWidget);

        // Save while collapsed -> existing flow & discharge are preserved
        await tester.ensureVisible(
          find.widgetWithText(ElevatedButton, 'Save Log'),
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save Log'));
        await tester.pumpAndSettle();

        final saved = await (db.select(db.localDailyLogs)).getSingle();
        expect(saved.flow, 'medium');
        expect(saved.discharge, 'creamy');
        expect(saved.pain, 3);
      },
    );
  });
}
