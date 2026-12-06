import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/account_data_provider.dart';
import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';
import '../widgets/care_sharing_choices.dart';

class PrivacyDataScreen extends ConsumerStatefulWidget {
  const PrivacyDataScreen({super.key});

  @override
  ConsumerState<PrivacyDataScreen> createState() => _PrivacyDataScreenState();
}

class _PrivacyDataScreenState extends ConsumerState<PrivacyDataScreen> {
  static const _saveArchive = MethodChannel('menomate/data_export');
  bool _busy = false;

  Future<void> _export(String userId, {required bool includeAccount}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final archive = await ref
          .read(accountDataProvider)
          .export(userId, includeAccount: includeAccount);
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final saved = await _saveArchive.invokeMethod<bool>(
          'saveArchive',
          archive,
        );
        if (mounted && saved == true) _message('Data export saved.');
      } else {
        await Clipboard.setData(ClipboardData(text: archive));
        if (mounted) _message('Data export copied.');
      }
    } catch (_) {
      if (mounted) {
        _message(
          includeAccount
              ? 'Could not export the account. Try again online or export device records.'
              : 'Could not export device records. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(
    String userId, {
    required bool deleteAccount,
    required bool signedIn,
  }) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        var typed = '';
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              deleteAccount
                  ? 'Delete your account?'
                  : 'Clear data from this phone?',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    deleteAccount
                        ? 'This permanently deletes your sign-in and MenoMate records synced to the account. It also clears this account’s records from this phone.'
                        : signedIn
                        ? 'This clears this account’s saved records from this phone and signs you out here. Synced records stay in your account. Edits that are still waiting to sync may be lost.'
                        : 'This permanently clears your offline tracking records from this phone. Export a copy first if you want to keep them.',
                  ),
                  if (deleteAccount) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Export a copy first if you want to keep your records. Type DELETE to confirm.',
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Type DELETE',
                      ),
                      enableSuggestions: false,
                      autocorrect: false,
                      onChanged: (text) => setDialogState(() => typed = text),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: deleteAccount && typed != 'DELETE'
                    ? null
                    : () => Navigator.pop(context, true),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                child: Text(
                  deleteAccount ? 'Delete permanently' : 'Clear on this phone',
                ),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted ||
        confirmed != true ||
        ref.read(currentUserIdProvider) != userId) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(accountDataProvider)
          .remove(userId, deleteAccount: deleteAccount);
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              deleteAccount
                  ? 'Account and local records deleted.'
                  : 'Tracking data cleared from this phone.',
            ),
          ),
        );
      }
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              deleteAccount
                  ? 'Could not confirm that account deletion and local cleanup both finished.'
                  : 'Could not finish clearing device data.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final offline = ref.watch(isOfflineTrackingProvider);

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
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
                if (userId != null) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Manage your data',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_busy) const LinearProgressIndicator(),
                  if (!offline)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.download_outlined),
                      title: const Text('Export account and device records'),
                      subtitle: const Text(
                        'Save a JSON copy of synced records and this phone’s records, including pending edits. Requires internet.',
                      ),
                      onTap: _busy
                          ? null
                          : () => _export(userId, includeAccount: true),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.save_alt_outlined),
                    title: const Text('Export device records'),
                    subtitle: const Text(
                      'Save a JSON copy of records on this phone. Works offline. Exported files contain private information.',
                    ),
                    onTap: _busy
                        ? null
                        : () => _export(userId, includeAccount: false),
                  ),
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.delete_outline_rounded),
                    title: const Text('Clear data from this phone'),
                    subtitle: Text(
                      offline ? 'Remove this offline tracker’s saved records.' : 'Remove local records and sign out on this phone. Your account stays active.',
                    ),
                    onTap: _busy
                        ? null
                        : () => _remove(
                            userId,
                            deleteAccount: false,
                            signedIn: !offline,
                          ),
                  ),
                  if (!offline)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.person_remove_outlined),
                      title: Text(
                        'Delete account',
                        style: TextStyle(color: colorScheme.error),
                      ),
                      subtitle: const Text(
                        'Permanently remove your sign-in and synced records. Requires internet.',
                      ),
                      onTap: _busy
                          ? null
                          : () => _remove(
                              userId,
                              deleteAccount: true,
                              signedIn: true,
                            ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
