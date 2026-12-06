import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_client.dart';
import '../data/app_database.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import 'auth_provider.dart';
import 'care_consent_provider.dart';
import 'care_session_provider.dart';
import 'cycle_provider.dart';
import 'data_providers.dart';
import 'notification_provider.dart';
import 'offline_mode_provider.dart';
import 'onboarding_status_provider.dart';

/// JSON archive plus the two intentionally separate removal operations.
final accountDataProvider = Provider<AccountDataManager>(
  AccountDataManager.new,
);

final signOutForDataRemovalProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return (userId) async {
    final auth = ref.read(supabaseClientProvider).auth;
    if (auth.currentSession == null) return;
    if (auth.currentUser?.id != userId) throw StateError('Account changed.');
    await _signOutLocally(auth);
  };
});

Future<void> _signOutLocally(GoTrueClient auth) async {
  try {
    await auth
        .signOut(scope: SignOutScope.local)
        .timeout(const Duration(seconds: 12));
  } catch (_) {
    // GoTrue clears the local session before the remote logout request.
    if (auth.currentSession != null) rethrow;
  }
}

const _cleanupKey = 'menomate.pending_device_cleanup';

const _trackingPreferencePrefixes = [
  'menomate.adoption_declined.',
  'menomate.age_range.',
  'menomate.intro_dismissed.',
  'menomate.onboarding_completed.',
  'menomate.onboarding_ctx.',
  'menomate.personalization.',
  'daily_insight_rotation.',
];

Iterable<String> _trackingPreferences(SharedPreferences prefs, String userId) =>
    prefs.getKeys().where(
      (key) =>
          key.endsWith('.$userId') &&
          _trackingPreferencePrefixes.any(key.startsWith),
    );

Future<void> _clearTrackingStorage(
  AppDatabase db,
  SharedPreferences prefs,
  String userId,
) async {
  await db.clearTrackingRecords(userId);
  for (final key in _trackingPreferences(prefs, userId).toList()) {
    if (!await prefs.remove(key)) {
      throw StateError('A tracking preference could not be removed.');
    }
  }
}

/// Finish an acknowledged removal interrupted by a crash or app exit.
Future<void> resumeDeviceDataCleanup(
  AppDatabase db,
  SupabaseClient client, {
  Future<void> Function()? cancelReminders,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final pending = prefs.getStringList(_cleanupKey);
  if (pending == null) return;
  if (pending case [final userId, final mode]) {
    await _clearTrackingStorage(db, prefs, userId);
    await CareConsentNotifier.deleteStoredCareChoices(
      prefs,
      userId,
      accountDeleted: mode == 'account',
    );
    if (userId == kOfflineUserId) {
      if (!await prefs.remove(offlineModePreferenceKey)) {
        throw StateError('Could not reset offline tracking.');
      }
    } else if (client.auth.currentUser?.id == userId) {
      await _signOutLocally(client.auth);
    }
    await (cancelReminders ?? NotificationService().cancelAll)();
  }
  if (!await prefs.remove(_cleanupKey)) {
    throw StateError('Could not finish removing device data.');
  }
}

class AccountDataManager {
  AccountDataManager(this._ref);

  final Ref _ref;

  void _checkOwner(String userId) {
    if (_ref.read(currentUserIdProvider) != userId) {
      throw StateError('Tracking account changed.');
    }
  }

  Future<String> export(String userId, {required bool includeAccount}) async {
    _checkOwner(userId);
    final db = _ref.read(appDatabaseProvider);
    final prefs = await SharedPreferences.getInstance();
    final local = await db.exportTrackingRecords(userId);
    _checkOwner(userId);
    Map<String, dynamic>? account;
    if (includeAccount) {
      if (_ref.read(authUserIdProvider) != userId) {
        throw StateError('Sign in to export synced records.');
      }
      account = await _ref.read(apiServiceProvider).fetchAccountExport();
      _checkOwner(userId);
    }
    final careKey = 'care_consent_v2.$userId';
    return const JsonEncoder.withIndent('  ').convert({
      'format_version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'tracking_id': userId,
      'on_device': {
        'records': local,
        'tracking_preferences': {
          for (final key in _trackingPreferences(prefs, userId))
            key: prefs.get(key),
          if (prefs.containsKey(careKey))
            'cached_care_consent': prefs.getString(careKey),
        },
      },
      if (account != null) 'synced_account': account['records'],
    });
  }

  Future<void> remove(String userId, {required bool deleteAccount}) async {
    _checkOwner(userId);
    if (_ref.read(accountDataResetProvider)) {
      throw StateError('Removal already running.');
    }
    final reset = _ref.read(accountDataResetProvider.notifier);
    reset.setActive(true);
    try {
      final db = _ref.read(appDatabaseProvider);
      final prefs = await SharedPreferences.getInstance();
      final signedIn = _ref.read(authUserIdProvider) == userId;
      final care = _ref.read(careConsentProvider.notifier);
      final offlineMode = _ref.read(offlineModeProvider.notifier);
      final reminders = _ref.read(notificationServiceProvider);
      await finishTrackingSync();
      _checkOwner(userId);

      if (deleteAccount) {
        if (!signedIn) {
          throw StateError('Sign in to delete the synced account.');
        }
        // Only proceed to the local wipe after the server confirms removal.
        await _ref.read(apiServiceProvider).deleteAccount();
      }
      final recorded = await prefs.setStringList(_cleanupKey, [
        userId,
        if (deleteAccount) 'account' else 'device',
      ]);
      if (!recorded) throw StateError('Could not start removing device data.');
      _ref.invalidate(dioProvider);
      _ref.invalidate(careSessionProvider);
      await _clearTrackingStorage(db, prefs, userId);
      _ref.invalidate(onboardingStatusProvider);
      await care.discardCachedChoices(userId, accountDeleted: deleteAccount);
      await offlineMode.disable();
      if (signedIn) await _ref.read(signOutForDataRemovalProvider)(userId);
      await reminders.cancelAll();
      if (!await prefs.remove(_cleanupKey)) {
        throw StateError('Could not finish removing device data.');
      }
      refreshProviders(_ref);
    } finally {
      reset.setActive(false);
      _ref.invalidate(careConsentProvider);
    }
  }
}
