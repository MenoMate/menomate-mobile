import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/care_consent_provider.dart';
import '../providers/data_providers.dart';

class CareSharingChoices extends ConsumerStatefulWidget {
  const CareSharingChoices({super.key, this.onSaved});

  final VoidCallback? onSaved;

  @override
  ConsumerState<CareSharingChoices> createState() => _CareSharingChoicesState();
}

class _CareSharingChoicesState extends ConsumerState<CareSharingChoices> {
  static const _categories = {
    CarePrivacyCategories.cycles: 'Cycle history and estimates',
    CarePrivacyCategories.dailyLogs: 'Daily logs and symptoms',
    CarePrivacyCategories.deviceHistory: 'Device session history',
    CarePrivacyCategories.memories: 'Saved Care preferences',
  };

  Set<String>? _draft;

  void _discardDraft() {
    if (_draft != null) setState(() => _draft = null);
  }

  @override
  Widget build(BuildContext context) {
    final consent = ref.watch(careConsentProvider);
    final signedIn = ref.watch(authUserIdProvider) != null;
    ref.listen(authUserIdProvider, (_, _) => _discardDraft());
    ref.listen(careConsentProvider, (previous, next) {
      if (previous?.consentGranted != next.consentGranted ||
          !setEquals(previous?.allowedCategories, next.allowedCategories)) {
        _discardDraft();
      }
    });

    final saved = consent.consentGranted
        ? consent.allowedCategories
        : <String>{};
    final selected = _draft ?? saved;
    final hasChanges = !setEquals(saved, selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          consent.canShareSavedRecords
              ? 'Saved-record sharing is on'
              : 'Saved-record sharing is off',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (consent.syncPending)
          const Text(
            'Saved-record sharing is paused until your privacy change syncs.',
          ),
        Text(
          signedIn
              ? 'Choose the records you want Care to use, then save.'
              : 'Sign in to choose records to share.',
        ),
        for (final category in _categories.entries)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(category.value),
            subtitle: category.key == CarePrivacyCategories.memories
                ? const Text('Can inform online pattern summaries when shared.')
                : null,
            value: selected.contains(category.key),
            onChanged: !signedIn
                ? null
                : (checked) {
                    final next = Set<String>.of(selected);
                    if (checked == true) {
                      next.add(category.key);
                    } else {
                      next.remove(category.key);
                    }
                    setState(() => _draft = next);
                  },
          ),
        FilledButton(
          onPressed: signedIn && hasChanges
              ? () async {
                  await ref
                      .read(careConsentProvider.notifier)
                      .setConsentAndCategories(
                        consentGranted: selected.isNotEmpty,
                        categories: selected,
                      );
                  if (mounted) widget.onSaved?.call();
                }
              : null,
          child: Text(
            hasChanges && selected.isEmpty
                ? 'Turn off sharing'
                : 'Save choices',
          ),
        ),
      ],
    );
  }
}
