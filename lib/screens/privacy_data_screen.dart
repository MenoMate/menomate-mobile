import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/offline_mode_provider.dart';
import '../widgets/care_sharing_choices.dart';

class PrivacyDataScreen extends ConsumerWidget {
  const PrivacyDataScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'On this device',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Your period and daily logs are saved on this phone. You can log and review them offline.',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Synced to your account',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      offline
                          ? 'You’re tracking without an account. If you sign in, you can choose whether to move these records to your account.'
                          : 'When you’re online, MenoMate syncs your cycle and daily logs to your account. Local edits can be waiting to sync.',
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
                        'Shared with Care',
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
                      const CareSharingChoices(),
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
