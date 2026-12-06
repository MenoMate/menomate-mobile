import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/widgets/wearable_control_panel.dart';

void main() {
  for (final theme in [
    MenoMateTheme.sakuraTheme,
    MenoMateTheme.starryNightTheme,
  ]) {
    testWidgets(
      'panel shows only current reported status in ${theme.brightness}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const reported = WearableDeviceStatus(
          rawJson: '{}',
          isPowerOn: true,
          motorMode: WearableMotorMode.wave,
          isMotorActive: true,
        );
        Future<void> pump(bool connected, WearableDeviceStatus status) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.5),
                  ),
                  child: SingleChildScrollView(
                    child: WearableControlPanel(
                      isConnected: connected,
                      status: status,
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Wearable controls'), findsOneWidget);
          expect(
            tester
                .widgetList<ListTile>(find.byType(ListTile))
                .every((tile) => tile.onTap == null),
            isTrue,
          );
        }

        await pump(true, const WearableDeviceStatus());
        expect(find.textContaining('Waiting for'), findsOneWidget);
        expect(find.text('OFF'), findsNothing);

        await pump(true, reported);
        expect(find.text('WAVE'), findsOneWidget);
        expect(find.textContaining('reports active'), findsOneWidget);

        await pump(false, reported);
        expect(find.textContaining('Reconnect'), findsOneWidget);
        expect(find.text('WAVE'), findsNothing);
      },
    );
  }
}
