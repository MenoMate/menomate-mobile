import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/care_consent_provider.dart';
import '../providers/offline_mode_provider.dart';

class PrivacyDataScreen extends ConsumerWidget {
  const PrivacyDataScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final consent = ref.watch(careConsentProvider);
    final notifier = ref.read(careConsentProvider.notifier);
    final offline = ref.watch(isOfflineTrackingProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & Data')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colorScheme.outline),
                ),
                child: Row(
                  children: [
                    Icon(
                      offline
                          ? Icons.cloud_off_outlined
                          : Icons.cloud_done_outlined,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        offline
                            ? 'Saved on this device — you are tracking without an account. Sign in anytime to sync.'
                            : 'Signed in — your cycle and daily logs sync securely to your account.',
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.secondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colorScheme.outline),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MenoMate Care Personalization',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Online Care sends your message to MenoMate’s backend and the external AI provider. Earlier messages you wrote in this chat may also be sent. You can separately allow selected saved records to personalize replies.',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.secondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Include selected app records in Care AI',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        value: consent.consentGranted,
                        onChanged: (v) {
                          if (v) {
                            notifier.grantConsent();
                          } else {
                            notifier.revokeConsent();
                          }
                        },
                      ),
                      if (consent.syncPending)
                        const Text(
                          'Saved-record sharing is paused until your privacy change syncs.',
                        ),
                      if (consent.consentGranted) ...[
                        const Divider(),
                        if (consent.allowedCategories.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'Personalization is enabled, but no personal-data categories are selected. Care can still answer general questions.',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.primary,
                                height: 1.35,
                              ),
                            ),
                          ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Cycle history & predictions'),
                          value: consent.allowedCategories.contains(
                            CarePrivacyCategories.cycles,
                          ),
                          onChanged: (v) => notifier.toggleCategory(
                            CarePrivacyCategories.cycles,
                            v ?? false,
                          ),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Daily symptom & pain logs'),
                          value: consent.allowedCategories.contains(
                            CarePrivacyCategories.dailyLogs,
                          ),
                          onChanged: (v) => notifier.toggleCategory(
                            CarePrivacyCategories.dailyLogs,
                            v ?? false,
                          ),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Device session history'),
                          value: consent.allowedCategories.contains(
                            CarePrivacyCategories.deviceHistory,
                          ),
                          onChanged: (v) => notifier.toggleCategory(
                            CarePrivacyCategories.deviceHistory,
                            v ?? false,
                          ),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Saved Care preferences'),
                          value: consent.allowedCategories.contains(
                            CarePrivacyCategories.memories,
                          ),
                          onChanged: (v) => notifier.toggleCategory(
                            CarePrivacyCategories.memories,
                            v ?? false,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
