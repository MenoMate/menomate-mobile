import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/providers/care_consent_provider.dart';
import 'package:menomate_mobile/providers/offline_mode_provider.dart';
import 'package:menomate_mobile/screens/privacy_data_screen.dart';

class _PendingRevocation extends CareConsentNotifier {
  @override
  CareConsentState build() => const CareConsentState(syncPending: true);
}

void main() {
  testWidgets(
    'Care disclosure covers earlier chat and separate record sharing',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careConsentProvider.overrideWith(_PendingRevocation.new),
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
