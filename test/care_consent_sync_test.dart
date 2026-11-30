import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/providers/care_consent_provider.dart';
import 'package:menomate_mobile/providers/care_session_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'offline_fake_api.dart';

const _granted = CareConsentStatus(
  consentGranted: true,
  allowedCategories: ['cycles'],
);

class _ConsentApi extends FakeApiService {
  CareConsentStatus server = _granted;
  final fetched = Completer<void>();
  final grantStarted = Completer<void>();
  Completer<void>? holdFetch;
  Completer<void>? holdGrant;
  final updates = <bool>[];

  @override
  Future<CareConsentStatus> fetchCareConsent() async {
    final snapshot = server;
    if (!fetched.isCompleted) fetched.complete();
    await holdFetch?.future;
    if (offline) throw const NetworkUnavailable();
    return snapshot;
  }

  @override
  Future<CareConsentStatus> updateCareConsent({
    required bool consentGranted,
    required List<String> allowedCategories,
    String consentVersion = 'v1',
  }) async {
    if (offline) throw const NetworkUnavailable();
    updates.add(consentGranted);
    if (consentGranted && holdGrant != null) {
      grantStarted.complete();
      await holdGrant!.future;
    }
    return server = CareConsentStatus(
      consentGranted: consentGranted,
      allowedCategories: allowedCategories,
    );
  }
}

ProviderContainer _container(_ConsentApi api) => ProviderContainer(
  overrides: [
    authUserIdProvider.overrideWithValue('test-account'),
    apiServiceProvider.overrideWithValue(api),
  ],
);

void _expectRevocationPending(ProviderContainer container) {
  final local = container.read(careConsentProvider);
  expect(local.consentGranted, isFalse);
  expect(local.syncPending, isTrue);
  final payload = buildCareRequest(
    text: 'Can you help?',
    intent: 'wellness_help',
    priorTurns: const [],
    consentGranted: local.consentGranted,
  ).toJson();
  expect(payload['consent_granted'], isFalse);
  expect(payload['allowed_categories'], isEmpty);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'offline revocation survives restart and retries until acknowledged',
    () async {
      final api = _ConsentApi();
      final first = _container(api);
      final initial = first.read(careConsentProvider.notifier);
      await api.fetched.future;
      await initial.syncFromServer();
      expect(first.read(careConsentProvider).consentGranted, isTrue);

      api.offline = true;
      await initial.revokeConsent();
      await initial.syncFromServer();
      _expectRevocationPending(first);
      first.dispose();

      final restarted = _container(api);
      addTearDown(restarted.dispose);
      final local = restarted.read(careConsentProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      await local.syncFromServer();
      _expectRevocationPending(restarted);
      expect(api.server.consentGranted, isTrue);

      api.offline = false;
      await local.syncFromServer();
      expect(api.server.consentGranted, isFalse);
      expect(restarted.read(careConsentProvider).syncPending, isFalse);
    },
  );

  test(
    'an older GET result cannot restore permission after revocation',
    () async {
      final api = _ConsentApi()..holdFetch = Completer<void>();
      final container = _container(api);
      addTearDown(container.dispose);
      final notifier = container.read(careConsentProvider.notifier);
      await api.fetched.future;

      await notifier.revokeConsent();
      _expectRevocationPending(container);
      api.holdFetch!.complete();
      await notifier.syncFromServer();
      expect(container.read(careConsentProvider).consentGranted, isFalse);
      expect(api.server.consentGranted, isFalse);
    },
  );

  test('revocation is sent after an older in-flight grant', () async {
    final api = _ConsentApi()
      ..server = const CareConsentStatus()
      ..holdGrant = Completer<void>();
    final container = _container(api);
    addTearDown(container.dispose);
    final notifier = container.read(careConsentProvider.notifier);
    await api.fetched.future;
    await notifier.syncFromServer();
    await notifier.allowAll();
    await api.grantStarted.future;

    await notifier.revokeConsent();
    _expectRevocationPending(container);
    api.holdGrant!.complete();
    await notifier.syncFromServer();
    expect(api.updates, [true, false]);
    expect(api.server.consentGranted, isFalse);
    expect(container.read(careConsentProvider).syncPending, isFalse);
  });
}
