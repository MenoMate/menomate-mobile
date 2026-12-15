import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/models/therapy.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/services/ble_service.dart';
import 'package:menomate_mobile/widgets/wearable_control_panel.dart';

List<int> _v7Packet({
  bool connected = true,
  bool motorOutputOn = false,
  int pattern = 0, // 0=off, 1=steady, 2=wave, 3=pulse, 4=grain
  int level = 1,
  int heatSelection = 0, // 0=off, 1=low, 2=med, 3=high, 5=custom
  int heatTarget = 0,
  bool heatOutputOn = false,
  int faults = 0,
}) {
  final flags =
      (connected ? 1 : 0) | 2 | (motorOutputOn ? 4 : 0) | 8; // valid NTC
  final heatFlags = 1 | 2 | 4 | (heatOutputOn ? 8 : 0);
  return [
    0x4d,
    0x4d,
    7,
    flags,
    pattern,
    level,
    pattern == 0 ? 0 : 75,
    0x74,
    0x0e,
    faults,
    heatFlags,
    heatSelection,
    heatTarget,
  ];
}

void main() {
  group('BleService active timer & confirmed session tracking', () {
    test('heat-only, vibration-only (with pause), combined overlap, and reset', () async {
      var clockNow = DateTime.utc(2026, 12, 16, 4, 17, 0);
      final ble = BleService(clock: () => clockNow);
      addTearDown(ble.dispose);

      final recorded = <List<WearableSessionRecord>>[];
      final sub = ble.sessionReviewStream.listen(recorded.add);
      addTearDown(sub.cancel);

      // 1. Heat 38 °C -> add Steady Level 1 -> stop heat -> stop vibration.
      ble.handleStatusBytesForTest(
        _v7Packet(heatSelection: 5, heatTarget: 38, heatOutputOn: true),
      );
      expect(ble.activeSessionStartedAt, DateTime.utc(2026, 12, 16, 4, 17, 0));

      clockNow = clockNow.add(const Duration(seconds: 30));
      ble.handleStatusBytesForTest(
        _v7Packet(
          heatSelection: 5,
          heatTarget: 38,
          heatOutputOn: true,
          pattern: 1,
          level: 1,
          motorOutputOn: true,
        ),
      );
      // Elapsed timer must keep the original start time.
      expect(ble.activeSessionStartedAt, DateTime.utc(2026, 12, 16, 4, 17, 0));

      // Stop heat while vibration continues.
      clockNow = clockNow.add(const Duration(minutes: 2));
      ble.handleStatusBytesForTest(
        _v7Packet(pattern: 1, level: 1, motorOutputOn: true),
      );
      expect(ble.activeSessionStartedAt, DateTime.utc(2026, 12, 16, 4, 17, 0));

      // Brief pause in pattern (motorOutputOn=false, pattern still active) does NOT end session.
      clockNow = clockNow.add(const Duration(minutes: 1, seconds: 42));
      ble.handleStatusBytesForTest(
        _v7Packet(pattern: 1, level: 1, motorOutputOn: false),
      );
      expect(ble.activeSessionStartedAt, DateTime.utc(2026, 12, 16, 4, 17, 0));

      // Last output stops at +4m12s.
      ble.handleStatusBytesForTest(_v7Packet());
      await Future<void>.delayed(Duration.zero);
      expect(ble.activeSessionStartedAt, isNull);
      final combined = recorded.last.first;
      expect(combined.effectiveHeatTargetC, 38);
      expect(combined.effectivePattern, MotorBenchPattern.steady);
      expect(combined.effectiveLevel, 1);
      expect(
        formatSessionTitle(
          hasHeat: combined.effectiveHeatTargetC != null,
          hasVibration: combined.effectivePattern != null,
        ),
        'Heat + vibration session',
      );
      expect(
        formatSessionElapsed(combined.endedAt.difference(combined.startedAt)),
        '4 min 12 sec',
      );
      expect(
        formatSessionSettings(
          heatTargetC: combined.effectiveHeatTargetC,
          vibrationMode: combined.effectivePattern?.name,
          vibrationLevel: combined.effectiveLevel,
        ),
        'Heat 38 °C · Steady vibration, Level 1',
      );

      // 2. Subsequent Heat-only run (36 °C) must NOT inherit Steady vibration.
      clockNow = clockNow.add(const Duration(minutes: 1));
      ble.handleStatusBytesForTest(
        _v7Packet(heatSelection: 1, heatTarget: 36, heatOutputOn: true),
      );
      clockNow = clockNow.add(const Duration(milliseconds: 500));
      ble.handleStatusBytesForTest(_v7Packet());
      await Future<void>.delayed(Duration.zero);

      // Newest review must be at index 0.
      final heatOnly = recorded.last.first;
      expect(heatOnly.effectiveHeatTargetC, 36);
      expect(heatOnly.effectivePattern, isNull);
      expect(heatOnly.effectiveLevel, isNull);
      expect(
        formatSessionTitle(
          hasHeat: heatOnly.effectiveHeatTargetC != null,
          hasVibration: heatOnly.effectivePattern != null,
        ),
        'Heat session',
      );
      // Genuinely short 500ms run shows '1 sec' rather than '0s'.
      expect(
        formatSessionElapsed(heatOnly.endedAt.difference(heatOnly.startedAt)),
        '1 sec',
      );
      expect(
        formatSessionSettings(
          heatTargetC: heatOnly.effectiveHeatTargetC,
          vibrationMode: heatOnly.effectivePattern?.name,
          vibrationLevel: heatOnly.effectiveLevel,
        ),
        'Heat 36 °C',
      );

      // 3. Vibration-only run (Wave, Level 2).
      clockNow = clockNow.add(const Duration(seconds: 10));
      ble.handleStatusBytesForTest(
        _v7Packet(pattern: 2, level: 2, motorOutputOn: true),
      );
      clockNow = clockNow.add(const Duration(seconds: 18));
      ble.handleStatusBytesForTest(_v7Packet());
      await Future<void>.delayed(Duration.zero);

      final vibOnly = recorded.last.first;
      expect(vibOnly.effectiveHeatTargetC, isNull);
      expect(vibOnly.effectivePattern, MotorBenchPattern.wave);
      expect(vibOnly.effectiveLevel, 2);
      expect(
        formatSessionSettings(
          heatTargetC: vibOnly.effectiveHeatTargetC,
          vibrationMode: vibOnly.effectivePattern?.name,
          vibrationLevel: vibOnly.effectiveLevel,
        ),
        'Wave vibration, Level 2',
      );
    });

    test(
      'formatSessionSettings handles stored continuous and missing settings',
      () {
        expect(
          formatSessionSettings(
            heatTargetC: 38.0,
            vibrationMode: 'continuous',
            vibrationIntensity: 75,
          ),
          'Heat 38 °C · Steady vibration, Level 1',
        );
        expect(
          formatSessionSettings(vibrationMode: 'continuous'),
          'Steady vibration',
        );
        expect(formatSessionSettings(), 'Settings unavailable');
      },
    );
  });

  group('WearableControlPanel active session timer widget', () {
    testWidgets(
      'ticks once per second and derives true elapsed time on return',
      (tester) async {
        final bench = MotorBenchStatus.decode(
          _v7Packet(heatSelection: 5, heatTarget: 38, heatOutputOn: true),
        )!;
        final status = WearableDeviceStatus.fromMotorBench(bench);
        var fakeNow = DateTime.utc(2026, 12, 16, 4, 18, 15);
        final startedAt = DateTime.utc(2026, 12, 16, 4, 17, 0);

        await tester.pumpWidget(
          MaterialApp(
            theme: MenoMateTheme.sakuraTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: WearableControlPanel(
                  isConnected: true,
                  status: status,
                  activeSessionStartedAt: startedAt,
                  clock: () => fakeNow,
                ),
              ),
            ),
          ),
        );

        expect(find.text('Active session'), findsOneWidget);
        expect(find.text('01:15'), findsOneWidget);

        fakeNow = fakeNow.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('01:16'), findsOneWidget);

        fakeNow = fakeNow.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('01:17'), findsOneWidget);
      },
    );
  });
}
