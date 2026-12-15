import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/models/therapy.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/providers/wearable_config_provider.dart';
import 'package:menomate_mobile/screens/device_screen.dart';
import 'package:menomate_mobile/services/ble_service.dart';
import 'package:menomate_mobile/widgets/wearable_control_panel.dart';

class _TestConfig extends WearableConfigNotifier {
  @override
  WearableConfigState build() => const WearableConfigState();
}

class _HeatBenchFake extends BleService {
  final updates = StreamController<WearableDeviceStatus>.broadcast();
  WearableDeviceStatus snapshot = _status(0);
  int heartbeats = 0;

  static WearableDeviceStatus _status(int selection) {
    return WearableDeviceStatus.fromMotorBench(
      MotorBenchStatus.decode([
        0x4d,
        0x4d,
        2,
        11,
        0,
        1,
        0,
        0x74,
        0x0e,
        0,
        5,
        selection,
        selection == 0 ? 0 : 37,
      ])!,
    );
  }

  @override
  WearableDeviceStatus get deviceStatus => snapshot;

  @override
  Stream<WearableDeviceStatus> get deviceStatusStream async* {
    yield snapshot;
    yield* updates.stream;
  }

  @override
  Future<void> startHeatBench(HeatBenchSelection selection) async {
    snapshot = _status(selection.wireValue);
    updates.add(snapshot);
    beginHeatHeartbeat();
  }

  @override
  Future<void> keepHeatBenchAlive() async => heartbeats++;

  void startWithBackgroundService() =>
      beginHeatHeartbeat(backgroundToken: 'test-session');

  @override
  void dispose() {
    updates.close();
    super.dispose();
  }
}

void main() {
  test(
    'saved sessions report confirmed settings and optional pain ratings',
    () {
      final status = MotorBenchStatus.decode([
        0x4d,
        0x4d,
        5,
        11,
        0,
        1,
        0,
        0x74,
        0x0e,
        0,
        15,
        5,
        38,
      ])!;
      final started = DateTime.utc(2026, 12, 15, 12);
      final session = WearableSessionRecord(
        startedAt: started,
        endedAt: started.add(const Duration(minutes: 5)),
        status: status,
        interrupted: false,
      );
      final body = session.toJson(helped: true, painBefore: 6, painAfter: 0);
      expect(body['target_temperature_c'], 38);
      expect(body['noticed_improvement'], true);
      expect(body['pain_before'], 6);
      expect(body['pain_after'], 0);
      expect(session.toJson().containsKey('pain_before'), false);
    },
  );

  testWidgets('revoking the Android session stops screen-off renewals', (
    tester,
  ) async {
    final service = _HeatBenchFake();
    const channel = MethodChannel('menomate/wearable_session');
    final messenger = tester.binding.defaultBinaryMessenger;
    var nativeActive = true;
    var failNextCheck = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'active') {
        if (failNextCheck) {
          failNextCheck = false;
          throw PlatformException(code: 'transient');
        }
        return nativeActive;
      }
      return null;
    });
    addTearDown(() {
      service.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    service.snapshot = _HeatBenchFake._status(4);
    service.startWithBackgroundService();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 550));
    expect(service.heartbeats, 1);
    failNextCheck = true;
    await tester.pump(const Duration(milliseconds: 500));
    expect(service.heartbeats, 2);
    nativeActive = false;
    await tester.pump(const Duration(seconds: 2));
    expect(service.heartbeats, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(service.heartbeats, 2);
  });

  test('matches preset labels to the firmware and bounds custom commands', () {
    expect(HeatBenchSelection.medium.labelForVersion(2), '37 °C');
    expect(HeatBenchSelection.high.labelForVersion(2), '39 °C');
    const presets = {
      HeatBenchSelection.low: (36, 'Low · 36 °C'),
      HeatBenchSelection.medium: (38, 'Mid · 38 °C'),
      HeatBenchSelection.high: (41, 'High · 41 °C'),
    };
    for (final entry in presets.entries) {
      final (target, label) = entry.value;
      expect(entry.key.labelForVersion(3), label);
      expect(MotorBenchStatus.startHeatCommand(entry.key, version: 3), [
        0x4d,
        0x4d,
        3,
        4,
        target,
      ]);
    }
    expect(MotorBenchStatus.startHeatCommand(HeatBenchSelection.high), [
      0x4d,
      0x4d,
      2,
      2,
      3,
    ]);
    expect(MotorBenchStatus.startCustomHeatCommand(35), [0x4d, 0x4d, 3, 4, 35]);
    expect(MotorBenchStatus.startCustomHeatCommand(42), [0x4d, 0x4d, 3, 4, 42]);
    expect(() => MotorBenchStatus.startCustomHeatCommand(34), throwsRangeError);
    expect(() => MotorBenchStatus.startCustomHeatCommand(43), throwsRangeError);
    expect(MotorBenchStatus.heatKeepaliveForVersion(3), [0x4d, 0x4d, 3, 3]);
    final bench = MotorBenchStatus.decode([
      0x4d,
      0x4d,
      3,
      11,
      0,
      1,
      0,
      0x74,
      0x0e,
      0,
      15,
      5,
      42,
    ])!;
    expect(bench.heat?.selection, HeatBenchSelection.custom);
    expect(bench.heat?.target, 42);
  });

  testWidgets('only armed calibrated version 3 exposes the bounded slider', (
    tester,
  ) async {
    int? sentTarget;
    final stops = <String>[];
    Future<void> pump(
      int version,
      int heatFlags, {
      int pattern = 0,
      int heat = 0,
    }) async {
      final bench = MotorBenchStatus.decode([
        0x4d,
        0x4d,
        version,
        11,
        pattern,
        1,
        0,
        0x74,
        0x0e,
        0,
        heatFlags,
        heat,
        heat == 0 ? 0 : 40,
      ])!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WearableControlPanel(
                isConnected: true,
                status: WearableDeviceStatus.fromMotorBench(bench),
                onHeatStart: (_) {},
                onCustomHeatStart: (target) => sentTarget = target,
                onMotorStart: (_, _) {},
                onMotorStop: () => stops.add('both'),
                onStopHeat: () => stops.add('heat'),
                onStopVibration: () => stops.add('vibration'),
              ),
            ),
          ),
        ),
      );
    }

    await pump(2, 7);
    expect(find.text('Custom'), findsNothing);
    await pump(3, 5);
    expect(find.text('Custom'), findsNothing);
    await pump(3, 3);
    expect(find.text('Custom'), findsNothing);
    await pump(3, 7);
    final custom = find.text('Custom');
    await tester.ensureVisible(custom);
    await tester.tap(custom);
    await tester.pump();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 35);
    expect(slider.max, 42);
    expect(slider.divisions, 7);
    slider.onChanged!(42);
    await tester.pump();
    final start = find.text('Start heat test');
    await tester.ensureVisible(start);
    await tester.tap(start);
    expect(sentTarget, 42);

    await pump(4, 7);
    expect(find.text('Start heat'), findsOneWidget);
    expect(find.text('Start vibration'), findsOneWidget);
    expect(find.text('37 °C comparison'), findsNothing);
    expect(find.text('Heater bench test'), findsNothing);

    await pump(5, 3);
    expect(
      find.text('Complete Bluetooth pairing to enable heat.'),
      findsOneWidget,
    );
    expect(find.text('Start heat'), findsNothing);
    await pump(5, 7);
    expect(find.text('Start heat'), findsOneWidget);

    FilledButton button(String label) => tester.widget<FilledButton>(
      find.ancestor(of: find.text(label), matching: find.byType(FilledButton)),
    );
    await pump(5, 7, heat: 5);
    expect(button('Start vibration').onPressed, isNull);
    await pump(6, 7, heat: 5);
    expect(button('Start vibration').onPressed, isNotNull);
    await pump(6, 7, pattern: 1);
    expect(button('Start heat').onPressed, isNotNull);
    await pump(6, 7, pattern: 1, heat: 5);
    expect(find.text('Stop both'), findsOneWidget);
    expect(
      find.text('Update the wearable firmware for separate Stop controls.'),
      findsOneWidget,
    );
    expect(button('Start heat').onPressed, isNull);
    expect(button('Start vibration').onPressed, isNull);
    expect(find.text('Stop heat'), findsNothing);
    expect(find.text('Stop vibration'), findsNothing);

    await pump(7, 7, heat: 5);
    expect(find.text('Stop heat'), findsOneWidget);
    expect(find.text('Stop vibration'), findsNothing);
    expect(find.text('Stop both'), findsNothing);
    await pump(7, 7, pattern: 1);
    expect(find.text('Stop vibration'), findsOneWidget);
    expect(find.text('Stop heat'), findsNothing);
    expect(find.text('Stop both'), findsNothing);
    await pump(7, 7, pattern: 1, heat: 5);
    for (final label in ['Stop heat', 'Stop vibration', 'Stop both']) {
      final action = find.text(label);
      expect(action.hitTestable(), findsOneWidget);
      await tester.tap(action);
      await tester.pump();
    }
    expect(stops, ['heat', 'vibration', 'both']);
    expect(MotorBenchStatus.stopHeatForVersion(7), [0x4d, 0x4d, 7, 5]);
    expect(MotorBenchStatus.stopVibrationForVersion(7), [0x4d, 0x4d, 7, 6]);
  });

  testWidgets(
    'keepalives survive route changes and stop when the app backgrounds',
    (tester) async {
      final service = _HeatBenchFake();
      final navigator = GlobalKey<NavigatorState>();
      addTearDown(service.dispose);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(service),
            bleConnectionStatusProvider.overrideWith(
              (_) => Stream.value(BleConnectionStatus.connected),
            ),
            wearableConfigProvider.overrideWith(_TestConfig.new),
          ],
          child: MaterialApp(
            navigatorKey: navigator,
            home: const DeviceScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.text('Start heat test');
      await tester.scrollUntilVisible(start, 150);
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(service.heartbeats, 1);
      unawaited(
        navigator.currentState!.pushReplacement<void, void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Other page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.byType(DeviceScreen), findsNothing);
      expect(service.heartbeats, greaterThan(1));
      final beforeBackground = service.heartbeats;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 2));
      expect(service.heartbeats, beforeBackground);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(service.heartbeats, beforeBackground);
    },
  );

  test('version 2 reports heat capability, target and commanded output', () {
    final bench = MotorBenchStatus.decode([
      0x4d,
      0x4d,
      2,
      11,
      0,
      1,
      0,
      0x74,
      0x0e,
      0,
      13,
      4,
      37,
    ])!;
    expect(bench.heat?.armed, isTrue);
    expect(bench.heat?.cutoffVerified, isTrue);
    expect(bench.heat?.calibrated, isFalse);
    expect(bench.heat?.selection, HeatBenchSelection.comparison);
    expect(bench.heat?.target, 37);
    expect(WearableDeviceStatus.fromMotorBench(bench).isHeaterActive, isTrue);
    expect(MotorBenchStatus.startHeatCommand(HeatBenchSelection.comparison), [
      0x4d,
      0x4d,
      2,
      2,
      4,
    ]);
    expect(MotorBenchStatus.heatKeepalive, [0x4d, 0x4d, 2, 3]);
    expect(MotorBenchStatus.stopForVersion(2), [0x4d, 0x4d, 2, 0]);
  });

  testWidgets('heat requires local arming and calibration gates the presets', (
    tester,
  ) async {
    HeatBenchSelection? sent;

    Future<void> pump({required int flags, int active = 0}) async {
      final bench = MotorBenchStatus.decode([
        0x4d,
        0x4d,
        2,
        11,
        0,
        1,
        0,
        0x74,
        0x0e,
        0,
        flags,
        active,
        active == 0 ? 0 : 37,
      ])!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WearableControlPanel(
                isConnected: true,
                status: WearableDeviceStatus.fromMotorBench(bench),
                onHeatStart: (selection) => sent = selection,
                onMotorStart: (_, _) {},
              ),
            ),
          ),
        ),
      );
    }

    await pump(flags: 1);
    expect(find.text('Start heat test'), findsNothing);
    expect(find.textContaining('Send q over USB'), findsOneWidget);
    await pump(flags: 5);
    expect(find.text('35 °C'), findsNothing);
    final start = find.text('Start heat test');
    await tester.ensureVisible(start);
    await tester.tap(start);
    expect(sent, HeatBenchSelection.comparison);
    await pump(flags: 7);
    expect(find.text('35 °C'), findsOneWidget);
    expect(find.text('39 °C'), findsOneWidget);
    await pump(flags: 13, active: 4);
    expect(find.text('Target 37 °C · Heater on'), findsOneWidget);
    final motorStart = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Run for 5 seconds'),
    );
    expect(motorStart.onPressed, isNull);
  });

  test('decodes a motor-only status and encodes default-MTU commands', () {
    final status = MotorBenchStatus.decode([
      0x4d,
      0x4d,
      1,
      15,
      3,
      2,
      230,
      0x74,
      0x0e,
      0,
    ])!;
    expect(status.connected, isTrue);
    expect(status.motorReady, isTrue);
    expect(status.motorOutputOn, isTrue);
    expect(status.pattern, MotorBenchPattern.pulse);
    expect(status.level, 2);
    expect(status.estimatedTemperature, 37);
    final device = WearableDeviceStatus.fromMotorBench(status);
    expect(device.isHeaterActive, isFalse);
    expect(device.heatLevel, WearableHeatLevel.off);
    expect(MotorBenchStatus.startCommand(MotorBenchPattern.grain, 3), [
      0x4d,
      0x4d,
      1,
      1,
      4,
      3,
    ]);
    expect(MotorBenchStatus.stopCommand, [0x4d, 0x4d, 1, 0]);
    expect(
      () => MotorBenchStatus.startCommand(MotorBenchPattern.steady, 0),
      throwsRangeError,
    );
  });

  test('malformed and unknown packets do not grant bench controls', () {
    for (final frame in [
      [0x4d, 0x4d, 1],
      [0x4d, 0x4d, 2, 15, 0, 1, 0, 0, 0, 0],
      [0x4d, 0x4d, 1, 15, 5, 1, 0, 0, 0, 0],
      [0x4d, 0x4d, 1, 15, 0, 4, 0, 0, 0, 0],
    ]) {
      expect(MotorBenchStatus.decode(frame), isNull);
    }
    final legacy = WearableDeviceStatus.fromJson({
      'connected': true,
      'bench': true,
      'motor': 'steady',
    });
    expect(legacy.motorBench, isNull);
  });

  testWidgets(
    'bench controls only send motor commands on the live connection',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      MotorBenchPattern? sentPattern;
      int? sentLevel;
      var stopCount = 0;

      Future<void> pump({
        required bool connected,
        required int activePattern,
      }) async {
        final status = WearableDeviceStatus.fromMotorBench(
          MotorBenchStatus.decode([
            0x4d,
            0x4d,
            1,
            11,
            activePattern,
            1,
            0,
            0x74,
            0x0e,
            0,
          ])!,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: SingleChildScrollView(
                  child: WearableControlPanel(
                    isConnected: connected,
                    status: status,
                    onMotorStart: (pattern, level) {
                      sentPattern = pattern;
                      sentLevel = level;
                    },
                    onMotorStop: () => stopCount++,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }

      await pump(connected: true, activePattern: 0);
      expect(find.textContaining('Phone-controlled heat is locked'), findsOne);
      await tester.tap(find.text('Grain'));
      await tester.pump();
      await tester.tap(find.text('Level 2'));
      await tester.pump();
      final runButton = find.text('Run for 5 seconds');
      await tester.ensureVisible(runButton);
      await tester.tap(runButton);
      expect(sentPattern, MotorBenchPattern.grain);
      expect(sentLevel, 2);

      await pump(connected: true, activePattern: 3);
      expect(find.textContaining('Pulse running'), findsOne);
      final start = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Run for 5 seconds'),
      );
      expect(start.onPressed, isNull);
      final stopButton = find.text('Stop');
      await tester.ensureVisible(stopButton);
      await tester.tap(stopButton);
      expect(stopCount, 1);

      await pump(connected: false, activePattern: 3);
      expect(find.text('Run for 5 seconds'), findsNothing);
      expect(find.text('Stop'), findsNothing);
    },
  );
}
