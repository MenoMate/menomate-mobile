import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/models/health_context.dart';
import 'package:menomate_mobile/models/profile.dart';
import 'package:menomate_mobile/models/wearable_state.dart';
import 'package:menomate_mobile/providers/care_consent_provider.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/providers/health_providers.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/providers/profile_provider.dart';
import 'package:menomate_mobile/providers/wearable_config_provider.dart';
import 'package:menomate_mobile/screens/device_screen.dart';
import 'package:menomate_mobile/screens/tabs/assistant_tab.dart';
import 'package:menomate_mobile/screens/tabs/home_tab.dart';
import 'package:menomate_mobile/screens/tabs/insights_tab.dart';
import 'package:menomate_mobile/screens/tabs/settings_tab.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:menomate_mobile/services/ble_service.dart';
import 'package:menomate_mobile/widgets/interactive_cycle_ring.dart';
import 'package:menomate_mobile/widgets/wearable_entry_card.dart';

class _FixedProfileNotifier extends ProfileNotifier {
  final DataState<Profile?> fixed;
  _FixedProfileNotifier(this.fixed);
  @override
  Future<DataState<Profile?>> build() async => fixed;
}

class _FixedOfflineNotifier extends OfflineModeNotifier {
  final bool offline;
  _FixedOfflineNotifier(this.offline);
  @override
  Future<bool> build() async => offline;
}

class _FixedWearableConfigNotifier extends WearableConfigNotifier {
  final WearableConfigState fixed;
  _FixedWearableConfigNotifier(this.fixed);
  @override
  WearableConfigState build() => fixed;
}

class _FailingCareApiService extends ApiService {
  bool shouldFail = true;
  List<CareMemoryItem> memories = const [];
  _FailingCareApiService() : super(Dio());

  @override
  Future<List<CareMemoryItem>> fetchCareMemories() async {
    if (shouldFail) throw Exception('network offline');
    return memories;
  }
}

void main() {
  group('Stage 1 & 2 — Home stats & WearableEntryCard + DeviceScreen', () {
    testWidgets(
      'distinguishes Usual cycle (user-configured) vs Avg cycle (observed) on HomeTab',
      (tester) async {
        final profile = Profile(
          userId: 'u1',
          name: 'Asha',
          usualCycleDays: 29,
          usualPeriodDays: 5,
        );

        // 1. Insufficient observed intervals -> Usual cycle: 29d
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              profileProvider.overrideWith(
                () => _FixedProfileNotifier(Fresh(profile)),
              ),
              isOfflineTrackingProvider.overrideWithValue(true),
              currentCycleProvider.overrideWith(
                (ref) async => Fresh<CurrentCycleResponse?>(
                  CurrentCycleResponse(
                    hasData: true,
                    currentCycleDay: 5,
                    phase: 'menstrual',
                    isBleeding: true,
                    isOngoing: true,
                    latestPeriodStart: DateTime(2026, 11, 24),
                    predictedCycleLength: 29,
                    averageCycleLength: null,
                    averagePeriodLength: 5,
                    predictionConfidence: 'low',
                    predictionSource: 'usual_cycle',
                  ),
                ),
              ),
              cycleListProvider.overrideWith(
                (ref) async => Fresh<List<CycleResponse>>(const []),
              ),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.sakuraTheme,
              home: const HomeTab(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Secondary stats are collapsed into Cycle details out of the main view.
        expect(find.text('User-entered usual cycle'), findsNothing);
        expect(find.text('Cycle details'), findsOneWidget);
        expect(find.byType(WearableEntryCard), findsOneWidget);

        await tester.ensureVisible(find.text('Cycle details'));
        await tester.ensureVisible(find.text('Cycle details'));
        await tester.tap(find.text('Cycle details'));
        await tester.pumpAndSettle();
        expect(find.text('User-entered usual cycle'), findsOneWidget);
        expect(find.text('29d'), findsOneWidget);
        expect(find.text('Observed cycle average'), findsOneWidget);
        expect(find.text('Not enough history'), findsOneWidget);
        expect(find.text('Recorded periods'), findsOneWidget);

        // Info sheet explains user-entered baseline vs observed average
        await tester.ensureVisible(find.byTooltip('About cycle stats'));
        await tester.tap(find.byTooltip('About cycle stats'));
        await tester.pumpAndSettle();
        expect(find.text('About cycle stats'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();

        // 2. Observed averageCycleLength present in Starry Night theme
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('home_avg'),
            overrides: [
              profileProvider.overrideWith(
                () => _FixedProfileNotifier(Fresh(profile)),
              ),
              isOfflineTrackingProvider.overrideWithValue(true),
              currentCycleProvider.overrideWith(
                (ref) async => Fresh<CurrentCycleResponse?>(
                  CurrentCycleResponse(
                    hasData: true,
                    currentCycleDay: 10,
                    phase: 'follicular',
                    isBleeding: false,
                    isOngoing: false,
                    latestPeriodStart: DateTime(2026, 11, 19),
                    predictedCycleLength: 30,
                    averageCycleLength: 30,
                    averagePeriodLength: 5,
                    predictionConfidence: 'moderate',
                    predictionSource: 'history',
                  ),
                ),
              ),
              cycleListProvider.overrideWith(
                (ref) async => Fresh<List<CycleResponse>>(const []),
              ),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.starryNightTheme,
              home: const HomeTab(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Cycle details'));
        await tester.tap(find.text('Cycle details'));
        await tester.pumpAndSettle();
        expect(find.text('Observed cycle average'), findsOneWidget);
        expect(find.text('30d'), findsOneWidget);
        expect(find.text('User-entered usual cycle'), findsOneWidget);
        expect(find.text('29d'), findsOneWidget);
      },
    );

    testWidgets('WearableEntryCard renders all connection states cleanly', (
      tester,
    ) async {
      // Not configured
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleConnectionStatusProvider.overrideWith(
              (ref) => Stream.value(BleConnectionStatus.disconnected),
            ),
            bleErrorProvider.overrideWith((ref) => Stream.value(null)),
            wearableConfigProvider.overrideWith(
              () => _FixedWearableConfigNotifier(const WearableConfigState()),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: WearableEntryCard())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Connect your wearable'), findsOneWidget);

      // Configured & disconnected
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('wearable_disc'),
          overrides: [
            bleConnectionStatusProvider.overrideWith(
              (ref) => Stream.value(BleConnectionStatus.disconnected),
            ),
            bleErrorProvider.overrideWith((ref) => Stream.value(null)),
            wearableConfigProvider.overrideWith(
              () => _FixedWearableConfigNotifier(
                const WearableConfigState(
                  configuredDeviceId: 'AA:BB',
                  configuredDeviceName: 'MenoMate-1',
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: WearableEntryCard())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Wearable disconnected'), findsOneWidget);

      // Connected
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('wearable_conn'),
          overrides: [
            bleConnectionStatusProvider.overrideWith(
              (ref) => Stream.value(BleConnectionStatus.connected),
            ),
            bleErrorProvider.overrideWith((ref) => Stream.value(null)),
            wearableConfigProvider.overrideWith(
              () => _FixedWearableConfigNotifier(
                const WearableConfigState(
                  configuredDeviceId: 'AA:BB',
                  configuredDeviceName: 'MenoMate-1',
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: WearableEntryCard())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Connected · Open controls'), findsOneWidget);
    });

    testWidgets(
      'DeviceScreen shows discovery when unconfigured and gates actuators when unvalidated',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bleConnectionStatusProvider.overrideWith(
                (ref) => Stream.value(BleConnectionStatus.disconnected),
              ),
              discoveredWearablesProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
              bleErrorProvider.overrideWith((ref) => Stream.value(null)),
              isOfflineTrackingProvider.overrideWithValue(true),
              wearableConfigProvider.overrideWith(
                () => _FixedWearableConfigNotifier(const WearableConfigState()),
              ),
            ],
            child: const MaterialApp(home: DeviceScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Prototype discovery'), findsOneWidget);

        // Configured & connected -> actuators remain safely gated
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('device_conn'),
            overrides: [
              bleConnectionStatusProvider.overrideWith(
                (ref) => Stream.value(BleConnectionStatus.connected),
              ),
              discoveredWearablesProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
              bleErrorProvider.overrideWith((ref) => Stream.value(null)),
              isOfflineTrackingProvider.overrideWithValue(true),
              wearableConfigProvider.overrideWith(
                () => _FixedWearableConfigNotifier(
                  const WearableConfigState(
                    configuredDeviceId: 'AA:BB',
                    configuredDeviceName: 'MenoMate-1',
                    hardwareSafetyValidated: false,
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: DeviceScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Wearable controls'), findsOneWidget);
        expect(
          find.textContaining('Controls are locked while the prototype'),
          findsOneWidget,
        );
        for (final title in ['Heat', 'Vibration']) {
          final row = tester.widget<ListTile>(
            find.widgetWithText(ListTile, title),
          );
          expect(row.onTap, isNull);
        }
      },
    );
  });

  group('Stage 3 — Settings organization without wearable controls', () {
    testWidgets(
      'SettingsTab shows grouped rows and removes wearable MAC registration',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              offlineModeProvider.overrideWith(
                () => _FixedOfflineNotifier(true),
              ),
              profileProvider.overrideWith(
                () => _FixedProfileNotifier(
                  Fresh(Profile(userId: 'u1', name: 'Asha')),
                ),
              ),
              conditionsProvider.overrideWith(
                (ref) async => Fresh<List<HealthCondition>>(const []),
              ),
              medicationsProvider.overrideWith(
                (ref) async => Fresh<List<Medication>>(const []),
              ),
              offlineAdoptionProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.sakuraTheme,
              home: const SettingsTab(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cycle baseline'), findsOneWidget);
        expect(find.text('Reminders & notifications'), findsOneWidget);
        expect(find.text('Health conditions'), findsOneWidget);
        expect(find.text('Medications & treatments'), findsOneWidget);
        expect(find.text('Care personalization & data'), findsOneWidget);
        expect(find.text('Pair Wearable Hardware'), findsNothing);
        expect(find.text('Register Device'), findsNothing);
      },
    );
  });

  group('Stage 4 — Insights single-entry guard & server fallback', () {
    testWidgets(
      'marks 1-entry symptom as single entry and keeps local patterns when server fails',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              isOfflineTrackingProvider.overrideWithValue(false),
              currentCycleProvider.overrideWith(
                (ref) async => Fresh<CurrentCycleResponse?>(
                  CurrentCycleResponse(
                    hasData: true,
                    currentCycleDay: 4,
                    phase: 'menstrual',
                    isBleeding: true,
                    predictionConfidence: 'low',
                  ),
                ),
              ),
              cycleListProvider.overrideWith(
                (ref) async => Fresh<List<CycleResponse>>(const []),
              ),
              symptomFrequencyProvider.overrideWith(
                (ref) async => {'cramps': 1},
              ),
              localPatternSummaryProvider.overrideWith((ref) async => null),
              careServerInsightsProvider.overrideWith(
                (ref) async =>
                    (items: const <CareInsight>[], serverUnavailable: true),
              ),
            ],
            child: MaterialApp(
              theme: MenoMateTheme.starryNightTheme,
              home: const InsightsTab(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('1 day (single entry)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('1 day (single entry)'), findsOneWidget);
        expect(
          find.textContaining('needs repeated entries across cycles'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.textContaining('Server insights unavailable right now'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('Server insights unavailable right now'),
          findsOneWidget,
        );
      },
    );
  });

  group('Stage 5 — Care preferences error & retry state', () {
    testWidgets(
      'CarePreferencesSheet shows error + Retry on failure, then empty list on retry',
      (tester) async {
        final fakeApi = _FailingCareApiService();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: CarePreferencesSheet(api: fakeApi)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('No saved Care preferences yet.'), findsNothing);

        fakeApi.shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('No saved Care preferences yet.'), findsOneWidget);
      },
    );

    test('CareConsentState defaults to off with empty categories', () {
      const state = CareConsentState();
      expect(state.consentGranted, false);
      expect(state.allowedCategories, isEmpty);
      expect(state.promptDismissed, false);
    });
  });

  group('Commit 4 — Ring & Device state accuracy', () {
    test(
      'connect_wearable action routes directly to CareActionTarget.device',
      () {
        expect(
          resolveCareActionTarget('connect_wearable'),
          CareActionTarget.device,
        );
      },
    );

    testWidgets(
      'DeviceScreen omits MAC form and avoids fabricated state when rawJson is null',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bleConnectionStatusProvider.overrideWith(
                (ref) => Stream.value(BleConnectionStatus.connected),
              ),
              discoveredWearablesProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
              bleErrorProvider.overrideWith((ref) => Stream.value(null)),
              isOfflineTrackingProvider.overrideWithValue(false),
              wearableConfigProvider.overrideWith(
                () => _FixedWearableConfigNotifier(
                  const WearableConfigState(
                    configuredDeviceId: 'AA:BB',
                    configuredDeviceName: 'MenoMate-1',
                    hardwareSafetyValidated: false,
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: DeviceScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Device identifier or MAC'), findsNothing);
        expect(find.text('Register Device to Account'), findsNothing);
        expect(
          find.text('Connected. Waiting for the wearable to report its status.'),
          findsOneWidget,
        );
        for (final title in ['Power', 'Heat', 'Vibration']) {
          final row = tester.widget<ListTile>(
            find.widgetWithText(ListTile, title),
          );
          expect(row.subtitle, isNull);
        }
      },
    );

    testWidgets(
      'InteractiveCycleRing ignores taps outside the ring outer radius',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: MenoMateTheme.sakuraTheme,
            home: const Scaffold(
              body: Center(
                child: InteractiveCycleRing(
                  currentDay: 5,
                  cycleLength: 28,
                  periodLength: 5,
                  phase: 'menstrual',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ringBox = tester.getRect(find.byType(InteractiveCycleRing));
        // Tap far corner (outside inscribed circle of the 236x236 box)
        await tester.tapAt(ringBox.topLeft + const Offset(2, 2));
        await tester.pump();
        expect(find.text('Day 5'), findsOneWidget);
        expect(find.text('Return to Day 5'), findsNothing);
      },
    );
  });
}
