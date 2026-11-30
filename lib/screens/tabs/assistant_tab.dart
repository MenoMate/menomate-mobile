import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/sync_policy.dart';
import '../../models/care.dart';
import '../../providers/care_consent_provider.dart';
import '../../providers/care_session_provider.dart';
import '../../providers/cycle_provider.dart';
import '../../providers/offline_mode_provider.dart';
import '../../providers/wearable_config_provider.dart';
import '../../widgets/care_message_bubble.dart';
import '../../widgets/care_sharing_choices.dart';
import '../../widgets/menomate_logo.dart';
import '../../widgets/period_tracker_button.dart';
import '../../services/api_service.dart';
import '../../services/ble_service.dart';

class AssistantTab extends ConsumerStatefulWidget {
  const AssistantTab({super.key});

  @override
  ConsumerState<AssistantTab> createState() => _AssistantTabState();
}

class _AssistantTabState extends ConsumerState<AssistantTab> {
  final List<Map<String, dynamic>> _messages = [];
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isLoading = false;

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.minScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage(String messageText, {String? intent}) async {
    final text = messageText.trim();
    if (text.isEmpty) return;

    _textController.clear();
    final topic = intent ?? 'wellness_help';
    // Active-session memory: the in-flight message travels as
    // user_message; retained prior turns travel as recent_turns.
    final priorTurns = List<CareTurn>.unmodifiable(
      ref.read(careSessionProvider),
    );

    // MenoMate Care needs an account as well as connectivity: local-only
    // users get a clear sign-in explanation instead of a raw auth error.
    if (ref.read(isOfflineTrackingProvider)) {
      setState(() {
        _messages.insert(0, {'isUser': true, 'text': text});
      });
      _scrollToBottom();
      if (mounted) {
        setState(() {
          _messages.insert(0, {
            'isUser': false,
            'text':
                'You\u2019re using MenoMate offline. Sign in to use MenoMate '
                'Care, which needs an internet connection and an account. '
                'Your history, logs, and calendar remain available offline.',
            'isAi': false,
          });
        });
        _scrollToBottom();
      }
      return;
    }

    // Care is online-only: never spin forever or fabricate a reply offline.
    // A plugin failure counts as offline too (fail closed, never claim AI).
    bool online = false;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      online = connectivity.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      online = false;
    }
    setState(() {
      _messages.insert(0, {'isUser': true, 'text': text});
      _isLoading = online;
    });
    _scrollToBottom();
    if (!online) {
      if (mounted) {
        setState(() {
          _messages.insert(0, {
            'isUser': false,
            'text':
                'MenoMate Care needs an internet connection. '
                'Your history, logs, and calendar remain available offline.',
            'isAi': false,
          });
        });
        _scrollToBottom();
      }
      return;
    }

    try {
      ref.read(careSessionProvider.notifier).addUserTurn(text, topic: topic);
      final api = ref.read(apiServiceProvider);
      final consent = ref.read(careConsentProvider);
      final canPersonalize = consent.canShareSavedRecords;
      final request = buildCareRequest(
        text: text,
        intent: topic,
        priorTurns: priorTurns,
        consentGranted: canPersonalize,
        allowedCategories: canPersonalize
            ? consent.allowedCategories.toList()
            : null,
      );

      final response = await api.postCareInteraction(request);

      if (mounted) {
        ref
            .read(careSessionProvider.notifier)
            .addCareTurn(
              response.responseText,
              topic: response.intent,
              facts: {
                if (response.therapyProfile != null)
                  'therapy_profile': response.therapyProfile!,
              },
            );
        setState(() {
          _messages.insert(0, {
            'isUser': false,
            'text': response.responseText,
            'intent': response.intent,
            'tier': response.tier,
            'actions': response.actions,
            'therapyProfile': response.therapyProfile,
            'insights': response.insights,
            'isAi': response.isAiGenerated,
            'disclaimer': response.disclaimer,
          });
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.insert(0, {
            'isUser': false,
            'text': 'MenoMate Care is currently experiencing a connection issue. Please check your network and try again.',
            'isAi': false,
          });
        });
        _scrollToBottom();
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _startNewChat() {
    ref.read(careSessionProvider.notifier).clear();
    setState(() {
      _messages.clear();
      _isLoading = false;
    });
  }

  Future<void> _openCarePreferencesSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => CarePreferencesSheet(api: ref.read(apiServiceProvider)),
    );
  }

  Future<void> _confirmPeriodStart() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (context, ref, _) {
          final cycleState = ref.watch(currentCycleProvider);
          final cycle = cycleState.value?.dataOrNull;
          final alreadyOngoing = cycle?.isOngoing ?? cycle?.isBleeding ?? false;
          final loading = cycleState.isLoading && !cycleState.hasValue;

          return AlertDialog(
            title: const Text('Log period start'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (loading)
                  const Center(child: CircularProgressIndicator())
                else if (alreadyOngoing)
                  const Text('A period is already marked as ongoing.')
                else ...[
                  const Text('Record today as the first day of your period?'),
                  const SizedBox(height: 12),
                  PeriodTrackerButton(
                    isOngoing: false,
                    onStartSaved: () {
                      if (dialogContext.mounted &&
                          ModalRoute.of(dialogContext)?.isCurrent == true) {
                        Navigator.of(dialogContext).pop();
                      }
                    },
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(alreadyOngoing ? 'Close' : 'Cancel'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showEmergencyInfo() {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(careEmergencyHelpLabel),
        scrollable: true,
        content: const Text(
          'Please seek immediate medical attention. Contact emergency services or go to the nearest emergency medical facility right away.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// The backend selects the destination by action ID.
  void _handleActionTap(CareAction action) {
    switch (resolveCareActionTarget(action.id)) {
      case CareActionTarget.logger:
        context.push('/logger');
      case CareActionTarget.periodStart:
        _confirmPeriodStart();
      case CareActionTarget.calendar:
        context.push('/calendar');
      case CareActionTarget.history:
        context.push('/history');
      case CareActionTarget.device:
      case CareActionTarget.therapy:
        context.push('/device');
      case CareActionTarget.emergencyInfo:
        _showEmergencyInfo();
      case CareActionTarget.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      // Transparent: the shared ThemeAtmosphereBackground painted by
      // HomeScreen shows through.
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        // Root tab: never show a back arrow here.
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            const MenoMateBrandLogo(size: 32),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'MenoMate Care',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (!ref.watch(isOfflineTrackingProvider))
            IconButton(
              tooltip: 'Care privacy & context',
              icon: Icon(
                ref.watch(careConsentProvider).canShareSavedRecords
                    ? Icons.verified_user_outlined
                    : Icons.privacy_tip_outlined,
              ),
              onPressed: _isLoading ? null : _openConsentSheet,
            ),
          if (!ref.watch(isOfflineTrackingProvider))
            IconButton(
              tooltip: 'Care preferences',
              icon: const Icon(Icons.tune_outlined),
              onPressed: _isLoading ? null : _openCarePreferencesSheet,
            ),
          IconButton(
            tooltip: 'Start new chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _isLoading ? null : _startNewChat,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_messages.any((message) => message['tier'] == 'urgent'))
              MaterialBanner(
                backgroundColor: colorScheme.errorContainer,
                content: Semantics(
                  liveRegion: true,
                  child: Text(
                    'Seek immediate medical attention.',
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: _showEmergencyInfo,
                    child: const Text('Help information'),
                  ),
                ],
              ),
            if (!ref.watch(isOfflineTrackingProvider) &&
                !ref.watch(careConsentProvider).consentGranted &&
                !ref.watch(careConsentProvider).promptDismissed)
              _CareConsentBanner(
                onDecline: () => ref
                    .read(careConsentProvider.notifier)
                    .dismissPromptWithoutConsent(),
                onConfigure: _openConsentSheet,
              ),
            if (ref.watch(careConsentProvider).syncPending)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'Saved-record sharing is paused until your privacy change syncs.',
                ),
              ),
            // Conversation or Empty State
            Expanded(
              child: _messages.isEmpty
                  ? _buildEmptyState(context)
                  : ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
                        final msg = _messages[index];
                        return _buildMessageBubble(msg, context);
                      },
                    ),
            ),

            if (_isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6.0),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'MenoMate Care is thinking...',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Chat Input Box
            _buildChatInputBox(context),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome,
                color: colorScheme.primary,
                size: 32,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'How can I help today?',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'I can help you understand your cycle, symptoms, pain patterns, and how you\'ve used MenoMate. Care needs an internet connection.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: colorScheme.secondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 24),
            // One canonical quick-prompt set (single prompt system:
            // the bottom bar and Home row were removed as duplicates).
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _buildQuickChip("What's happening today?", 'cycle_insight'),
                _buildQuickChip('Help with my current pain', 'pain_help'),
                _buildQuickChip(
                  'What patterns do you notice?',
                  'pattern_summary',
                ),
                _buildQuickChip(
                  'What helped me before?',
                  'therapy_recommendation',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip(String label, String intent) {
    final colorScheme = Theme.of(context).colorScheme;
    return ActionChip(
      label: Text(label),
      backgroundColor: colorScheme.surface,
      side: BorderSide(color: colorScheme.outline),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colorScheme.onSurface,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onPressed: _isLoading ? null : () => _sendMessage(label, intent: intent),
    );
  }

  Widget _buildMessageBubble(Map<String, dynamic> msg, BuildContext context) {
    final bleConnected = ref.watch(bleConnectedProvider);
    return CareMessageBubble(
      message: msg,
      bleConnected: bleConnected,
      hardwareSafetyValidated: ref
          .watch(wearableConfigProvider)
          .hardwareSafetyValidated,
      onAction: _handleActionTap,
    );
  }

  Widget _buildChatInputBox(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _textController,
              textCapitalization: TextCapitalization.sentences,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                hintText: 'Ask about your cycle, symptoms, or therapy...',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: colorScheme.outline),
                ),
              ),
              onSubmitted: (val) {
                if (!_isLoading) _sendMessage(val);
              },
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            icon: _isLoading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colorScheme.onPrimary,
                    ),
                  )
                : const Icon(Icons.send_rounded, size: 20),
            onPressed: _isLoading
                ? null
                : () {
                    _sendMessage(_textController.text);
                  },
          ),
        ],
      ),
    );
  }

  Future<void> _openConsentSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Care Personalization & Privacy',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'Online Care sends your message to MenoMate’s backend and the external AI provider. Earlier messages you wrote in this chat may also be sent. You can separately allow selected saved records to personalize replies.',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.secondary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 12),
                CareSharingChoices(onSaved: () => Navigator.of(context).pop()),
              ],
            ),
          ),
        );
      },
    );
  }
}

class CarePreferencesSheet extends StatefulWidget {
  final ApiService api;

  const CarePreferencesSheet({super.key, required this.api});

  @override
  State<CarePreferencesSheet> createState() => _CarePreferencesSheetState();
}

class _CarePreferencesSheetState extends State<CarePreferencesSheet> {
  final _keyController = TextEditingController();
  final _valueController = TextEditingController();
  List<CareMemoryItem> _items = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final loaded = await widget.api.fetchCareMemories();
      if (mounted) {
        setState(() {
          _items = loaded;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load saved preferences. Check your connection and try again.';
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _keyController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Saved Care Preferences',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'When you share Saved Care preferences in Care privacy, they can inform online pattern summaries. You can remove a preference anytime.',
              style: TextStyle(fontSize: 12, color: scheme.secondary),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error!,
                    style: TextStyle(color: scheme.error, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Retry'),
                  ),
                ],
              )
            else if (_items.isEmpty)
              const Text(
                'No saved Care preferences yet.',
                style: TextStyle(fontSize: 13),
              )
            else
              for (final item in _items)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.value),
                  subtitle: Text('${item.category} · ${item.key}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () async {
                      setState(() => _actionError = null);
                      try {
                        await widget.api.deleteCareMemory(item.id);
                        if (mounted) {
                          setState(() {
                            _items = _items
                                .where((m) => m.id != item.id)
                                .toList();
                          });
                        }
                      } catch (_) {
                        if (mounted) {
                          setState(() {
                            _actionError = 'Could not remove preference. Check your connection and try again.';
                          });
                        }
                      }
                    },
                  ),
                ),
            if (_actionError != null) ...[
              const SizedBox(height: 8),
              Text(
                _actionError!,
                style: TextStyle(color: scheme.error, fontSize: 12),
              ),
            ],
            const Divider(height: 20),
            TextField(
              controller: _keyController,
              decoration: const InputDecoration(
                labelText: 'Preference topic (e.g. tone)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _valueController,
              decoration: const InputDecoration(
                labelText: 'Preference (e.g. Keep answers brief)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _saving
                  ? null
                  : () async {
                      final k = _keyController.text.trim();
                      final v = _valueController.text.trim();
                      if (k.isEmpty || v.isEmpty) return;
                      setState(() {
                        _saving = true;
                        _actionError = null;
                      });
                      try {
                        final created = await widget.api.upsertCareMemory(
                          category: 'care_preference',
                          key: k,
                          value: v,
                        );
                        _keyController.clear();
                        _valueController.clear();
                        if (mounted) {
                          setState(() {
                            _items = [
                              created,
                              ..._items.where((m) => m.id != created.id),
                            ];
                          });
                        }
                      } catch (_) {
                        if (mounted) {
                          setState(() {
                            _actionError = 'Could not save preference. Check your connection and try again.';
                          });
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
              child: const Text('Save Preference'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CareConsentBanner extends StatelessWidget {
  final VoidCallback onDecline;
  final VoidCallback onConfigure;

  const _CareConsentBanner({
    required this.onDecline,
    required this.onConfigure,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Personalize MenoMate Care?',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'The external AI provider may receive your message and earlier messages you wrote in this chat. Sharing selected saved records is a separate choice.',
            style: TextStyle(fontSize: 12, color: scheme.secondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: onConfigure,
                child: const Text('Choose categories'),
              ),
              TextButton(onPressed: onDecline, child: const Text('Not now')),
            ],
          ),
        ],
      ),
    );
  }
}
