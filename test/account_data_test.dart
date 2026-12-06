import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/providers/account_data_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/notification_provider.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/screens/privacy_data_screen.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:menomate_mobile/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_fake_api.dart';

class _AccountApi extends FakeApiService {
  bool failDelete = false;
  int deleteRequests = 0;

  @override
  Future<Map<String, dynamic>> fetchAccountExport() async => {
    'format_version': 1,
    'records': {
      'daily_logs': ['cloud records'],
    },
  };

  @override
  Future<void> deleteAccount() async {
    deleteRequests++;
    if (failDelete) throw const NetworkUnavailable('Synthetic failure');
  }
}

class _Reminders extends NotificationService {
  int cancels = 0;
  bool failCancel = false;

  @override
  Future<void> cancelAll() async {
    cancels++;
    if (failCancel) {
      throw StateError('Simulated interruption before cleanup finished');
    }
  }
}

void main() {
  const userA = 'user-a';
  const userB = 'user-b';
  const revocation = '{"granted":false,"categories":[],"pending":true}';

  late AppDatabase database;
  late _AccountApi api;
  late _Reminders reminders;
  late ProviderContainer container;
  late List<String> signedOut;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'care_consent_v2.$userA': revocation,
      'menomate.onboarding_ctx.goal.$userA': 'track_cycle',
      'menomate.onboarding_ctx.goal.$userB': 'track_symptoms',
    });
    database = AppDatabase.memory();
    for (final user in [userA, userB]) {
      await database
          .into(database.localDailyLogs)
          .insert(
            LocalDailyLogsCompanion.insert(
              userId: user,
              logDate: '2026-11-30',
              notes: Value('private-$user'),
              dailyImpact: const Value('some'),
            ),
          );
      await database
          .into(database.localSymptoms)
          .insert(
            LocalSymptomsCompanion.insert(
              userId: user,
              logDate: '2026-11-30',
              symptomType: 'headache',
            ),
          );
    }
    api = _AccountApi()..offline = true;
    reminders = _Reminders();
    signedOut = [];
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        currentUserIdProvider.overrideWithValue(userA),
        authUserIdProvider.overrideWithValue(userA),
        apiServiceProvider.overrideWithValue(api),
        isOfflineTrackingProvider.overrideWithValue(false),
        notificationServiceProvider.overrideWithValue(reminders),
        signOutForDataRemovalProvider.overrideWithValue(
          (user) async => signedOut.add(user),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  test(
    'exports local records and separately includes optional synced records',
    () async {
      final manager = container.read(accountDataProvider);
      final local = await manager.export(userA, includeAccount: false);
      expect(local, contains('private-$userA'));
      expect(local, isNot(contains('private-$userB')));
      expect(local, contains('headache'));
      expect(local, contains('track_cycle'));
      expect(local, isNot(contains('track_symptoms')));
      expect(jsonDecode(local)['synced_account'], isNull);

      final both = await manager.export(userA, includeAccount: true);
      expect(jsonDecode(both)['synced_account']['daily_logs'], [
        'cloud records',
      ]);
      await expectLater(
        manager.export(userB, includeAccount: false),
        throwsStateError,
      );
    },
  );

  test(
    'device wipe scopes records and keeps an unresolved Care revocation',
    () async {
      await container
          .read(accountDataProvider)
          .remove(userA, deleteAccount: false);
      expect(api.deleteRequests, 0);
      expect(signedOut, [userA]);
      expect(reminders.cancels, 1);
      expect(
        (await database.select(database.localDailyLogs).get()).single.userId,
        userB,
      );
      expect(
        (await database.select(database.localSymptoms).get()).single.userId,
        userB,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('care_consent_v2.$userA'), revocation);
      expect(prefs.containsKey('menomate.onboarding_ctx.goal.$userA'), isFalse);
      expect(prefs.containsKey('menomate.onboarding_ctx.goal.$userB'), isTrue);
    },
  );

  test(
    'cloud failure keeps local records and session until acknowledgement',
    () async {
      final manager = container.read(accountDataProvider);
      api.failDelete = true;
      await expectLater(
        manager.remove(userA, deleteAccount: true),
        throwsA(isA<NetworkUnavailable>()),
      );
      expect(
        await database.select(database.localDailyLogs).get(),
        hasLength(2),
      );
      expect(signedOut, isEmpty);
      expect(reminders.cancels, 0);

      api.failDelete = false;
      await manager.remove(userA, deleteAccount: true);
      expect(api.deleteRequests, 2);
      expect(signedOut, [userA]);
      expect(
        (await database.select(database.localDailyLogs).get()).single.userId,
        userB,
      );
      expect(
        (await SharedPreferences.getInstance()).containsKey(
          'care_consent_v2.$userA',
        ),
        isFalse,
      );
    },
  );

  test('an interrupted local cleanup is completed on next launch', () async {
    reminders.failCancel = true;
    await expectLater(
      container.read(accountDataProvider).remove(userA, deleteAccount: true),
      throwsStateError,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('menomate.pending_device_cleanup'), isTrue);
    final client = SupabaseClient('https://synthetic.supabase.co', 'synthetic');
    addTearDown(client.dispose);
    reminders.failCancel = false;
    await resumeDeviceDataCleanup(
      database,
      client,
      cancelReminders: reminders.cancelAll,
    );
    expect(api.deleteRequests, 1);
    expect(prefs.containsKey('menomate.pending_device_cleanup'), isFalse);
    expect(
      (await database.select(database.localDailyLogs).get()).single.userId,
      userB,
    );
  });

  testWidgets('account deletion stays disabled until DELETE is entered', (
    tester,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: PrivacyDataScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final action = find.text('Delete account');
    await tester.scrollUntilVisible(action, 250);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(TextButton, 'Delete permanently');
    expect(tester.widget<TextButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(confirm).onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.deleteRequests, 0);
  });
}
