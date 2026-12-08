import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/account_data_provider.dart';
import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';
import '../widgets/care_sharing_choices.dart';
import '../widgets/records_section.dart';

enum _ExportScope { device, accountAndDevice }

const _dialogInsets = EdgeInsets.symmetric(horizontal: 16, vertical: 24);

class PrivacyDataScreen extends ConsumerStatefulWidget {
  const PrivacyDataScreen({super.key});

  @override
  ConsumerState<PrivacyDataScreen> createState() => _PrivacyDataScreenState();
}

class _PrivacyDataScreenState extends ConsumerState<PrivacyDataScreen> {
  static const _saveArchive = MethodChannel('menomate/data_export');
  String? _working;

  bool get _busy => _working != null;
  bool get _usesFilePicker =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _chooseExport(String userId, {required bool signedIn}) async {
    if (_busy) return;
    final scope = signedIn
        ? await showDialog<_ExportScope>(
            context: context,
            builder: (context) => _ExportDialog(saveFile: _usesFilePicker),
          )
        : _ExportScope.device;
    if (!mounted ||
        scope == null ||
        ref.read(currentUserIdProvider) != userId) {
      return;
    }
    await _export(userId, scope);
  }

  Future<void> _export(String userId, _ExportScope scope) async {
    if (_busy) return;
    final includeAccount = scope == _ExportScope.accountAndDevice;
    setState(() => _working = 'Preparing your export…');
    try {
      final archive = await ref
          .read(accountDataProvider)
          .export(userId, includeAccount: includeAccount);
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;
      if (_usesFilePicker) {
        final saved = await _saveArchive.invokeMethod<bool>(
          'saveArchive',
          archive,
        );
        if (mounted && saved == true) _message('Data export saved.');
      } else {
        await Clipboard.setData(ClipboardData(text: archive));
        if (mounted) _message('Data export copied.');
      }
    } on PlatformException {
      if (mounted) {
        _message(
          _usesFilePicker
              ? 'Could not save the JSON file. Try again.'
              : 'Could not copy the JSON. Try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        _message(
          includeAccount
              ? 'Could not load synced records. Try again online or export this phone’s records.'
              : 'Could not export records from this phone. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _working = null);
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
      builder: (context) =>
          _RemovalDialog(deleteAccount: deleteAccount, signedIn: signedIn),
    );
    if (!mounted ||
        confirmed != true ||
        ref.read(currentUserIdProvider) != userId) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(
      () => _working = deleteAccount
          ? 'Deleting your account…'
          : 'Clearing data from this phone…',
    );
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
                  ? 'Removal could not be confirmed. Try again if you’re still signed in.'
                  : 'Could not finish clearing this phone. Try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    final signedIn = ref.watch(authUserIdProvider) != null;
    final offline = ref.watch(isOfflineTrackingProvider);
    final colors = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Privacy & Data'),
          bottom: _working == null
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(4),
                  child: LinearProgressIndicator(semanticsLabel: _working),
                ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                RecordsSection(
                  title: offline
                      ? 'Tracking on this phone'
                      : 'Where your records live',
                  children: [
                    const Text(
                      'You can log and review your saved records offline.',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      signedIn
                          ? 'MenoMate syncs your records when you’re online. Recent edits may still be waiting to sync.'
                          : 'If you sign in, you can choose whether to move your offline records to an account.',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                RecordsSection(
                  title: 'Care privacy',
                  description: 'Online Care sends your message to MenoMate’s backend and the external AI provider. Earlier messages you wrote in this chat may also be sent. You can separately allow selected saved records to personalize replies.',
                  children: [
                    IgnorePointer(
                      ignoring: _busy,
                      child: const CareSharingChoices(),
                    ),
                  ],
                ),
                if (userId != null) ...[
                  const SizedBox(height: 16),
                  RecordsSection(
                    title: 'Export and share',
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.download_outlined),
                        title: const Text('Export your records'),
                        subtitle: Text(
                          _usesFilePicker
                              ? 'Save a JSON file containing your private records.'
                              : 'Copy your records as JSON.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy
                            ? null
                            : () => _chooseExport(userId, signedIn: signedIn),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.summarize_outlined),
                        title: const Text('Cycle-health report'),
                        subtitle: const Text(
                          'Preview a summary for dates you choose.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy
                            ? null
                            : () => context.push('/cycle-health-report'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  RecordsSection(
                    title: 'Remove records',
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.delete_outline),
                        title: const Text('Clear data from this phone'),
                        subtitle: Text(
                          signedIn
                              ? 'Clear device records and sign out here. Synced records stay in your account.'
                              : 'Permanently remove the tracking records saved on this phone.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy
                            ? null
                            : () => _remove(
                                userId,
                                deleteAccount: false,
                                signedIn: signedIn,
                              ),
                      ),
                      if (signedIn) ...[
                        const Divider(height: 1),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.person_remove_outlined,
                            color: colors.error,
                          ),
                          title: Text(
                            'Delete account',
                            style: TextStyle(color: colors.error),
                          ),
                          subtitle: const Text(
                            'Permanently remove your sign-in and synced records.',
                          ),
                          trailing: const Icon(Icons.chevron_right),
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
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.saveFile});

  final bool saveFile;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  _ExportScope _scope = _ExportScope.device;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: _dialogInsets,
      constraints: const BoxConstraints(maxWidth: 480),
      title: const Text('Export records'),
      content: RadioGroup<_ExportScope>(
        groupValue: _scope,
        onChanged: (scope) {
          if (scope != null) setState(() => _scope = scope);
        },
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<_ExportScope>(
              contentPadding: EdgeInsets.zero,
              value: _ExportScope.device,
              title: Text('This phone'),
              subtitle: Text('Local records and edits waiting to sync.'),
            ),
            RadioListTile<_ExportScope>(
              contentPadding: EdgeInsets.zero,
              value: _ExportScope.accountAndDevice,
              title: Text('Account and this phone'),
              subtitle: Text('Includes synced records. Needs internet.'),
            ),
            SizedBox(height: 8),
            Text('The JSON copy may contain private health information.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _scope),
          child: Text(widget.saveFile ? 'Save JSON' : 'Copy JSON'),
        ),
      ],
    );
  }
}

class _RemovalDialog extends StatefulWidget {
  const _RemovalDialog({required this.deleteAccount, required this.signedIn});

  final bool deleteAccount;
  final bool signedIn;

  @override
  State<_RemovalDialog> createState() => _RemovalDialogState();
}

class _RemovalDialogState extends State<_RemovalDialog> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final deleteAccount = widget.deleteAccount;
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      insetPadding: _dialogInsets,
      constraints: const BoxConstraints(maxWidth: 480),
      title: Text(deleteAccount ? 'Delete your account?' : 'Clear this phone?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            deleteAccount
                ? 'Your sign-in and synced records will be permanently deleted. Your account’s saved records will also be cleared from this phone.'
                : widget.signedIn
                ? 'You’ll be signed out on this phone. Synced records will stay in your account. Any edits still waiting to sync will be lost.'
                : 'Your offline tracking records will be permanently deleted from this phone.',
          ),
          const SizedBox(height: 12),
          const Text('Export a copy first if you want to keep these records.'),
          if (deleteAccount) ...[
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Type DELETE to confirm',
              ),
              enableSuggestions: false,
              autocorrect: false,
              onChanged: (text) => setState(() => _typed = text),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: deleteAccount && _typed != 'DELETE'
              ? null
              : () => Navigator.pop(context, true),
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          child: Text(
            deleteAccount ? 'Delete permanently' : 'Clear on this phone',
          ),
        ),
      ],
    );
  }
}
