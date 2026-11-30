import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/daily_log_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/daily_log.dart';

import 'offline_fake_api.dart';

const _userA = 'user-a';

class _DelayedLogApi extends FakeApiService {
  final readStarted = Completer<void>();
  final releaseRead = Completer<void>();
  bool delayRead = false;
  bool rejectWrite = false;
  final writeStarted = Completer<void>();
  final releaseWrite = Completer<void>();
  bool delayWrite = false;

  @override
  Future<DailyLogResponse?> fetchDailyLog(String dateString) async {
    final snapshot = await super.fetchDailyLog(dateString);
    if (delayRead) {
      readStarted.complete();
      await releaseRead.future;
    }
    return snapshot;
  }

  @override
  Future<DailyLogResponse> upsertDailyLog(DailyLogCreate payload) async {
    if (delayWrite) {
      delayWrite = false;
      writeStarted.complete();
      await releaseWrite.future;
    }
    if (rejectWrite) throw const Conflict('Server rejected this edit.');
    return super.upsertDailyLog(payload);
  }
}

void main() {
  test(
    'opening an edited log preserves pending and conflicted values',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final api = _DelayedLogApi();
      final repo = DailyLogRepository(db, api);
      const day = '2026-08-10';
      await repo.saveLog(_userA, DailyLogCreate(logDate: day, pain: 2));
      api.offline = true;
      await repo.saveLog(_userA, DailyLogCreate(logDate: day, pain: 7));
      await repo.syncPending(_userA);
      api.offline = false;
      final pending = await repo.loadLog(_userA, day);
      expect(pending, isA<PendingSync>());
      expect(pending.dataOrNull!.pain, 7);

      api.rejectWrite = true;
      await repo.syncPending(_userA);
      final conflict = await repo.loadLog(_userA, day);
      expect(conflict, isA<ConflictState>());
      expect(conflict.dataOrNull!.pain, 7);
      api.rejectWrite = false;
      await repo.syncPending(_userA);
      expect(api.serverLogs[day]!.pain, 2);

      final resolved = await repo.saveLog(
        _userA,
        DailyLogCreate(logDate: day, pain: 8),
      );
      expect(resolved, isA<Fresh>());
      expect(api.serverLogs[day]!.pain, 8);
    },
  );

  test('a late log read preserves an edit made during the request', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final api = _DelayedLogApi();
    final repo = DailyLogRepository(db, api);
    const day = '2026-08-10';
    await repo.saveLog(_userA, DailyLogCreate(logDate: day, pain: 2));
    api.delayRead = true;
    final read = repo.loadLog(_userA, day);
    await api.readStarted.future;
    await repo.saveLog(
      _userA,
      DailyLogCreate(logDate: day, pain: 9),
      localOnly: true,
    );
    api.releaseRead.complete();
    final result = await read;
    expect(result, isA<PendingSync>());
    expect(result.dataOrNull!.pain, 9);
    await repo.syncPending(_userA);
    expect(api.serverLogs[day]!.pain, 9);
  });

  test('reconnect cannot acknowledge an edit newer than its upload', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final api = _DelayedLogApi()..delayWrite = true;
    final repo = DailyLogRepository(db, api);
    const day = '2026-08-10';
    await repo.saveLog(
      _userA,
      DailyLogCreate(logDate: day, pain: 2),
      localOnly: true,
    );
    final syncing = repo.syncPending(_userA);
    await api.writeStarted.future;
    await repo.saveLog(
      _userA,
      DailyLogCreate(logDate: day, pain: 9),
      localOnly: true,
    );
    api.releaseWrite.complete();
    await syncing;
    final result = await repo.loadLog(_userA, day);
    expect(result, isA<PendingSync>());
    expect(result.dataOrNull!.pain, 9);
    await repo.syncPending(_userA);
    expect(api.serverLogs[day]!.pain, 9);
  });
}
