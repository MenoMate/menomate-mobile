import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../content/local_insights_engine.dart';
import '../data/app_database.dart' show OfflineAdoptionCounts, toIsoDate;
import '../data/sync_policy.dart';
import '../models/care.dart';
import '../models/cycle.dart';
import '../models/daily_log.dart';
import '../models/summary.dart';
import '../services/api_service.dart';
import 'auth_provider.dart';
import 'care_consent_provider.dart';
import 'care_session_provider.dart';
import 'data_providers.dart';
import 'health_providers.dart';
import 'offline_mode_provider.dart';
import 'onboarding_status_provider.dart';
import 'profile_provider.dart';
import 'reproductive_providers.dart';

/// Local-first cycle providers. Names and granularity are unchanged from
/// the network-only implementation; only the value type is now [DataState]
/// so UI can distinguish fresh / cached / pending / unavailable / conflict
/// instead of conflating network failure with no-data.
/// True while serving local-only tracking rows. Read once per provider
/// evaluation so auth and offline paths stay explicit at every call site.
bool _isOffline(Ref ref) => ref.watch(isOfflineTrackingProvider);

final currentCycleProvider = FutureProvider<DataState<CurrentCycleResponse?>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const NoData();
  final repo = ref.watch(cycleRepositoryProvider);
  if (_isOffline(ref)) return repo.loadCurrentLocal(userId);
  return repo.loadCurrent(userId);
});

final historySummaryProvider =
    FutureProvider<DataState<HistorySummaryResponse>>((ref) async {
      final userId = ref.watch(currentUserIdProvider);
      if (userId == null) {
        return const Unavailable('Signed out.');
      }
      final repo = ref.watch(cycleRepositoryProvider);
      if (_isOffline(ref)) return repo.loadHistoryLocal(userId);
      return repo.loadHistory(userId);
    });

final cycleListProvider = FutureProvider<DataState<List<CycleResponse>>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const Unavailable('Signed out.');
  final repo = ref.watch(cycleRepositoryProvider);
  if (_isOffline(ref)) return repo.loadCyclesLocal(userId);
  return repo.loadCycles(userId);
});

/// Local symptom-pattern counts: logged days per symptom type. Pure local
/// aggregate (no network), so offline tracking and signed-in mode share it.
final symptomFrequencyProvider = FutureProvider<Map<String, int>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const {};
  return ref.watch(dailyLogRepositoryProvider).symptomCounts(userId);
});

final careServerInsightsProvider =
    FutureProvider<({List<CareInsight> items, bool serverUnavailable})>((
      ref,
    ) async {
      if (ref.watch(isOfflineTrackingProvider)) {
        return (items: const <CareInsight>[], serverUnavailable: false);
      }
      final userId = ref.watch(currentUserIdProvider);
      if (userId == null) {
        return (items: const <CareInsight>[], serverUnavailable: false);
      }
      try {
        final items = await ref.watch(apiServiceProvider).fetchCareInsights();
        return (items: items, serverUnavailable: false);
      } catch (_) {
        return (items: const <CareInsight>[], serverUnavailable: true);
      }
    });

/// Bounded local entries for calendar filters and underlying observations.
final localLogsInRangeProvider = FutureProvider.autoDispose
    .family<List<DailyLogResponse>, ({String start, String end})>((
      ref,
      range,
    ) async {
      final userId = ref.watch(currentUserIdProvider);
      if (userId == null) return const [];
      final offline = _isOffline(ref);
      final repo = ref.watch(dailyLogRepositoryProvider);
      return offline
          ? repo.loadLocalLogsInRange(
              userId,
              start: range.start,
              end: range.end,
            )
          : repo.refreshLogsInRange(userId, start: range.start, end: range.end);
    });

/// Offline-capable local pattern summary derived from Drift cycles & logs.
final localPatternSummaryProvider = FutureProvider<LocalPatternSummary?>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final offline = _isOffline(ref);
  final cyclesFuture = ref.watch(cycleListProvider.future);
  final repo = ref.watch(dailyLogRepositoryProvider);
  final cycles = await cyclesFuture.then(
    (state) => state.dataOrNull,
    onError: (Object _, StackTrace _) => null,
  );
  final today = DateTime.now();
  final logs = offline
      ? await repo.loadRecentLocalLogs(userId, days: 90)
      : await repo.refreshRecentLogs(userId, days: 90);
  final todayIso = toIsoDate(today);
  final hasOlderLogs =
      !logs.any((log) => log.logDate.compareTo(todayIso) <= 0) &&
      await repo.hasLocalLogsOnOrBefore(userId, todayIso);
  return computeLocalPatterns(
    cycles: cycles ?? const <CycleResponse>[],
    logs: logs,
    today: today,
    windowDays: 90,
    hasOlderLogs: hasOlderLogs,
  );
});

/// Offline-created tracking rows waiting for an explicit, consented move
/// into the signed-in account. Null when there is nothing to offer (no
/// session, nothing stored, or already declined for this account).
/// Health rows (conditions, medications, singleton context) ride the same
/// offer; the counts keep the confirmation honest about what will move.
final offlineAdoptionProvider = FutureProvider<OfflineAdoptionCounts?>((
  ref,
) async {
  final authId = ref.watch(authUserIdProvider);
  final notifier = ref.watch(offlineModeProvider.notifier);
  final db = ref.watch(appDatabaseProvider);
  if (authId == null) return null;
  if (await notifier.isAdoptionDeclined(authId)) return null;
  final counts = await db.offlineAdoptableCounts();
  final hasCore =
      counts.cycles > 0 ||
      counts.logs > 0 ||
      counts.conditions > 0 ||
      counts.medications > 0 ||
      counts.healthContext;
  if (!hasCore) {
    final repro = await db.reproductiveAdoptableCounts();
    if (repro.observations == 0 && !repro.pregnancy && !repro.aging) {
      return null;
    }
  }
  return counts;
});

/// Moves consented offline rows into the signed-in account and pushes them
/// through the normal per-row sync/conflict machinery. Never called
/// without the user explicitly asking (Settings offer card). Health rows
/// move under the same consent; the account profile stays authoritative.
Future<OfflineAdoptionCounts> adoptOfflineDataIntoAccount(WidgetRef ref) async {
  final authId = ref.read(authUserIdProvider);
  if (authId == null) {
    throw StateError('Cannot adopt offline data without a signed-in account.');
  }
  final counts = await ref.read(appDatabaseProvider).adoptOfflineData(authId);
  try {
    await ref.read(cycleRepositoryProvider).syncPending(authId);
    await ref.read(dailyLogRepositoryProvider).syncPending(authId);
    await ref.read(healthContextRepositoryProvider).syncPending(authId);
    await ref.read(reproductiveRepositoryProvider).syncPending(authId);
  } catch (_) {
    // Best-effort push; pending rows retry on the next sync pass.
  }
  refreshAllAppData(ref);
  ref.invalidate(offlineAdoptionProvider);
  return counts;
}

void refreshAllAppData(WidgetRef ref) {
  ref.invalidate(currentCycleProvider);
  ref.invalidate(historySummaryProvider);
  ref.invalidate(cycleListProvider);
  ref.invalidate(symptomFrequencyProvider);
  ref.invalidate(localPatternSummaryProvider);
  ref.invalidate(localLogsInRangeProvider);
  ref.invalidate(careServerInsightsProvider);
  ref.invalidate(profileProvider);
  ref.invalidate(healthContextProvider);
  ref.invalidate(conditionsProvider);
  ref.invalidate(medicationsProvider);
  refreshReproductiveData(ref);
}

/// Invalidates all app data and waits for the core cycle/profile loads to
/// settle so pull-to-refresh spinners stay visible until reload completes.
Future<void> refreshAndAwaitAppData(WidgetRef ref) async {
  refreshAllAppData(ref);
  await Future.wait<void>([
    ref.read(currentCycleProvider.future).then((_) {}, onError: (_) {}),
    ref.read(cycleListProvider.future).then((_) {}, onError: (_) {}),
    ref.read(historySummaryProvider.future).then((_) {}, onError: (_) {}),
    ref.read(profileProvider.future).then((_) {}, onError: (_) {}),
  ]);
}

/// Same invalidation set for non-widget provider contexts.
void refreshProviders(Ref ref) {
  ref.invalidate(currentCycleProvider);
  ref.invalidate(historySummaryProvider);
  ref.invalidate(cycleListProvider);
  ref.invalidate(symptomFrequencyProvider);
  ref.invalidate(localPatternSummaryProvider);
  ref.invalidate(localLogsInRangeProvider);
  ref.invalidate(careServerInsightsProvider);
  ref.invalidate(profileProvider);
  ref.invalidate(healthContextProvider);
  ref.invalidate(conditionsProvider);
  ref.invalidate(medicationsProvider);
  refreshReproductiveProviders(ref);
}

Future<void>? _trackingSync;

Future<void> finishTrackingSync() async => await _trackingSync;

/// Runs one sync pass over all three repositories, then refreshes UI.
/// Triggered on reconnect and on app start. Not a background engine:
/// single pass per trigger, oldest-first inside each repository.
Future<void> syncAllPending(Ref ref) async {
  if (!ref.mounted || ref.read(accountDataResetProvider)) return;
  // Local-only tracking rows never sync without explicit adoption.
  final userId = ref.read(authUserIdProvider);
  if (userId == null) return;

  // A reconnect can arrive during an older tracking sync. The consent
  // notifier orders its own requests and must still see this retry.
  unawaited(ref.read(careConsentProvider.notifier).syncFromServer());
  if (_trackingSync != null) return;
  final sync = _syncTrackingRecords(ref, userId);
  _trackingSync = sync;
  try {
    await sync;
  } finally {
    _trackingSync = null;
  }
}

Future<void> _syncTrackingRecords(Ref ref, String userId) async {
  try {
    final cycleRepo = ref.read(cycleRepositoryProvider);
    final logRepo = ref.read(dailyLogRepositoryProvider);
    final profileRepo = ref.read(profileRepositoryProvider);
    final healthRepo = ref.read(healthContextRepositoryProvider);
    final reproductiveRepo = ref.read(reproductiveRepositoryProvider);
    // Device timezone first: any change is staged as pending here and
    // flushed by profileRepo.syncPending below, in the same pass.
    await profileRepo.refreshDeviceTimezone(userId);
    await cycleRepo.syncPending(userId);
    await logRepo.syncPending(userId);
    await logRepo.refreshRecentLogs(userId, days: 90);
    await profileRepo.syncPending(userId);
    // Health context rides the same auth-gated pass. It only ever pushes
    // user-provided values; it never reads predictions and never triggers
    // a prediction refresh.
    await healthRepo.syncPending(userId);
    // Phase 5 reproductive rows ride the same pass: observations plus the
    // pregnancy/aging singletons. Estimates are read-only (no push path).
    // Like health context, this never reads predictions and never triggers
    // a prediction refresh.
    await reproductiveRepo.syncPending(userId);
    refreshProviders(ref);
  } catch (_) {
    // Sync is best-effort; local data remains usable. Errors surface
    // through DataState on the next provider load.
  }
}

final connectivityChangesProvider = Provider<Stream<List<ConnectivityResult>>>(
  (ref) => Connectivity().onConnectivityChanged,
);

/// Observes connectivity (hint only — API outcome stays authoritative) and
/// runs [syncAllPending] on reconnect and once at startup.
final connectivitySyncProvider = Provider<void>((ref) {
  Future.microtask(() => syncAllPending(ref));
  ref.listen<String?>(authUserIdProvider, (prev, next) {
    if (prev == null && next != null) {
      syncAllPending(ref);
    }
  });
  final sub = ref.watch(connectivityChangesProvider).listen((results) {
    if (results.any((r) => r != ConnectivityResult.none)) {
      syncAllPending(ref);
    }
  });
  ref.onDispose(() => sub.cancel());
});

/// Signs out and wipes every user-scoped local row + cached prediction so
/// the next user on this device can never see previous local data.
Future<void> signOutAndClearLocalData(WidgetRef ref) async {
  try {
    await ref.read(appDatabaseProvider).clearAllUserData();
  } catch (_) {
    // Wipe is best-effort; sign-out still proceeds.
  }
  // Active Care session is in-memory only, but must still be dropped so
  // the next user never inherits conversation context.
  try {
    ref.invalidate(careSessionProvider);
  } catch (_) {
    // Provider may be uninitialized in some scopes; sign-out proceeds.
  }
  // A wiped device returns to the undecided path choice, never to a stale
  // offline session whose rows no longer exist.
  try {
    await ref.read(offlineModeProvider.notifier).disable();
  } catch (_) {
    // Flag persistence is best-effort; sign-out still proceeds.
  }
  // Wipe local onboarding completion flag so the next user is not auto-onboarded.
  try {
    await ref.read(onboardingStatusProvider.notifier).clear();
  } catch (_) {
    // Flag reset is best-effort; sign-out proceeds.
  }
  await Supabase.instance.client.auth.signOut();
  refreshAllAppData(ref);
}
