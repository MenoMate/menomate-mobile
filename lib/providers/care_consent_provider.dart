import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';
import '../services/api_service.dart';

class CarePrivacyCategories {
  static const String cycles = 'cycles';
  static const String dailyLogs = 'daily_logs';
  static const String deviceHistory = 'device_history';
  static const String memories = 'memories';

  static const List<String> all = [
    cycles,
    dailyLogs,
    deviceHistory,
    memories,
  ];
}

@immutable
class CareConsentState {
  final bool consentGranted;
  final bool promptDismissed;
  final Set<String> allowedCategories;

  const CareConsentState({
    this.consentGranted = false,
    this.promptDismissed = false,
    this.allowedCategories = const {},
  });

  CareConsentState copyWith({
    bool? consentGranted,
    bool? promptDismissed,
    Set<String>? allowedCategories,
  }) {
    return CareConsentState(
      consentGranted: consentGranted ?? this.consentGranted,
      promptDismissed: promptDismissed ?? this.promptDismissed,
      allowedCategories: allowedCategories ?? this.allowedCategories,
    );
  }
}

class CareConsentNotifier extends Notifier<CareConsentState> {
  static const _kConsentGranted = 'care_consent_granted';
  static const _kPromptDismissed = 'care_consent_prompt_dismissed';
  static const _kAllowedCategories = 'care_allowed_categories';

  bool _loaded = false;

  @override
  CareConsentState build() {
    if (!_loaded) {
      _loaded = true;
      Future.microtask(_loadAndSync);
    }
    return const CareConsentState();
  }

  Future<void> _loadAndSync() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final granted = prefs.getBool(_kConsentGranted) ?? false;
      final dismissed = prefs.getBool(_kPromptDismissed) ?? false;
      final cats = prefs.getStringList(_kAllowedCategories);
      state = CareConsentState(
        consentGranted: granted,
        promptDismissed: dismissed,
        allowedCategories: cats != null ? cats.toSet() : const <String>{},
      );
      await syncFromServer();
    } catch (e) {
      debugPrint('Failed to load Care consent state: $e');
    }
  }

  Future<void> syncFromServer() async {
    try {
      if (ref.read(isOfflineTrackingProvider)) return;
      final userId = ref.read(currentUserIdProvider);
      if (userId == null) return;
      final remote = await ref.read(apiServiceProvider).fetchCareConsent();
      final next = CareConsentState(
        consentGranted: remote.consentGranted,
        promptDismissed: state.promptDismissed || remote.consentGranted,
        allowedCategories: remote.allowedCategories.toSet(),
      );
      await _persistLocal(next);
    } catch (_) {
      // Offline or unreachable — keep local state without failing.
    }
  }

  Future<void> _persistLocal(CareConsentState next) async {
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kConsentGranted, next.consentGranted);
    await prefs.setBool(_kPromptDismissed, next.promptDismissed);
    await prefs.setStringList(
      _kAllowedCategories,
      next.allowedCategories.toList(),
    );
  }

  Future<void> _persistAndPush(CareConsentState next) async {
    await _persistLocal(next);
    try {
      if (ref.read(isOfflineTrackingProvider)) return;
      final userId = ref.read(currentUserIdProvider);
      if (userId == null) return;
      await ref.read(apiServiceProvider).updateCareConsent(
            consentGranted: next.consentGranted,
            allowedCategories: next.consentGranted
                ? next.allowedCategories.toList()
                : const [],
          );
    } catch (e) {
      debugPrint('Failed to sync Care consent to server: $e');
    }
  }

  Future<void> setConsentAndCategories({
    required bool consentGranted,
    required Set<String> categories,
  }) =>
      _persistAndPush(
        state.copyWith(
          consentGranted: consentGranted,
          promptDismissed: true,
          allowedCategories: consentGranted ? Set.from(categories) : const {},
        ),
      );

  Future<void> allowAll() => setConsentAndCategories(
        consentGranted: true,
        categories: CarePrivacyCategories.all.toSet(),
      );

  Future<void> grantConsent() => setConsentAndCategories(
        consentGranted: true,
        categories: state.allowedCategories,
      );

  Future<void> revokeConsent() => setConsentAndCategories(
        consentGranted: false,
        categories: const {},
      );

  Future<void> dismissPromptWithoutConsent() => _persistLocal(
        state.copyWith(
          consentGranted: false,
          promptDismissed: true,
        ),
      );

  Future<void> toggleCategory(String category, bool enabled) async {
    final next = Set<String>.from(state.allowedCategories);
    if (enabled) {
      next.add(category);
    } else {
      next.remove(category);
    }
    await _persistAndPush(state.copyWith(allowedCategories: next));
  }
}

final careConsentProvider =
    NotifierProvider<CareConsentNotifier, CareConsentState>(
      CareConsentNotifier.new,
    );
