import 'package:drift/drift.dart';

import '../../core/device_timezone.dart';
import '../../models/profile.dart';
import '../../services/api_service.dart';
import '../app_database.dart';
import '../sync_policy.dart';

/// Offline-capable profile/preferences. Reads serve the local row first;
/// writes apply locally (pending) immediately and PATCH remotely when
/// reachable. Explicit nulls in the payload are preserved end-to-end,
/// matching the backend's clear semantics.
class ProfileRepository {
  final AppDatabase db;
  final ApiService api;
  final _writes = <String, Future<DataState<Profile?>>>{};

  ProfileRepository(this.db, this.api);

  Future<LocalProfile?> _localRow(String userId) {
    return (db.select(
      db.localProfiles,
    )..where((t) => t.userId.equals(userId))).getSingleOrNull();
  }

  Profile _assemble(LocalProfile row) {
    return Profile(
      userId: row.userId,
      name: row.name,
      usualCycleDays: row.usualCycleDays,
      usualPeriodDays: row.usualPeriodDays,
      theme: row.theme,
      units: row.units,
      timezone: row.timezone,
      birthYear: row.birthYear,
      birthMonth: row.birthMonth,
    );
  }

  Future<void> _store(Profile profile, SyncState state) {
    return db
        .into(db.localProfiles)
        .insertOnConflictUpdate(
          LocalProfilesCompanion.insert(
            userId: profile.userId,
            name: Value(profile.name),
            usualCycleDays: Value(profile.usualCycleDays),
            usualPeriodDays: Value(profile.usualPeriodDays),
            theme: Value(profile.theme),
            units: Value(profile.units),
            timezone: Value(profile.timezone),
            birthYear: Value(profile.birthYear),
            birthMonth: Value(profile.birthMonth),
            syncState: Value(state),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  DataState<Profile?> _state(
    LocalProfile? row, {
    bool cached = false,
    String? message,
  }) {
    if (row == null) {
      return message == null ? const NoData() : Unavailable(message);
    }
    final profile = _assemble(row);
    return switch (row.syncState) {
      SyncState.pending => PendingSync(profile),
      SyncState.conflict => ConflictState(
        profile,
        message ?? 'Profile needs review.',
      ),
      SyncState.synced =>
        cached ? Cached(profile, row.updatedAt) : Fresh(profile),
    };
  }

  Future<DataState<Profile?>> loadProfile(String userId) async {
    final before = await _localRow(userId);
    if (before != null && before.syncState != SyncState.synced) {
      return _state(before);
    }
    try {
      final remote = await api.fetchProfile();
      return await db.transaction(() async {
        final current = await _localRow(userId);
        if (current != before) return _state(current);
        // Preserve the named profile if a transient empty response arrives.
        if ((current?.name?.trim().isNotEmpty ?? false) &&
            !(remote.name?.trim().isNotEmpty ?? false)) {
          return _state(current, cached: true);
        }
        await _store(remote, SyncState.synced);
        return Fresh(remote);
      });
    } on ApiError catch (error) {
      final current = await _localRow(userId);
      if (error is AuthFailure && current == null) rethrow;
      return _state(current, cached: true, message: error.message);
    }
  }

  Future<DataState<Profile?>> loadProfileLocal(String userId) async =>
      _state(await _localRow(userId));

  /// Applies [payload] locally first. Explicit nulls clear the field.
  Future<DataState<Profile>> saveProfile(
    String userId,
    Map<String, dynamic> payload, {
    bool localOnly = false,
  }) async {
    final (merged, expected, patch) = await db.transaction(() async {
      final local = await _localRow(userId);
      final merged = _applyPayload(
        userId,
        local == null ? null : _assemble(local),
        payload,
      );
      await _store(merged, SyncState.pending);
      return (
        merged,
        await _localRow(userId),
        local == null || local.syncState == SyncState.synced ? payload : null,
      );
    });
    if (localOnly) return PendingSync(merged);
    final result = await _push(userId, expected: expected, patch: patch);
    return switch (result) {
      Fresh(data: final profile?) => Fresh(profile),
      PendingSync(data: final profile?) => PendingSync(profile),
      ConflictState(data: final profile?, message: final message) =>
        ConflictState(profile, message),
      _ => const Unavailable('This profile is no longer available.'),
    };
  }

  /// Persists a successfully completed onboarding profile as the canonical
  /// local row (synced — the server just acknowledged it). No second cache:
  /// this is the same row [loadProfile]/[saveProfile] read and write, so the
  /// profile survives restart and offline use immediately after onboarding.
  Future<void> storeOnboardedProfile(Profile profile) {
    return _store(profile, SyncState.synced);
  }

  Profile _applyPayload(
    String userId,
    Profile? base,
    Map<String, dynamic> payload,
  ) {
    dynamic pick(String key, dynamic current) =>
        payload.containsKey(key) ? payload[key] : current;
    int? asInt(dynamic v) => v is int ? v : (v is num ? v.toInt() : null);
    return Profile(
      userId: userId,
      name: pick('name', base?.name) as String?,
      usualCycleDays: asInt(pick('usual_cycle_days', base?.usualCycleDays)),
      usualPeriodDays: asInt(pick('usual_period_days', base?.usualPeriodDays)),
      theme: pick('theme', base?.theme) as String?,
      units: pick('units', base?.units) as String?,
      timezone: pick('timezone', base?.timezone) as String?,
      birthYear: asInt(pick('birth_year', base?.birthYear)),
      birthMonth: asInt(pick('birth_month', base?.birthMonth)),
    );
  }

  /// Ensures the server profile carries the current device IANA timezone.
  ///
  /// Compares the device zone against the local row; when they differ (or
  /// the row is missing the zone), stores the device value locally as
  /// pending — the existing [syncPending] machinery PATCHes it upstream,
  /// so this works offline and survives travel. Unknown device zone is a
  /// silent no-op (keeps the stored value; retried next session). Never
  /// throws: timezone sync must never break profile loading or syncing.
  Future<void> refreshDeviceTimezone(String userId) async {
    try {
      final deviceTz = await deviceTimeZoneId();
      if (deviceTz == null || deviceTz.isEmpty) return;
      final timezonePatch = <String, dynamic>{'timezone': deviceTz};
      final local = await db.transaction(() async {
        final row = await _localRow(userId);
        if (row == null ||
            row.timezone == deviceTz ||
            row.syncState == SyncState.conflict) {
          return row;
        }
        await _store(
          _applyPayload(userId, _assemble(row), timezonePatch),
          SyncState.pending,
        );
        return row;
      });
      if (local == null) {
        // A timezone-only patch cannot clear fields on a fresh device.
        await _push(userId, patch: timezonePatch);
      } else if (local.timezone != deviceTz &&
          local.syncState != SyncState.conflict) {
        await syncPending(userId);
      }
    } catch (_) {
      // Best-effort only.
    }
  }

  Future<void> syncPending(String userId) async {
    try {
      await _push(userId);
    } on AuthFailure {
      // Keep the local edit pending until a valid session is available.
    }
  }

  Future<DataState<Profile?>> _push(
    String userId, {
    LocalProfile? expected,
    Map<String, dynamic>? patch,
  }) async {
    final previous = _writes[userId];
    final operation = _pushAfter(previous, userId, expected, patch);
    _writes[userId] = operation;
    try {
      return await operation;
    } finally {
      if (identical(_writes[userId], operation)) _writes.remove(userId);
    }
  }

  Future<DataState<Profile?>> _pushAfter(
    Future<DataState<Profile?>>? previous,
    String userId,
    LocalProfile? expected,
    Map<String, dynamic>? patch,
  ) async {
    if (previous != null) {
      try {
        await previous;
      } on AuthFailure {
        // The next attempt may use a refreshed session.
      }
    }
    final before = await _localRow(userId);
    final Map<String, dynamic> payload;
    if (before == expected && patch != null) {
      payload = patch;
    } else if (before != null && before.syncState == SyncState.pending) {
      final view = _assemble(before);
      payload = {
        'name': view.name,
        'usual_cycle_days': view.usualCycleDays,
        'usual_period_days': view.usualPeriodDays,
        'theme': view.theme,
        'units': view.units,
        'birth_year': view.birthYear,
        'birth_month': view.birthMonth,
        if (view.timezone != null) 'timezone': view.timezone,
      };
    } else {
      return _state(before);
    }
    try {
      final remote = await api.patchProfile(payload);
      return await db.transaction(() async {
        final current = await _localRow(userId);
        if (current != before) return _state(current);
        await _store(remote, SyncState.synced);
        return Fresh(remote);
      });
    } on AuthFailure {
      rethrow;
    } on ApiError catch (error) {
      return db.transaction(() async {
        final current = await _localRow(userId);
        if (current == before &&
            current != null &&
            classifySyncError(error) == SyncOutcome.conflict) {
          await _store(_assemble(current), SyncState.conflict);
          return _state(await _localRow(userId), message: error.message);
        }
        return _state(current, message: error.message);
      });
    }
  }
}
