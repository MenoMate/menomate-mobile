import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/widgets/wearable_control_panel.dart';

void main() {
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
