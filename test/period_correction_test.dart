import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/cycle_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/cycle.dart';

import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/screens/period_history_screen.dart';
import 'package:menomate_mobile/services/api_service.dart';

import 'offline_fake_api.dart';

class _DelayedRefresh extends FakeApiService {
  Completer<void>? started;
  final release = Completer<void>();

  @override
  Future<List<CycleResponse>> fetchCycles() async {
    final snapshot = await super.fetchCycles();
    final signal = started;
    if (signal != null && !signal.isCompleted) {
      signal.complete();
      await release.future;
    }
    return snapshot;
  }
}

void main() {
  testWidgets('period history requires confirmation before removing a period', (
    tester,
  ) async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await db
        .into(db.localCycles)
        .insert(
          LocalCyclesCompanion.insert(
            localId: 'mistaken-start',
            userId: kOfflineUserId,
            periodStart: todayIso(),
          ),
        );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiServiceProvider.overrideWithValue(FakeApiService()),
          currentUserIdProvider.overrideWithValue(kOfflineUserId),
          isOfflineTrackingProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(home: PeriodHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ongoing'), findsOneWidget);
    await tester.tap(find.text('Ongoing'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Ongoing'),
      ),
      findsOneWidget,
    );
    expect(find.text('Clear end date'), findsNothing);
    await tester.tap(find.text('End date'));
    await tester.pumpAndSettle();
    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(picker.initialDate, isNull);
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save dates'));
    await tester.pumpAndSettle();
    expect((await db.select(db.localCycles).getSingle()).periodEnd, isNull);
    await tester.tap(find.byTooltip('Period options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Ongoing'), findsOneWidget);
    await tester.tap(find.byTooltip('Period options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove period'));
    await tester.pumpAndSettle();
    expect(find.text('No periods recorded yet.'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'period history fits a narrow screen in ${dark ? 'Starry Night' : 'Sakura'}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase.memory();
        addTearDown(db.close);
        final today = DateTime.now();
        final pastYear = today.year - 1;
        await db
            .into(db.localCycles)
            .insert(
              LocalCyclesCompanion.insert(
                localId: 'current',
                userId: kOfflineUserId,
                periodStart: todayIso(),
                periodEnd: Value(todayIso()),
              ),
            );
        await db
            .into(db.localCycles)
            .insert(
              LocalCyclesCompanion.insert(
                localId: 'past',
                userId: kOfflineUserId,
                periodStart: '$pastYear-11-17',
                periodEnd: Value('$pastYear-11-22'),
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              apiServiceProvider.overrideWithValue(FakeApiService()),
              currentUserIdProvider.overrideWithValue(kOfflineUserId),
              isOfflineTrackingProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: dark
                  ? MenoMateTheme.starryNightTheme
                  : MenoMateTheme.sakuraTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(1.6)),
                child: child!,
              ),
              home: const PeriodHistoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Current cycle'), findsOneWidget);
        expect(find.text('Bleeding ended'), findsOneWidget);
        expect(find.text('$pastYear'), findsOneWidget);
        expect(find.text('17–22 Nov'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Bleeding ended'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Clear end date'));
        await tester.tap(find.text('Clear end date'));
        await tester.pumpAndSettle();
        expect(find.text('Ongoing'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'removing a guest period keeps other recorded periods and daily logs',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final repo = CycleRepository(db, FakeApiService());
      const user = kOfflineUserId;
      await db
          .into(db.localCycles)
          .insert(
            LocalCyclesCompanion.insert(
              localId: 'previous',
              userId: user,
              periodStart: '2026-10-01',
            ),
          );
      await db
          .into(db.localCycles)
          .insert(
            LocalCyclesCompanion.insert(
              localId: 'mistake',
              userId: user,
              periodStart: '2026-11-01',
            ),
          );
      await db
          .into(db.localDailyLogs)
          .insert(
            LocalDailyLogsCompanion.insert(userId: user, logDate: '2026-11-01'),
          );
      final records = (await repo.loadCyclesLocal(user)).dataOrNull!;
      await repo.correctPeriod(
        user,
        records.first.id,
        localOnly: true,
        remove: true,
      );
      expect((await db.select(db.localCycles).getSingle()).localId, 'previous');
      expect(
        (await db.select(db.localDailyLogs).getSingle()).logDate,
        '2026-11-01',
      );
      await repo.correctPeriod(
        user,
        records.last.id,
        localOnly: true,
        remove: false,
        start: '2026-10-02',
      );
      expect(
        (await db.select(db.localCycles).getSingle()).periodStart,
        '2026-10-02',
      );
    },
  );

  test('editing a synced period can set and clear its last day', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final api = FakeApiService();
    final repo = CycleRepository(db, api);
    const user = 'user-a';
    await repo.startPeriod(user, '2026-10-02', localOnly: true);
    final id = (await repo.loadCyclesLocal(user)).dataOrNull!.single.id;
    await repo.syncPending(user);

    await repo.correctPeriod(
      user,
      id,
      localOnly: false,
      remove: false,
      start: '2026-10-01',
      end: '2026-10-05',
    );
    expect(api.serverCycles.single.periodStart, DateTime(2026, 10, 1));
    expect(api.serverCycles.single.periodEnd, DateTime(2026, 10, 5));
    expect(
      (await db.select(db.localCycles).getSingle()).periodEnd,
      '2026-10-05',
    );

    await repo.correctPeriod(
      user,
      id,
      localOnly: false,
      remove: false,
      clearEnd: true,
    );
    expect(api.serverCycles.single.periodEnd, isNull);
    expect((await db.select(db.localCycles).getSingle()).periodEnd, isNull);
  });

  test('a stale refresh cannot recreate a removed synced period', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final api = _DelayedRefresh();
    final repo = CycleRepository(db, api);
    const user = 'user-a';
    await repo.startPeriod(user, todayIso(), localOnly: true);
    final id = (await repo.loadCyclesLocal(user)).dataOrNull!.single.id;
    await repo.syncPending(user);

    api.started = Completer<void>();
    final refresh = repo.loadCycles(user);
    await api.started!.future;
    try {
      await repo.correctPeriod(user, id, localOnly: false, remove: true);
    } finally {
      api.release.complete();
    }
    await refresh;
    expect(await db.select(db.localCycles).get(), isEmpty);
    expect(api.serverCycles, isEmpty);
  });
}
