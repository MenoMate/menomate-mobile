import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data_providers.dart';
import '../services/api_service.dart';

class CarePrivacyCategories {
  static const String cycles = 'cycles';
  static const String dailyLogs = 'daily_logs';
  static const String deviceHistory = 'device_history';
  static const String memories = 'memories';

  static const List<String> all = [cycles, dailyLogs, deviceHistory, memories];
}

@immutable
class CareConsentState {
  final bool consentGranted;
  final bool promptDismissed;
  final bool syncPending;
  final Set<String> allowedCategories;

  const CareConsentState({
    this.consentGranted = false,
    this.promptDismissed = false,
    this.syncPending = false,
    this.allowedCategories = const {},
  });

  CareConsentState copyWith({
    bool? consentGranted,
    bool? promptDismissed,
    bool? syncPending,
    Set<String>? allowedCategories,
  }) {
    return CareConsentState(
      consentGranted: consentGranted ?? this.consentGranted,
      promptDismissed: promptDismissed ?? this.promptDismissed,
      syncPending: syncPending ?? this.syncPending,
      allowedCategories: allowedCategories ?? this.allowedCategories,
    );
  }
}

class CareConsentNotifier extends Notifier<CareConsentState> {
  String? _userId;
  int _revision = 0;
  bool _loaded = false;
  Future<void> _localWrites = Future.value();
  Future<void> _remoteSync = Future.value();

  @override
  CareConsentState build() {
    final userId = ref.watch(authUserIdProvider);
    _userId = userId;
    _loaded = false;
    final revision = ++_revision;
    if (userId != null) {
      Future.microtask(() => _restore(userId, revision));
    }
    return const CareConsentState();
  }

  String _key(String userId) => 'care_consent_v2.$userId';

  bool _isCurrent(String userId, int revision) =>
      ref.mounted && _userId == userId && _revision == revision;

  Future<void> _restore(String userId, int revision) async {
    try {
      await _localWrites;
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_key(userId));
      if (!_isCurrent(userId, revision)) return;
      if (stored != null) {
        final data = jsonDecode(stored) as Map<String, dynamic>;
        final granted = data['granted'] == true;
        state = CareConsentState(
          consentGranted: granted,
          promptDismissed: data['dismissed'] == true,
          syncPending: data['pending'] == true,
          allowedCategories: granted
              ? Set<String>.from(data['categories'] as List)
              : const {},
        );
      }
    } catch (error) {
      debugPrint('Failed to restore Care consent: $error');
    }
    if (!_isCurrent(userId, revision)) return;
    _loaded = true;
    await syncFromServer();
  }

  Future<void> _persist(String userId, CareConsentState snapshot) {
    final write = _localWrites.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(
        _key(userId),
        jsonEncode({
          'granted': snapshot.consentGranted,
          'dismissed': snapshot.promptDismissed,
          'pending': snapshot.syncPending,
          'categories': snapshot.allowedCategories.toList(),
        }),
      );
      if (!saved) throw StateError('Care consent could not be saved locally.');
    });
    _localWrites = write.catchError((Object error) {
      debugPrint('Failed to save Care consent: $error');
    });
    return write;
  }

  /// Orders writes for the same installation. A queued revocation always
  /// follows any in-flight grant, even if the user has already dismissed UI.
  Future<void> syncFromServer() {
    final userId = _userId;
    if (userId == null) return Future.value();
    final sync = _remoteSync.then((_) => _sync(userId));
    _remoteSync = sync;
    return sync;
  }

  Future<void> _sync(String userId) async {
    try {
      await _localWrites;
      if (!ref.mounted || _userId != userId || !_loaded) return;
      final revision = _revision;
      final snapshot = state;
      final api = ref.read(apiServiceProvider);
      final remote = snapshot.syncPending
          ? await api.updateCareConsent(
              consentGranted: snapshot.consentGranted,
              allowedCategories: snapshot.allowedCategories.toList(),
            )
          : await api.fetchCareConsent();
      if (!_isCurrent(userId, revision)) return;
      final categories = remote.allowedCategories.toSet();
      if (snapshot.syncPending &&
          (remote.consentGranted != snapshot.consentGranted ||
              !setEquals(categories, snapshot.allowedCategories))) {
        return;
      }
      final confirmed = CareConsentState(
        consentGranted: remote.consentGranted,
        promptDismissed: snapshot.promptDismissed || remote.consentGranted,
        allowedCategories: remote.consentGranted ? categories : const {},
      );
      await _persist(userId, confirmed);
      if (_isCurrent(userId, revision)) state = confirmed;
    } catch (_) {
      // Keep the locally persisted intent until the server confirms it.
    }
  }

  Future<void> setConsentAndCategories({
    required bool consentGranted,
    required Set<String> categories,
  }) async {
    final userId = _userId;
    if (userId == null) return;
    final next = CareConsentState(
      consentGranted: consentGranted,
      promptDismissed: true,
      syncPending: true,
      allowedCategories: consentGranted
          ? Set.unmodifiable(categories)
          : const {},
    );
    ++_revision;
    _loaded = true;
    state = next;
    try {
      await _persist(userId, next);
    } finally {
      if (ref.mounted && _userId == userId) unawaited(syncFromServer());
    }
  }

  Future<void> allowAll() => setConsentAndCategories(
    consentGranted: true,
    categories: CarePrivacyCategories.all.toSet(),
  );

  Future<void> grantConsent() => setConsentAndCategories(
    consentGranted: true,
    categories: state.allowedCategories,
  );

  Future<void> revokeConsent() =>
      setConsentAndCategories(consentGranted: false, categories: const {});

  Future<void> dismissPromptWithoutConsent() => revokeConsent();

  Future<void> toggleCategory(String category, bool enabled) async {
    final categories = Set<String>.from(state.allowedCategories);
    if (enabled) {
      categories.add(category);
    } else {
      categories.remove(category);
    }
    await setConsentAndCategories(
      consentGranted: state.consentGranted,
      categories: categories,
    );
  }
}

final careConsentProvider =
    NotifierProvider<CareConsentNotifier, CareConsentState>(
      CareConsentNotifier.new,
    );
