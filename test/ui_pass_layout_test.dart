import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/notification_provider.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/screens/calendar_screen.dart';
import 'package:menomate_mobile/screens/device_screen.dart';
import 'package:menomate_mobile/screens/tabs/assistant_tab.dart';
import 'package:menomate_mobile/screens/tabs/home_tab.dart';
import 'package:menomate_mobile/screens/tabs/insights_tab.dart';
import 'package:menomate_mobile/screens/tabs/settings_tab.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:menomate_mobile/services/ble_service.dart';
import 'package:menomate_mobile/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'offline_fake_api.dart';

class _LayoutNotificationPrefs extends NotificationPrefsNotifier {
  @override
  NotificationPreferences build() => const NotificationPreferences();
}

class _DisconnectedWearable extends BleService {
  @override
  bool get isConnected => false;
}

void main() {
  for (final dark in [false, true]) {
    for (final entry in <(String, Widget)>[
      ('Home', const HomeTab()),
      ('Calendar', const CalendarScreen()),
      ('Insights', const InsightsTab()),
      ('Care', const AssistantTab()),
      ('Settings', const SettingsTab()),
      ('Device', const DeviceScreen()),
    ]) {
      testWidgets(
        [
          entry.$1,
          'fits narrow layout with enlarged text (dark: $dark)',
        ].join(' '),
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.physicalSize = const Size(320, 720);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final db = AppDatabase.memory();
          addTearDown(db.close);
          final wearable = _DisconnectedWearable();
          final now = DateTime.now();
          final start = DateTime(now.year, now.month, now.day - 13);
          final cycles = <CycleResponse>[
            for (final offset in [56, 28, 0])
              CycleResponse(
                id: offset + 1,
                userId: 'offline-local',
                periodStart: DateTime(
                  start.year,
                  start.month,
                  start.day - offset,
                ),
                periodEnd: DateTime(
                  start.year,
                  start.month,
                  start.day - offset + 4,
                ),
                periodLengthDays: 5,
                createdAt: now,
                updatedAt: now,
              ),
          ];
          if (entry.$1 == 'Insights') {
            for (var index = 0; index < 6; index++) {
              await db
                  .into(db.localDailyLogs)
                  .insert(
                    LocalDailyLogsCompanion.insert(
                      userId: 'offline-local',
                      logDate: toIsoDate(
                        DateTime(now.year, now.month, now.day - index),
                      ),
                      pain: Value(index),
                    ),
                  );
            }
          }
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                apiServiceProvider.overrideWithValue(
                  FakeApiService()..offline = true,
                ),
                currentUserIdProvider.overrideWithValue('offline-local'),
                authUserIdProvider.overrideWithValue(null),
                isOfflineTrackingProvider.overrideWithValue(true),
                notificationPrefsProvider.overrideWith(
                  _LayoutNotificationPrefs.new,
                ),
                bleServiceProvider.overrideWithValue(wearable),
                currentCycleProvider.overrideWith(
                  (ref) async => Fresh(
                    CurrentCycleResponse(
                      hasData: true,
                      isBleeding: false,
                      currentCycleDay: 14,
                      latestPeriodStart: start,
                      phase: 'ovulation',
                      predictedCycleLength: 28,
                      predictionConfidence: 'low',
                    ),
                  ),
                ),
                cycleListProvider.overrideWith(
                  (ref) async => entry.$1 == 'Insights'
                      ? Fresh(cycles)
                      : const NoData<List<CycleResponse>>(),
                ),
              ],
              child: MaterialApp(
                theme: dark
                    ? MenoMateTheme.starryNightTheme
                    : MenoMateTheme.sakuraTheme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: child!,
                ),
                home: entry.$2,
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (entry.$1 == 'Insights') {
            await tester.tap(find.text('Charts & pattern details'));
            await tester.pumpAndSettle();
            expect(
              find.textContaining('observed cycle lengths'),
              findsOneWidget,
            );
            await tester.scrollUntilVisible(
              find.textContaining('Recent pain scores'),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
          }
        },
      );
    }
  }
}
