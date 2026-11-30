import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/core/router.dart';
import 'package:menomate_mobile/data/app_database.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/care.dart';
import 'package:menomate_mobile/models/profile.dart';
import 'package:menomate_mobile/providers/auth_provider.dart';
import 'package:menomate_mobile/providers/care_consent_provider.dart';
import 'package:menomate_mobile/providers/data_providers.dart';
import 'package:menomate_mobile/providers/notification_provider.dart';
import 'package:menomate_mobile/providers/profile_provider.dart';
import 'package:menomate_mobile/screens/calendar_screen.dart';
import 'package:menomate_mobile/screens/tabs/history_tab.dart';
import 'package:menomate_mobile/services/api_service.dart';
import 'package:menomate_mobile/services/notification_service.dart';
import 'package:menomate_mobile/widgets/care_message_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_fake_api.dart';

const _careUserId = 'care-test-user';

class _CareTestProfile extends ProfileNotifier {
  @override
  Future<DataState<Profile?>> build() async => Fresh(
    Profile(
      userId: _careUserId,
      name: 'Care Test',
      usualCycleDays: 28,
      usualPeriodDays: 5,
      theme: 'light',
      units: 'metric',
    ),
  );
}

class _CareTestConsent extends CareConsentNotifier {
  @override
  CareConsentState build() => const CareConsentState(promptDismissed: true);
}

class _CareTestReminders extends NotificationPrefsNotifier {
  int periodStarts = 0;

  @override
  NotificationPreferences build() => const NotificationPreferences();

  @override
  Future<void> cancelPeriodRemindersOnPeriodStart() async {
    periodStarts++;
  }
}

/// Step 6 — semantic actions, tier rendering, typed Care errors.
void main() {
  group('action routing is id-based (§26.8–§26.9)', () {
    test('every known id resolves to its target', () {
      expect(resolveCareActionTarget('open_logger'), CareActionTarget.logger);
      expect(
        resolveCareActionTarget('log_period_start'),
        CareActionTarget.periodStart,
      );
      expect(
        resolveCareActionTarget('open_calendar'),
        CareActionTarget.calendar,
      );
      expect(resolveCareActionTarget('open_history'), CareActionTarget.history);
      expect(
        resolveCareActionTarget('connect_wearable'),
        CareActionTarget.device,
      );
      expect(resolveCareActionTarget('view_therapy'), CareActionTarget.therapy);
      expect(
        resolveCareActionTarget('seek_emergency_care'),
        CareActionTarget.emergencyInfo,
      );
      expect(
        resolveCareActionTarget('call_doctor'),
        CareActionTarget.emergencyInfo,
      );
    });

    test('unknown ids route nowhere (never substring-guessed)', () {
      expect(resolveCareActionTarget('log'), CareActionTarget.none);
      expect(resolveCareActionTarget('therapy'), CareActionTarget.none);
      expect(resolveCareActionTarget(''), CareActionTarget.none);
      expect(
        resolveCareActionTarget('Start Thermal Therapy'),
        CareActionTarget.none,
      );
    });
  });

  group('actions through the real Care tab and router', () {
    const connectivityChannel = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(connectivityChannel, (call) async {
            return call.method == 'check' ? ['wifi'] : null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(connectivityChannel, null);
    });

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> pumpCare(
      WidgetTester tester,
      AppDatabase db,
      FakeApiService api, {
      _CareTestReminders? reminders,
    }) async {
      final user = User(
        id: _careUserId,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(user)),
            profileProvider.overrideWith(_CareTestProfile.new),
            appDatabaseProvider.overrideWithValue(db),
            apiServiceProvider.overrideWithValue(api),
            careConsentProvider.overrideWith(_CareTestConsent.new),
            notificationPrefsProvider.overrideWith(
              () => reminders ?? _CareTestReminders(),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) =>
                MaterialApp.router(routerConfig: ref.watch(routerProvider)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Care'));
    }

    testWidgets('period reply opens separate Calendar and History routes', (
      tester,
    ) async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final api = FakeApiService()
        ..cannedCareResponse = const CareInteractionResponse(
          intent: 'cycle_insight',
          responseText: 'Your estimated phase is follicular.',
          isAiGenerated: false,
          tier: 'info',
          disclaimer: '',
          actions: [
            CareAction(id: 'open_calendar', label: 'View Calendar'),
            CareAction(id: 'open_history', label: 'History'),
          ],
        );

      await pumpCare(tester, db, api);
      await tap(tester, find.text("What's happening today?"));
      expect(api.lastCareRequest!.intent, 'cycle_insight');

      await tap(tester, find.widgetWithText(ActionChip, 'View Calendar'));
      expect(find.byType(CalendarScreen), findsOneWidget);
      expect(find.byType(HistoryTab), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tap(tester, find.widgetWithText(ActionChip, 'History'));
      expect(find.byType(HistoryTab), findsOneWidget);
      expect(find.byType(CalendarScreen), findsNothing);
    });

    testWidgets('period start requires confirmation before writing one cycle', (
      tester,
    ) async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final api = FakeApiService()
        ..cannedCareResponse = const CareInteractionResponse(
          intent: 'cycle_insight',
          responseText: 'You have not logged a period yet.',
          isAiGenerated: false,
          tier: 'info',
          disclaimer: '',
          actions: [
            CareAction(id: 'log_period_start', label: 'Log Period Start'),
          ],
        );

      final reminders = _CareTestReminders();
      await pumpCare(tester, db, api, reminders: reminders);
      await tap(tester, find.text("What's happening today?"));
      final start = find.widgetWithText(ActionChip, 'Log Period Start');
      await tap(tester, start);
      expect(
        find.text('Record today as the first day of your period?'),
        findsOneWidget,
      );
      expect(await db.select(db.localCycles).get(), isEmpty);
      expect(api.serverCycles, isEmpty);
      expect(reminders.periodStarts, 0);

      await tap(tester, find.widgetWithText(TextButton, 'Cancel'));
      expect(await db.select(db.localCycles).get(), isEmpty);
      expect(api.serverCycles, isEmpty);
      expect(reminders.periodStarts, 0);

      await tap(tester, start);
      await tap(tester, find.text('Log Period Started Today'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        (await db.select(db.localCycles).getSingle()).periodStart,
        todayIso(),
      );
      expect(api.serverCycles, hasLength(1));
      expect(reminders.periodStarts, 1);

      await tap(tester, start);
      expect(
        find.text('A period is already marked as ongoing.'),
        findsOneWidget,
      );
      expect(find.text('Log Period Started Today'), findsNothing);
      expect(api.serverCycles, hasLength(1));
      expect(reminders.periodStarts, 1);
    });

    testWidgets('urgent guidance and its information stay visible', (
      tester,
    ) async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final api = FakeApiService()
        ..cannedCareResponse = const CareInteractionResponse(
          intent: 'pain_help',
          responseText: 'Please get help right away.',
          isAiGenerated: false,
          tier: 'urgent',
          disclaimer: '',
          actions: [
            CareAction(id: 'seek_emergency_care', label: 'Seek Emergency Care'),
            CareAction(id: 'call_doctor', label: 'Call Doctor / Urgent Care'),
          ],
        );

      await pumpCare(tester, db, api);
      await tap(tester, find.text('Help with my current pain'));
      expect(find.text('Seek immediate medical attention.'), findsOneWidget);
      expect(find.text('Please get help right away.'), findsOneWidget);
      expect(find.text('Call Doctor / Urgent Care'), findsNothing);
      await tap(
        tester,
        find.widgetWithText(ActionChip, careEmergencyHelpLabel),
      );
      await tester.pump(const Duration(seconds: 8));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Contact emergency services'), findsOneWidget);
      await tap(tester, find.widgetWithText(TextButton, 'Close'));

      api.cannedCareResponse = const CareInteractionResponse(
        intent: 'wellness_help',
        responseText: 'Here is your follow-up reply.',
        isAiGenerated: false,
        tier: 'info',
        disclaimer: '',
      );
      await tester.enterText(find.byType(TextField), 'A follow-up question');
      await tap(tester, find.byIcon(Icons.send_rounded));
      expect(find.text('Here is your follow-up reply.'), findsOneWidget);
      expect(find.text('Seek immediate medical attention.'), findsOneWidget);
      await tap(tester, find.widgetWithText(TextButton, 'Help information'));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tap(tester, find.widgetWithText(TextButton, 'Close'));

      await tap(tester, find.byTooltip('Start new chat'));
      expect(find.text('Seek immediate medical attention.'), findsNothing);
    });
  });

  group('response parsing (§26.7)', () {
    test('tier and actions parse; unknown tier falls back to info', () {
      final urgent = CareInteractionResponse.fromJson({
        'intent': 'pain_help',
        'response_text': 'x',
        'is_ai_generated': false,
        'tier': 'urgent',
        'actions': [
          {'id': 'seek_emergency_care', 'label': 'Seek Emergency Care'},
        ],
        'disclaimer': 'd',
      });
      expect(urgent.isUrgent, isTrue);
      expect(urgent.isAdvisory, isFalse);
      expect(urgent.actions.single.id, 'seek_emergency_care');

      final weird = CareInteractionResponse.fromJson({
        'intent': 'pain_help',
        'response_text': 'x',
        'is_ai_generated': false,
        'tier': 'critical',
        'disclaimer': 'd',
      });
      expect(weird.tier, 'info');
      expect(weird.actions, isEmpty);
    });
  });

  group('typed Care errors (§26.13)', () {
    test('Care 422 maps to ValidationError', () {
      final err = mapDioException(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/care/interactions'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/v1/care/interactions'),
            statusCode: 422,
            data: {'detail': 'bad intent'},
          ),
        ),
      );
      expect(err, isA<ValidationError>());
    });

    test('Care transport failure maps to NetworkUnavailable', () {
      final err = mapDioException(
        DioException(
          requestOptions: RequestOptions(path: '/api/v1/care/interactions'),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(err, isA<NetworkUnavailable>());
    });
  });

  group('tier rendering (§26.7, §26.11–§26.12, §26.16)', () {
    Future<void> pumpBubble(
      WidgetTester tester,
      Map<String, dynamic> message, {
      Brightness brightness = Brightness.light,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: CareMessageBubble(
                message: message,
                bleConnected: false,
                onAction: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('urgent tier renders safety card keyed on tier, not text', (
      tester,
    ) async {
      // NOTE: body text deliberately lacks the legacy English marker —
      // the card must still render from tier alone.
      await pumpBubble(tester, {
        'isUser': false,
        'text': 'Please get help right away.',
        'tier': 'urgent',
        'actions': const [
          CareAction(id: 'seek_emergency_care', label: 'Seek Emergency Care'),
        ],
      });

      expect(find.text('CLINICAL SAFETY ADVISORY'), findsOneWidget);
      expect(find.text(careEmergencyHelpLabel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('advisory tier renders caution frame', (tester) async {
      await pumpBubble(tester, {
        'isUser': false,
        'text': 'Take this seriously and talk to a clinician.',
        'tier': 'advisory',
        'actions': const [CareAction(id: 'open_logger', label: 'Log Symptoms')],
      });

      expect(find.text('HEALTH NOTE'), findsOneWidget);
      expect(find.text('CLINICAL SAFETY ADVISORY'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('out-of-scope renders no chips', (tester) async {
      await pumpBubble(tester, {
        'isUser': false,
        'text': "I can't help with unrelated topics.",
        'tier': 'info',
        'actions': const <CareAction>[],
      });

      expect(find.byType(ActionChip), findsNothing);
      expect(find.text("I can't help with unrelated topics."), findsOneWidget);
    });

    testWidgets('chip tap routes the action id, not the label', (tester) async {
      CareAction? tapped;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CareMessageBubble(
                message: {
                  'isUser': false,
                  'text': 'See your history.',
                  'tier': 'info',
                  // Misleading label, unambiguous id.
                  'actions': const [
                    CareAction(
                      id: 'open_logger',
                      label: 'Totally Different Words',
                    ),
                  ],
                },
                bleConnected: false,
                onAction: (action) => tapped = action,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Totally Different Words'));
      await tester.pumpAndSettle();

      expect(tapped, isNotNull);
      expect(tapped!.id, 'open_logger');
      expect(resolveCareActionTarget(tapped!.id), CareActionTarget.logger);
    });

    testWidgets('dark theme renders without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await pumpBubble(tester, {
        'isUser': false,
        'text':
            'A longer advisory body to exercise wrapping across '
            'multiple lines on a narrow viewport without clipping.',
        'tier': 'advisory',
        'actions': const [
          CareAction(id: 'open_logger', label: 'Log Symptoms'),
          CareAction(id: 'connect_wearable', label: 'Connect Wearable'),
        ],
        'therapyProfile': 'MODERATE',
      }, brightness: Brightness.dark);

      expect(tester.takeException(), isNull);
      expect(find.text('HEALTH NOTE'), findsOneWidget);
    });
  });
}
