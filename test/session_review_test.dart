import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/models/therapy.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/providers/auth_provider.dart';
import 'package:menomate_mobile/providers/wearable_config_provider.dart';
import 'package:menomate_mobile/screens/device_screen.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:menomate_mobile/services/ble_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeSessionBleService extends BleService {
  final _reviewsController =
      StreamController<List<WearableSessionRecord>>.broadcast();
  List<WearableSessionRecord> reviews;
  int dismissCalls = 0;

  _FakeSessionBleService(this.reviews);

  Stream<BleConnectionStatus> get statusStream => const Stream.empty();

  @override
  Stream<List<DiscoveredWearable>> get discoveredDevicesStream =>
      const Stream.empty();

  @override
  Stream<String?> get errorStream => const Stream.empty();

  @override
  Stream<bool> get isBusyStream => const Stream.empty();

  @override
  Stream<WearableDeviceStatus> get deviceStatusStream => const Stream.empty();

  @override
  Stream<List<WearableSessionRecord>> get sessionReviewStream =>
      _reviewsController.stream;

  @override
  void dismissSessionReview(WearableSessionRecord record) {
    dismissCalls++;
    reviews = reviews.where((r) => r != record).toList();
    _reviewsController.add(reviews);
  }
}

class _RecordedSave {
  final Map<String, Object?> json;
  _RecordedSave(this.json);
}

class _FakeSessionApi extends ApiService {
  _FakeSessionApi() : super(Dio());

  final List<_RecordedSave> saves = [];
  Completer<void>? pendingSave;
  bool failNextSave = false;
  final List<TherapySessionResponse> history = [];

  @override
  Future<void> saveWearableSession(
    WearableSessionRecord session, {
    bool? helped,
    int? painBefore,
    int? painAfter,
  }) async {
    saves.add(
      _RecordedSave(
        session.toJson(
          helped: helped,
          painBefore: painBefore,
          painAfter: painAfter,
        ),
      ),
    );
    if (pendingSave != null) {
      await pendingSave!.future;
    }
    if (failNextSave) {
      throw Exception('network error');
    }
    history.insert(
      0,
      TherapySessionResponse(
        id: history.length + 1,
        userId: 'user-a',
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        mode: 'custom',
        targetTemperatureC: session.status.heat?.target?.toDouble(),
        vibrationIntensity: session.status.pattern == null
            ? 0
            : const [75, 85, 95][session.status.level - 1],
        vibrationMode: session.status.pattern == null ? 'off' : 'wave',
        painBefore: painBefore,
        painAfter: painAfter,
        noticedImprovement: helped,
        createdAt: session.endedAt,
      ),
    );
  }

  @override
  Future<List<TherapySessionResponse>> getTherapyHistory() async =>
      List.of(history);
}

WearableSessionRecord _sampleSession({bool withSettings = true}) {
  return WearableSessionRecord(
    startedAt: DateTime.utc(2026, 12, 16, 10, 0),
    endedAt: DateTime.utc(2026, 12, 16, 10, 4),
    interrupted: false,
    status: MotorBenchStatus(
      version: 3,
      connected: true,
      motorReady: true,
      motorOutputOn: false,
      pattern: withSettings ? MotorBenchPattern.wave : null,
      level: withSettings ? 2 : 1,
      duty: withSettings ? 85 : 0,
      estimatedTemperature: withSettings ? 38 : 25,
      faultFlags: 0,
      heat: withSettings
          ? const HeatBenchStatus(
              cutoffVerified: true,
              calibrated: true,
              armed: true,
              outputOn: false,
              selection: HeatBenchSelection.medium,
              target: 38,
            )
          : null,
    ),
  );
}

Widget _buildScreen({
  required _FakeSessionBleService ble,
  required _FakeSessionApi api,
  required bool signedIn,
}) {
  SharedPreferences.setMockInitialValues({});
  final fakeUser = User(
    id: 'user-a',
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-12-01T00:00:00Z',
  );
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(
        (ref) => Stream.value(signedIn ? fakeUser : null),
      ),
      apiServiceProvider.overrideWithValue(api),
      bleServiceProvider.overrideWithValue(ble),
      wearableConfigProvider.overrideWith(WearableConfigNotifier.new),
      bleConnectionStatusProvider.overrideWith(
        (ref) => Stream.value(BleConnectionStatus.disconnected),
      ),
      discoveredWearablesProvider.overrideWith((ref) => Stream.value(const [])),
      bleErrorProvider.overrideWith((ref) => Stream.value(null)),
      bleIsBusyProvider.overrideWith((ref) => Stream.value(false)),
      wearableStatusProvider.overrideWith(
        (ref) => Stream.value(const WearableDeviceStatus()),
      ),
      wearableSessionReviewProvider.overrideWith(
        (ref) => Stream<List<WearableSessionRecord>>.multi((controller) {
          controller.add(ble.reviews);
          final sub = ble.sessionReviewStream.listen(controller.add);
          ref.onDispose(sub.cancel);
        }),
      ),
    ],
    child: MaterialApp(
      theme: MenoMateTheme.sakuraTheme,
      home: const DeviceScreen(),
    ),
  );
}

void main() {
  test(
    'WearableSessionRecord.toJson encodes Yes, No, omitted, and pain 0 vs null',
    () {
      final s = _sampleSession();
      final yes = s.toJson(helped: true, painBefore: 0, painAfter: null);
      expect(yes['noticed_improvement'], true);
      expect(yes['pain_before'], 0);
      expect(yes.containsKey('pain_after'), isFalse);

      final no = s.toJson(helped: false);
      expect(no['noticed_improvement'], false);
      expect(no.containsKey('pain_before'), isFalse);

      final omitted = s.toJson(helped: null);
      expect(omitted.containsKey('noticed_improvement'), isFalse);
    },
  );

  testWidgets(
    'replaces legacy buttons, selects feedback without submitting, and saves once',
    (tester) async {
      final ble = _FakeSessionBleService([_sampleSession()]);
      final api = _FakeSessionApi()..pendingSave = Completer<void>();

      await tester.pumpWidget(_buildScreen(ble: ble, api: api, signedIn: true));
      await tester.pumpAndSettle();

      expect(find.text('Yes, save'), findsNothing);
      expect(find.text('No, save'), findsNothing);
      expect(find.text('Save without feedback'), findsNothing);
      expect(find.text('Heat + vibration session'), findsOneWidget);
      expect(find.textContaining('4 min'), findsOneWidget);
      expect(find.text('Heat 38 °C · Wave vibration, Level 2'), findsOneWidget);
      expect(find.text('Did it help?'), findsOneWidget);
      expect(find.text('Save session'), findsOneWidget);
      expect(find.text('Discard session'), findsOneWidget);

      // Selecting Yes does not submit.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Yes'));
      await tester.pumpAndSettle();
      expect(api.saves, isEmpty);

      // Tapping Save session submits once and disables repeat taps while in flight.
      await tester.ensureVisible(find.text('Save session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save session'));
      await tester.pump();
      expect(api.saves, hasLength(1));
      expect(api.saves.single.json['noticed_improvement'], true);
      expect(find.text('Session saved'), findsNothing);

      await tester.ensureVisible(find.text('Discard session'));
      await tester.tap(find.text('Discard session'));
      await tester.pump();
      expect(ble.dismissCalls, 0);

      api.pendingSave!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Session saved'), findsOneWidget);
      expect(ble.dismissCalls, 1);
      expect(find.text('Heat + vibration session'), findsOneWidget);
      expect(find.textContaining('4 min'), findsOneWidget);
      expect(find.text('Heat 38 °C · Wave vibration, Level 2'), findsOneWidget);
      expect(find.text('Helped'), findsOneWidget);
    },
  );

  testWidgets(
    'keeps review and selections intact when save fails, and Discard creates no record',
    (tester) async {
      final ble = _FakeSessionBleService([_sampleSession(withSettings: false)]);
      final api = _FakeSessionApi()..failNextSave = true;

      await tester.pumpWidget(_buildScreen(ble: ble, api: api, signedIn: true));
      await tester.pumpAndSettle();

      expect(find.text('Wearable session'), findsOneWidget);
      expect(find.textContaining('4 min'), findsOneWidget);
      expect(find.text('Settings unavailable'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'No'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save session'));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not save session. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Session saved'), findsNothing);
      expect(ble.dismissCalls, 0);
      // ChoiceChip 'No' remains selected.
      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'No'),
      );
      expect(chip.selected, isTrue);

      await tester.tap(find.text('Discard session'));
      await tester.pumpAndSettle();
      expect(ble.dismissCalls, 1);
      expect(api.saves, hasLength(1)); // No extra save on discard.
    },
  );

  testWidgets('explains sign-in is required when signed out', (tester) async {
    final ble = _FakeSessionBleService([_sampleSession()]);
    final api = _FakeSessionApi();

    await tester.pumpWidget(_buildScreen(ble: ble, api: api, signedIn: false));
    await tester.pumpAndSettle();

    expect(
      find.text('Sign in to save this session to your account.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Save session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save session'));
    await tester.pumpAndSettle();

    expect(
      find.text('Signing in is required to save this session to your account.'),
      findsOneWidget,
    );
    expect(api.saves, isEmpty);
    expect(ble.dismissCalls, 0);
  });
}
