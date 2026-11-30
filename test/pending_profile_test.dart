import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/repositories/profile_repository.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/profile.dart';

import 'offline_fake_api.dart';

class _DelayedProfileApi extends FakeApiService {
  final readStarted = Completer<void>();
  final releaseRead = Completer<void>();
  bool delayRead = false;
  bool rejectWrite = false;

  @override
  Future<Profile> fetchProfile() async {
    final snapshot = await super.fetchProfile();
    if (delayRead) {
      readStarted.complete();
      await releaseRead.future;
    }
    return snapshot;
  }

  @override
  Future<Profile> patchProfile(Map<String, dynamic> payload) async {
    if (rejectWrite) throw const Conflict('Review this profile edit.');
    return super.patchProfile(payload);
  }
}

void main() {
  test('refresh preserves pending and conflicted profile edits', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final api = _DelayedProfileApi();
    final repo = ProfileRepository(db, api);
    const user = 'user-a';
    await repo.loadProfile(user);
    api.offline = true;
    await repo.saveProfile(user, {'name': 'Local'});
    await repo.syncPending(user);
    api.offline = false;

    final pending = await repo.loadProfile(user);
    expect(pending, isA<PendingSync>());
    expect(pending.dataOrNull!.name, 'Local');

    api.rejectWrite = true;
    await repo.syncPending(user);
    final conflict = await repo.loadProfile(user);
    expect(conflict, isA<ConflictState>());
    expect(conflict.dataOrNull!.name, 'Local');
    api.rejectWrite = false;
    await repo.syncPending(user);
    expect(api.serverProfile.name, 'Test User');

    final resolved = await repo.saveProfile(user, {'theme': 'dark'});
    expect(resolved, isA<Fresh>());
    expect(api.serverProfile.name, 'Local');
    expect(api.serverProfile.theme, 'dark');

    await api.patchProfile({'name': 'Cloud'});
    final refreshed = await repo.loadProfile(user);
    expect(refreshed, isA<Fresh>());
    expect(refreshed.dataOrNull!.name, 'Cloud');
  });

  test(
    'a stale profile GET cannot replace an edit made during the request',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final api = _DelayedProfileApi();
      final repo = ProfileRepository(db, api);
      const user = 'user-a';
      await repo.loadProfile(user);
      api.delayRead = true;
      final read = repo.loadProfile(user);
      await api.readStarted.future;
      await repo.saveProfile(user, {'name': 'Local'}, localOnly: true);
      api.releaseRead.complete();

      final pending = await read;
      expect(pending, isA<PendingSync>());
      expect(pending.dataOrNull!.name, 'Local');
      await repo.syncPending(user);
      expect(api.serverProfile.name, 'Local');
    },
  );
}
