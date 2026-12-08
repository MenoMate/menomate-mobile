import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/content/cycle_health_report.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/screens/cycle_health_report_screen.dart';
import 'package:menomate_mobile/services/api_service.dart';

import 'offline_fake_api.dart';

void main() {
  test('the report only reveals recorded dates inside the requested range', () {
    final start = DateTime(2026, 11, 1);
    final report = buildCycleHealthReport(
      start: '2026-11-02',
      end: '2026-11-04',
      cycles: [
        CycleResponse(
          id: 1,
          userId: 'offline-user',
          periodStart: start,
          periodEnd: DateTime(2026, 11, 5),
          createdAt: start,
          updatedAt: start,
        ),
      ],
      logs: const [],
    );
    expect(
      report,
      contains(
        '2026-11-02 to 2026-11-04 · started before range · ended after range',
      ),
    );
    expect(report, isNot(contains('2026-11-01')));
    expect(report, isNot(contains('2026-11-05')));
  });

  testWidgets(
    'previews local account records and shares only the reviewed text',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final database = AppDatabase.memory();
      addTearDown(database.close);
      final today = todayIso();
      final older = toIsoDate(DateUtils.addDaysToDate(DateTime.now(), -45));
      await tester.runAsync(() async {
        for (final (user, date, note) in [
          ('offline-user', today, 'A private note'),
          ('offline-user', older, 'A note from 45 days ago'),
          ('offline-user', '2020-01-01', 'An older note'),
          ('other-user', today, 'Another account'),
        ]) {
          await database
              .into(database.localDailyLogs)
              .insert(
                LocalDailyLogsCompanion.insert(
                  userId: user,
                  logDate: date,
                  pain: const Value(0),
                  dailyImpact: const Value('some'),
                  flow: const Value('light'),
                  notes: Value(note),
                ),
              );
        }
        await database
            .into(database.localSymptoms)
            .insert(
              LocalSymptomsCompanion.insert(
                userId: 'offline-user',
                logDate: today,
                symptomType: 'headache',
              ),
            );
      });
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const reportShare = MethodChannel('menomate/report_share');
      final shared = <String>[];
      channel.setMockMethodCallHandler(reportShare, (call) async {
        expect(call.method, 'shareReport');
        shared.add(call.arguments as String);
        return null;
      });
      addTearDown(() => channel.setMockMethodCallHandler(reportShare, null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserIdProvider.overrideWithValue('offline-user'),
            appDatabaseProvider.overrideWithValue(database),
            apiServiceProvider.overrideWithValue(
              FakeApiService()..offline = true,
            ),
          ],
          child: MaterialApp(
            theme: MenoMateTheme.starryNightTheme,
            builder: (context, child) => MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.6,
              maxScaleFactor: 1.6,
              child: child!,
            ),
            home: const CycleHealthReportScreen(),
          ),
        ),
      );
      Future<String> preview() async {
        await tester.tap(find.text('Preview report'));
        await tester.runAsync(() async {
          await tester.pumpAndSettle();
        });
        await tester.pumpAndSettle();
        return tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      }

      final first = await preview();
      expect(
        first,
        contains(
          'Flow: light · Pain: 0/10 · Daily impact: Some impact · Symptoms: Headache',
        ),
      );
      expect(first, isNot(contains('A private note')));
      expect(first, isNot(contains(older)));
      expect(first, isNot(contains('2020-01-01')));
      expect(first, isNot(contains('Current estimate')));
      expect(first, isNot(contains('Current saved medication list')));
      expect(shared, isEmpty);
      await tester.tap(find.text('Share report'));
      await tester.pumpAndSettle();
      expect(shared, [first]);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Preview report'), findsOneWidget);
      await tester.tap(find.text('Last 90 days'));
      await tester.pumpAndSettle();
      for (final label in [
        'Include daily notes',
        'Include next-period estimate',
      ]) {
        final option = find.text(label);
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }
      final withNotes = await preview();
      expect(withNotes, contains('A private note'));
      expect(withNotes, contains('A note from 45 days ago'));
      expect(withNotes, contains('Current estimate'));
      expect(withNotes, isNot(contains('An older note')));
      expect(withNotes, isNot(contains('Another account')));
      expect(shared, [first]);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
