import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../models/daily_log.dart';
import '../../services/api_service.dart';
import '../app_database.dart';
import '../sync_policy.dart';

/// Offline-capable daily logs + symptoms. Natural key (user_id, log_date)
/// matches the backend full-day upsert contract, so repeated offline edits
/// to the same date converge to exactly one server record holding the
/// latest local state. Symptom rows are replaced wholesale with the parent.
class DailyLogRepository {
  final AppDatabase db;
  final ApiService api;
  final _pushes = <(String, String), Future<DataState<DailyLogResponse?>>>{};

  DailyLogRepository(this.db, this.api);

  Future<LocalDailyLog?> _localRow(String userId, String isoDate) {
    return (db.select(db.localDailyLogs)
          ..where((t) => t.userId.equals(userId) & t.logDate.equals(isoDate)))
        .getSingleOrNull();
  }

  Future<List<LocalSymptom>> _localSymptoms(String userId, String isoDate) {
    return (db.select(
      db.localSymptoms,
    )..where((t) => t.userId.equals(userId) & t.logDate.equals(isoDate))).get();
  }

  /// Checks for saved logs without loading the rows and their symptoms.
  Future<bool> hasLocalLogsOnOrBefore(String userId, String date) async {
    final row =
        await (db.select(db.localDailyLogs)
              ..where(
                (t) =>
                    t.userId.equals(userId) &
                    t.logDate.isSmallerOrEqualValue(date),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// Reads all local daily logs within [days] back from today (inclusive),
  /// assembled with their symptom children. Pure local Drift read for
  /// offline-first Insights & pattern charts.
  Future<List<DailyLogResponse>> loadRecentLocalLogs(
    String userId, {
    int days = 90,
  }) async {
    final now = DateTime.now();
    final cutoff = toIsoDate(
      DateTime(now.year, now.month, now.day - (days - 1)),
    );
    return loadLocalLogsInRange(userId, start: cutoff);
  }

  /// Pulls remote daily logs within [days] back from today (inclusive) and
  /// returns the updated local snapshot, preserving pending/conflicted edits.
  Future<List<DailyLogResponse>> refreshRecentLogs(
    String userId, {
    int days = 90,
  }) {
    final now = DateTime.now();
    final cutoff = toIsoDate(
      DateTime(now.year, now.month, now.day - (days - 1)),
    );
    return refreshLogsInRange(userId, start: cutoff);
  }

  /// Pulls remote daily logs within the inclusive [start]..[end] range and
  /// caches them locally without overwriting pending or conflicted local edits.
  /// Falls back to local Drift rows if the remote request fails.
  Future<List<DailyLogResponse>> refreshLogsInRange(
    String userId, {
    required String start,
    String? end,
  }) async {
    try {
      final remoteLogs = await api.fetchDailyLogs(
        startDate: start,
        endDate: end,
      );
      if (remoteLogs.isNotEmpty) {
        await db.transaction(() async {
          for (final remote in remoteLogs) {
            final current = await _snapshot(userId, remote.logDate);
            if (current.$1 != null &&
                current.$1!.syncState != SyncState.synced) {
              continue;
            }
            await _storeFromResponse(userId, remote, SyncState.synced);
          }
        });
      }
    } on ApiError catch (error) {
      if (error is AuthFailure) rethrow;
      debugPrint('DailyLogRepository.refreshLogsInRange offline/error: $error');
    } catch (error) {
      debugPrint('DailyLogRepository.refreshLogsInRange error: $error');
    }
    return loadLocalLogsInRange(userId, start: start, end: end);
  }

  /// Account-scoped local snapshot, including pending edits, with inclusive
  /// date bounds. Reads parent and symptom rows in the same transaction.
  Future<List<DailyLogResponse>> loadLocalLogsInRange(
    String userId, {
    required String start,
    String? end,
  }) => db.transaction(() async {
    final rows =
        await (db.select(db.localDailyLogs)
              ..where(
                (t) =>
                    t.userId.equals(userId) &
                    t.logDate.isBiggerOrEqualValue(start) &
                    (end == null
                        ? const Constant(true)
                        : t.logDate.isSmallerOrEqualValue(end)),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.logDate)]))
            .get();
    if (rows.isEmpty) return const <DailyLogResponse>[];
    final symptoms =
        await (db.select(db.localSymptoms)..where(
              (t) =>
                  t.userId.equals(userId) &
                  t.logDate.isBiggerOrEqualValue(start) &
                  (end == null
                      ? const Constant(true)
                      : t.logDate.isSmallerOrEqualValue(end)),
            ))
            .get();
    final byDate = <String, List<LocalSymptom>>{};
    for (final symptom in symptoms) {
      byDate.putIfAbsent(symptom.logDate, () => []).add(symptom);
    }
    return [
      for (final row in rows) _assemble(row, byDate[row.logDate] ?? const []),
    ];
  });

  DailyLogResponse _assemble(LocalDailyLog row, List<LocalSymptom> symptoms) {
    return DailyLogResponse(
      id: row.id,
      userId: row.userId,
      logDate: row.logDate,
      pain: row.pain,
      dailyImpact: DailyImpact.fromStored(row.dailyImpact),
      mood: parseMoods(row.mood),
      discharge: row.discharge,
      flow: row.flow,
      notes: row.notes,
      symptoms: [
        for (final s in symptoms)
          SymptomItem(symptomType: s.symptomType, severity: s.severity),
      ],
    );
  }

  Future<void> _storeLocal(
    String userId,
    DailyLogCreate payload,
    SyncState state,
  ) async {
    final isoDate = payload.logDate ?? todayIso();
    await db.transaction(() async {
      final existing = await _localRow(userId, isoDate);
      // Mood is stored encoded (JSON array string); decode tolerates
      // legacy bare-string rows.
      final encodedMood = encodeMoods(payload.mood);
      if (existing == null) {
        await db
            .into(db.localDailyLogs)
            .insert(
              LocalDailyLogsCompanion.insert(
                userId: userId,
                logDate: isoDate,
                pain: Value(payload.pain),
                dailyImpact: Value(payload.dailyImpact?.name),
                mood: Value(encodedMood),
                flow: Value(payload.flow),
                discharge: Value(payload.discharge),
                notes: Value(payload.notes),
                syncState: Value(state),
              ),
            );
      } else {
        await (db.update(db.localDailyLogs)..where(
              (t) => t.userId.equals(userId) & t.logDate.equals(isoDate),
            ))
            .write(
              LocalDailyLogsCompanion(
                pain: Value(payload.pain),
                dailyImpact: Value(payload.dailyImpact?.name),
                mood: Value(encodedMood),
                flow: Value(payload.flow),
                discharge: Value(payload.discharge),
                notes: Value(payload.notes),
                syncState: Value(state),
                updatedAt: Value(DateTime.now()),
              ),
            );
      }
      await (db.delete(db.localSymptoms)
            ..where((t) => t.userId.equals(userId) & t.logDate.equals(isoDate)))
          .go();
      for (final s in payload.symptoms) {
        await db
            .into(db.localSymptoms)
            .insert(
              LocalSymptomsCompanion.insert(
                userId: userId,
                logDate: isoDate,
                symptomType: s.symptomType,
                severity: Value(s.severity),
              ),
            );
      }
    });
  }

  Future<void> _markState(String userId, String isoDate, SyncState state) {
    return (db.update(
      db.localDailyLogs,
    )..where((t) => t.userId.equals(userId) & t.logDate.equals(isoDate))).write(
      LocalDailyLogsCompanion(
        syncState: Value(state),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<(LocalDailyLog?, List<LocalSymptom>)> _snapshot(
    String userId,
    String isoDate,
  ) async {
    final row = await _localRow(userId, isoDate);
    return (
      row,
      row == null
          ? const <LocalSymptom>[]
          : await _localSymptoms(userId, isoDate),
    );
  }

  bool _sameSnapshot(
    (LocalDailyLog?, List<LocalSymptom>) before,
    (LocalDailyLog?, List<LocalSymptom>) after,
  ) => before.$1 == after.$1 && listEquals(before.$2, after.$2);

  DataState<DailyLogResponse?> _state(
    (LocalDailyLog?, List<LocalSymptom>) snapshot, {
    bool cached = false,
    String? message,
  }) {
    final (row, symptoms) = snapshot;
    if (row == null) {
      return message == null ? const NoData() : Unavailable(message);
    }
    final log = _assemble(row, symptoms);
    return switch (row.syncState) {
      SyncState.pending => PendingSync(log),
      SyncState.conflict => ConflictState(
        log,
        message ?? 'This entry needs review.',
      ),
      SyncState.synced => cached ? Cached(log, row.updatedAt) : Fresh(log),
    };
  }

  /// Refreshes only when the local snapshot has stayed synced and unchanged.
  Future<DataState<DailyLogResponse?>> loadLog(
    String userId,
    String isoDate,
  ) async {
    final before = await db.transaction(() => _snapshot(userId, isoDate));
    if (before.$1 != null && before.$1!.syncState != SyncState.synced) {
      return _state(before);
    }
    try {
      final remote = await api.fetchDailyLog(isoDate);
      return await db.transaction(() async {
        final current = await _snapshot(userId, isoDate);
        if (!_sameSnapshot(before, current) || remote == null) {
          return _state(current, cached: remote == null);
        }
        await _storeFromResponse(userId, remote, SyncState.synced);
        return Fresh(remote);
      });
    } on ApiError catch (error) {
      final current = await db.transaction(() => _snapshot(userId, isoDate));
      if (error is AuthFailure && current.$1 == null) rethrow;
      return _state(current, cached: true, message: error.message);
    }
  }

  Future<void> _storeFromResponse(
    String userId,
    DailyLogResponse remote,
    SyncState state,
  ) async {
    await _storeLocal(
      userId,
      DailyLogCreate(
        logDate: remote.logDate,
        pain: remote.pain,
        dailyImpact: remote.dailyImpact,
        mood: remote.mood,
        discharge: remote.discharge,
        flow: remote.flow,
        symptoms: remote.symptoms,
        notes: remote.notes,
      ),
      state,
    );
  }

  /// Local-only read for offline tracking: serves the local row without
  /// any network attempt. Missing row is [NoData], never an error.
  Future<DataState<DailyLogResponse?>> loadLogLocal(
    String userId,
    String isoDate,
  ) async {
    return db.transaction(() async => _state(await _snapshot(userId, isoDate)));
  }

  /// Local-first save: persists locally (pending) before any network
  /// attempt, so the entry survives offline + restart. On 2xx the row is
  /// marked synced; on conflict only this date is flagged.
  Future<DataState<DailyLogResponse>> saveLog(
    String userId,
    DailyLogCreate payload, {
    bool localOnly = false,
  }) async {
    final isoDate = payload.logDate ?? todayIso();
    await _storeLocal(userId, payload, SyncState.pending);
    final result = localOnly
        ? await loadLogLocal(userId, isoDate)
        : await _push(userId, isoDate);
    return switch (result) {
      Fresh(data: final log?) => Fresh(log),
      PendingSync(data: final log?) => PendingSync(log),
      ConflictState(data: final log?, message: final message) => ConflictState(
        log,
        message,
      ),
      _ => const Unavailable('This entry is no longer available.'),
    };
  }

  Future<DataState<DailyLogResponse?>> _push(
    String userId,
    String isoDate,
  ) async {
    final key = (userId, isoDate);
    final previous = _pushes[key];
    final operation = _pushAfter(previous, userId, isoDate);
    _pushes[key] = operation;
    try {
      return await operation;
    } finally {
      if (identical(_pushes[key], operation)) _pushes.remove(key);
    }
  }

  Future<DataState<DailyLogResponse?>> _pushAfter(
    Future<DataState<DailyLogResponse?>>? previous,
    String userId,
    String isoDate,
  ) async {
    if (previous != null) {
      try {
        await previous;
      } on AuthFailure {
        // The next attempt may use a refreshed session.
      }
    }
    final before = await db.transaction(() => _snapshot(userId, isoDate));
    final row = before.$1;
    if (row == null || row.syncState != SyncState.pending) {
      return _state(before);
    }

    final log = _assemble(row, before.$2);
    DailyLogResponse? remote;
    ApiError? failure;
    try {
      remote = await api.upsertDailyLog(
        DailyLogCreate(
          logDate: isoDate,
          pain: log.pain,
          dailyImpact: log.dailyImpact,
          mood: log.mood,
          discharge: log.discharge,
          flow: log.flow,
          symptoms: log.symptoms,
          notes: log.notes,
        ),
      );
    } on AuthFailure {
      rethrow;
    } on ApiError catch (error) {
      failure = error;
    }

    return db.transaction(() async {
      final current = await _snapshot(userId, isoDate);
      if (!_sameSnapshot(before, current)) return _state(current);
      if (remote != null) {
        // Older servers may accept the log without persisting the new field.
        // Keep the local edit queued until the server echoes the impact.
        if (remote.dailyImpact != log.dailyImpact) return PendingSync(log);
        await _storeFromResponse(userId, remote, SyncState.synced);
        return Fresh(remote);
      }
      if (failure != null &&
          classifySyncError(failure) == SyncOutcome.conflict) {
        final message = failure.message;
        await _markState(userId, isoDate, SyncState.conflict);
        return ConflictState(log, message);
      }
      return PendingSync(log);
    });
  }

  /// Local symptom-pattern counts: number of logged days per symptom type.
  /// Pure local aggregate (no network), so it serves offline tracking and
  /// signed-in mode identically. Row presence counts: a severity of 0 means
  /// "present, unrated" (see the symptom logger), not absent.
  Future<Map<String, int>> symptomCounts(String userId) async {
    final symptomType = db.localSymptoms.symptomType;
    final days = db.localSymptoms.id.count();
    final rows =
        await (db.selectOnly(db.localSymptoms)
              ..addColumns([symptomType, days])
              ..where(db.localSymptoms.userId.equals(userId))
              ..groupBy([symptomType]))
            .get();
    return {
      for (final row in rows)
        if (row.read(symptomType) != null)
          row.read(symptomType)!: row.read(days) ?? 0,
    };
  }

  /// Pushes pending dates oldest-first. Upsert-by-date is idempotent, so
  /// repeats converge. Continues past conflicts; stops on network/5xx/auth.
  Future<void> syncPending(String userId) async {
    final pending =
        await (db.select(db.localDailyLogs)
              ..where(
                (t) =>
                    t.userId.equals(userId) &
                    t.syncState.equals(SyncState.pending.index),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.logDate)]))
            .get();
    for (final row in pending) {
      try {
        final result = await _push(userId, row.logDate);
        if (result is PendingSync) return;
      } on AuthFailure {
        return;
      }
    }
  }
}
