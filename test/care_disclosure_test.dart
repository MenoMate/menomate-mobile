import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/providers/care_consent_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/screens/privacy_data_screen.dart';
import 'package:menomate_mobile/screens/tabs/assistant_tab.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'offline_fake_api.dart';

class _ConsentApi extends FakeApiService {
  CareConsentStatus server = const CareConsentStatus(consentGranted: true);
  bool blockRevocation = false;
  final updates = <CareConsentStatus>[];

  @override
  Future<CareConsentStatus> fetchCareConsent() async => server;

  @override
  Future<CareConsentStatus> updateCareConsent({
    required bool consentGranted,
    required List<String> allowedCategories,
    String consentVersion = 'v1',
  }) async {
    if (blockRevocation && !consentGranted) throw const NetworkUnavailable();
    final next = CareConsentStatus(
      consentGranted: consentGranted,
      allowedCategories: allowedCategories,
    );
    updates.add(next);
    return server = next;
  }
}

class _PendingRevocation extends CareConsentNotifier {
  @override
  CareConsentState build() => const CareConsentState(syncPending: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const connectivityChannel = MethodChannel(
    'dev.fluttercommunity.plus/connectivity',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(connectivityChannel, (call) async {
      return call.method == 'check' ? ['wifi'] : null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(connectivityChannel, null));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final fromChat in [false, true]) {
    testWidgets(
      'zero categories are off and edits require save (Care sheet: $fromChat)',
      (tester) async {
        final api = _ConsentApi();
        final container = ProviderContainer(
          overrides: [
            authUserIdProvider.overrideWithValue('synthetic-care-user'),
            apiServiceProvider.overrideWithValue(api),
            isOfflineTrackingProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: fromChat ? const AssistantTab() : const PrivacyDataScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final open = find.byTooltip('Care privacy & context');
        if (fromChat) await tap(tester, open);

        final off = find.text('Saved-record sharing is off');
        final save = find.widgetWithText(FilledButton, 'Save choices');
        final dailyLogs = find.widgetWithText(
          CheckboxListTile,
          'Daily logs and symptoms',
        );
        expect(off, findsOneWidget);
        expect(
          find.text('Can inform online pattern summaries when shared.'),
          findsOneWidget,
        );
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
        expect(tester.widget<CheckboxListTile>(dailyLogs).value, isFalse);
        expect(
          find.textContaining('Earlier messages you wrote in this chat'),
          findsOneWidget,
        );
        expect(api.updates, isEmpty);

        await tap(tester, dailyLogs);
        expect(tester.widget<CheckboxListTile>(dailyLogs).value, isTrue);
        expect(off, findsOneWidget);
        expect(api.updates, isEmpty);
        expect(
          container.read(careConsentProvider).canShareSavedRecords,
          isFalse,
        );

        if (fromChat) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tap(tester, open);
          expect(tester.widget<CheckboxListTile>(dailyLogs).value, isFalse);
          await tap(tester, dailyLogs);
        }

        await tap(tester, save);
        expect(api.updates.single.consentGranted, isTrue);
        expect(api.updates.single.allowedCategories, ['daily_logs']);
        expect(
          container.read(careConsentProvider).canShareSavedRecords,
          isTrue,
        );

        if (fromChat) await tap(tester, open);
        expect(find.text('Saved-record sharing is on'), findsOneWidget);
        await tap(tester, dailyLogs);
        expect(api.updates, hasLength(1));
        api.blockRevocation = true;
        await tap(tester, find.text('Turn off sharing'));
        if (fromChat) await tap(tester, open);
        expect(off, findsOneWidget);
        expect(
          find.text(
            'Saved-record sharing is paused until your privacy change syncs.',
          ),
          findsWidgets,
        );
        expect(api.server.consentGranted, isTrue);
        expect(
          container.read(careConsentProvider).canShareSavedRecords,
          isFalse,
        );
        expect(container.read(careConsentProvider).syncPending, isTrue);
      },
    );
  }

  testWidgets('Care quick prompt sends confirmed scopes and fails closed', (
    tester,
  ) async {
    final api = _ConsentApi();
    final container = ProviderContainer(
      overrides: [
        authUserIdProvider.overrideWithValue('synthetic-care-user'),
        apiServiceProvider.overrideWithValue(api),
        isOfflineTrackingProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AssistantTab()),
      ),
    );
    await tester.pumpAndSettle();
    final notifier = container.read(careConsentProvider.notifier);

    Future<void> sendQuickPrompt({
      required List<String> scopes,
      required String reply,
      required bool isAi,
      List<CareInsight> insights = const [],
    }) async {
      api.cannedCareResponse = CareInteractionResponse(
        intent: 'pattern_summary',
        responseText: reply,
        isAiGenerated: isAi,
        tier: 'info',
        disclaimer: '',
        insights: insights,
      );
      await tap(tester, find.text('What patterns do you notice?'));
      final request = api.lastCareRequest!.toJson();
      expect(request['intent'], 'pattern_summary');
      expect(request['user_message'], 'What patterns do you notice?');
      expect(request['consent_granted'], scopes.isNotEmpty);
      expect(request['allowed_categories'], scopes);
      expect(find.text(reply), findsOneWidget);
      expect(
        find.text('Evidence from your logs'),
        insights.isEmpty ? findsNothing : findsOneWidget,
      );
      expect(
        find.textContaining(isAi ? 'AI-generated' : 'MenoMate library'),
        findsOneWidget,
      );
      await tap(tester, find.byTooltip('Start new chat'));
    }

    const scopes = ['cycles', 'daily_logs'];
    await notifier.setConsentAndCategories(
      consentGranted: true,
      categories: scopes.toSet(),
    );
    await notifier.syncFromServer();
    await tester.pumpAndSettle();
    await sendQuickPrompt(
      scopes: scopes,
      reply: 'Cramps were recorded in all three tracked cycles.',
      isAi: true,
      insights: const [
        CareInsight(
          insightId: 'cycle_day_cramps',
          insightType: 'cycle_day_pattern',
          title: 'Cramps around days 1–2',
          explanation: 'Cramps were recorded in all three tracked cycles.',
          timePeriod: '3 tracked cycles',
          confidence: 'moderate',
        ),
      ],
    );

    api.blockRevocation = true;
    await notifier.revokeConsent();
    await notifier.syncFromServer();
    await tester.pumpAndSettle();
    expect(container.read(careConsentProvider).syncPending, isTrue);
    await sendQuickPrompt(
      scopes: [],
      reply: 'I don’t have enough shared records to identify a pattern.',
      isAi: false,
    );

    api.blockRevocation = false;
    await notifier.syncFromServer();
    await tester.pumpAndSettle();
    expect(container.read(careConsentProvider).syncPending, isFalse);
    await sendQuickPrompt(
      scopes: [],
      reply: 'I don’t have enough shared records to identify a pattern.',
      isAi: false,
    );

    await notifier.setConsentAndCategories(
      consentGranted: true,
      categories: scopes.toSet(),
    );
    await notifier.syncFromServer();
    await tester.pumpAndSettle();
    await sendQuickPrompt(
      scopes: scopes,
      reply: 'There isn’t enough logged history to identify a pattern (1 logged day).',
      isAi: false,
    );
  });

  testWidgets(
    'Care disclosure covers earlier chat and separate record sharing',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careConsentProvider.overrideWith(_PendingRevocation.new),
            authUserIdProvider.overrideWithValue('synthetic-care-user'),
            isOfflineTrackingProvider.overrideWithValue(false),
          ],
          child: const MaterialApp(home: PrivacyDataScreen()),
        ),
      );
      expect(
        find.textContaining('Earlier messages you wrote in this chat'),
        findsOneWidget,
      );
      expect(
        find.textContaining('separately allow selected saved records'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Saved-record sharing is paused until your privacy change syncs.',
        ),
        findsOneWidget,
      );
    },
  );
}
