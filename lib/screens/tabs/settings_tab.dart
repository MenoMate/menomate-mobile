import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/app_database.dart' show OfflineAdoptionCounts;
import '../../data/sync_policy.dart';
import '../../models/health_context.dart';
import '../../models/profile.dart';
import '../../providers/care_consent_provider.dart';
import '../../providers/cycle_provider.dart';
import '../../providers/data_providers.dart';
import '../../providers/health_providers.dart';
import '../../providers/notification_provider.dart';
import '../../providers/offline_mode_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/notification_service.dart';

class SettingsTab extends ConsumerStatefulWidget {
  const SettingsTab({super.key});

  @override
  ConsumerState<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<SettingsTab> {
  String _selectedUnits = 'metric';
  String? _lastAppliedProfileKey;
  bool _isAdopting = false;

  void _initFields(Profile? profile) {
    if (profile == null) return;
    final key = '${profile.userId}:${profile.units}';
    if (_lastAppliedProfileKey == key) return;
    _selectedUnits = (profile.units?.toLowerCase() == 'imperial')
        ? 'imperial'
        : 'metric';
    _lastAppliedProfileKey = key;
  }

  Future<void> _saveUnits(String units) async {
    setState(() => _selectedUnits = units);
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    try {
      await ref.read(profileRepositoryProvider).saveProfile(userId, {
        'units': units,
      }, localOnly: ref.read(isOfflineTrackingProvider));
      refreshAllAppData(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Units updated to ${units == 'imperial' ? 'Imperial (°F)' : 'Metric (°C)'}.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      // Keep local dropdown value; next sync or save will retry.
    }
  }

  Future<void> _adoptOfflineData() async {
    if (_isAdopting) return;
    setState(() => _isAdopting = true);
    try {
      final counts = await adoptOfflineDataIntoAccount(ref);
      if (!mounted) return;
      final parts = _adoptionParts(counts);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Your offline data (${parts.join(' · ')}) is now part of this account.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn\'t move your offline data right now.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAdopting = false);
    }
  }

  Future<void> _dismissAdoption() async {
    final authId = ref.read(authUserIdProvider);
    if (authId != null) {
      await ref.read(offlineModeProvider.notifier).declineAdoption(authId);
    }
    ref.invalidate(offlineAdoptionProvider);
  }

  Future<void> _confirmAndSignOut() async {
    bool unsynced = false;
    try {
      unsynced = await ref
          .read(appDatabaseProvider)
          .hasUnsyncedData(userId: ref.read(authUserIdProvider));
    } catch (_) {
      unsynced = false;
    }
    if (!mounted) return;
    if (unsynced) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Unsynced changes on this device'),
          content: const Text(
            'Some of your recent changes have not synced yet. Logging out now may discard them. Reconnect and let the app sync first, or stay signed in.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Stay signed in'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Log out anyway'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }
    await signOutAndClearLocalData(ref);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final interaction = MenoMateTheme.interactionColor(
      theme.brightness == Brightness.dark,
    );
    final profileAsync = ref.watch(profileProvider);
    final themeMode = ref.watch(themeModeProvider);
    final offline = ref.watch(isOfflineTrackingProvider);
    final adoption = ref.watch(offlineAdoptionProvider).value;
    final conditionsAsync = ref.watch(conditionsProvider);
    final medicationsAsync = ref.watch(medicationsProvider);
    final consent = ref.watch(careConsentProvider);
    final notifPrefs = ref.watch(notificationPrefsProvider);

    final profile = profileAsync.value?.dataOrNull;
    final accountName = profile?.name?.trim();
    final accountInitial = (accountName != null && accountName.isNotEmpty)
        ? accountName[0].toUpperCase()
        : null;

    profileAsync.whenData((profileState) {
      _initFields(profileState.dataOrNull);
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          'Settings',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // --- 1. ACCOUNT ---
                _buildSectionHeader('ACCOUNT', colorScheme),
                if (offline)
                  _GroupedCard(
                    colorScheme: colorScheme,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.cloud_off_outlined,
                                size: 20,
                                color: colorScheme.secondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Using MenoMate without an account',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Your tracking data is stored only on this device. Sign in later to sync it across devices.',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.secondary,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              onPressed: () => context.push('/login'),
                              child: const Text('Sign In / Create Account'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  _GroupedCard(
                    colorScheme: colorScheme,
                    child: Column(
                      children: [
                        ListTile(
                          leading: CircleAvatar(
                            radius: 20,
                            backgroundColor: colorScheme.primaryContainer,
                            child: accountInitial != null
                                ? Text(
                                    accountInitial,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.onPrimaryContainer,
                                    ),
                                  )
                                : Icon(
                                    Icons.person_outline,
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                          ),
                          title: Text(
                            (accountName != null && accountName.isNotEmpty)
                                ? accountName
                                : 'MenoMate User',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: Text(
                            profileAsync.value is PendingSync
                                ? 'Signed in — local changes pending sync'
                                : profileAsync.value is Cached
                                ? 'Signed in — offline or cached'
                                : 'Signed in',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.secondary,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: colorScheme.secondary,
                          ),
                          onTap: () => context.push('/profile'),
                        ),
                        Divider(
                          height: 1,
                          indent: 56,
                          color: colorScheme.outline.withValues(alpha: 0.5),
                        ),
                        ListTile(
                          leading: const Icon(
                            Icons.logout,
                            color: Colors.redAccent,
                          ),
                          title: const Text(
                            'Sign Out',
                            style: TextStyle(
                              color: Colors.redAccent,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: _confirmAndSignOut,
                        ),
                      ],
                    ),
                  ),
                  if (adoption != null) ...[
                    const SizedBox(height: 12),
                    _GroupedCard(
                      colorScheme: colorScheme,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Local records saved on this device',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _adoptionDescription(adoption),
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.secondary,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _isAdopting
                                    ? null
                                    : _adoptOfflineData,
                                child: _isAdopting
                                    ? const SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text('Sync to this account'),
                              ),
                            ),
                            SizedBox(
                              width: double.infinity,
                              child: TextButton(
                                onPressed: _isAdopting
                                    ? null
                                    : _dismissAdoption,
                                child: const Text('Dismiss'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 20),

                // --- 2. CYCLE & TRACKING ---
                _buildSectionHeader('CYCLE & TRACKING', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: ListTile(
                    leading: Icon(
                      Icons.repeat_rounded,
                      color: colorScheme.primary,
                    ),
                    title: const Text(
                      'Cycle baseline',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      _baselineSubtitle(profile),
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.secondary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: colorScheme.secondary,
                    ),
                    onTap: () => context.push('/settings/cycle-baseline'),
                  ),
                ),
                const SizedBox(height: 20),

                // --- 3. APP PREFERENCES ---
                _buildSectionHeader('APP PREFERENCES', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'Appearance',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _ThemeOptionButton(
                                label: 'Light',
                                icon: Icons.light_mode_outlined,
                                selected: themeMode == ThemeMode.light,
                                interaction: interaction,
                                secondary: colorScheme.secondary,
                                onTap: () {
                                  if (themeMode != ThemeMode.light) {
                                    ref
                                        .read(themeModeProvider.notifier)
                                        .toggleTheme(false);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: _ThemeOptionButton(
                                label: 'Dark',
                                icon: Icons.dark_mode_outlined,
                                selected: themeMode == ThemeMode.dark,
                                interaction: interaction,
                                secondary: colorScheme.secondary,
                                onTap: () {
                                  if (themeMode != ThemeMode.dark) {
                                    ref
                                        .read(themeModeProvider.notifier)
                                        .toggleTheme(true);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Wrap(
                            spacing: 12,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                'Measurement units',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              DropdownButton<String>(
                                isExpanded: true,
                                value: _selectedUnits,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'metric',
                                    child: Text(
                                      'Metric (°C)',
                                      style: TextStyle(fontSize: 14),
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'imperial',
                                    child: Text(
                                      'Imperial (°F)',
                                      style: TextStyle(fontSize: 14),
                                    ),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val != null) _saveUnits(val);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // --- 4. NOTIFICATIONS ---
                _buildSectionHeader('REMINDERS', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: ListTile(
                    leading: Icon(
                      Icons.notifications_outlined,
                      color: colorScheme.primary,
                    ),
                    title: const Text(
                      'Reminders & notifications',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      _notificationSummary(notifPrefs),
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.secondary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: colorScheme.secondary,
                    ),
                    onTap: () => context.push('/settings/notifications'),
                  ),
                ),
                const SizedBox(height: 20),

                // --- 5. HEALTH CONTEXT ---
                _buildSectionHeader('HEALTH CONTEXT', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.healing_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text(
                          'Health conditions',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          _conditionsSubtitle(conditionsAsync),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.secondary,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colorScheme.secondary,
                        ),
                        onTap: () => context.push('/profile/health/conditions'),
                      ),
                      Divider(
                        height: 1,
                        indent: 56,
                        color: colorScheme.outline.withValues(alpha: 0.5),
                      ),
                      ListTile(
                        leading: Icon(
                          Icons.medication_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text(
                          'Medications & treatments',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          _medicationsSubtitle(medicationsAsync),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.secondary,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colorScheme.secondary,
                        ),
                        onTap: () =>
                            context.push('/profile/health/medications'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // --- 6. PRIVACY & DATA ---
                _buildSectionHeader('PRIVACY & DATA', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: ListTile(
                    leading: Icon(
                      Icons.privacy_tip_outlined,
                      color: colorScheme.primary,
                    ),
                    title: const Text(
                      'Care personalization & data',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      consent.consentGranted
                          ? '${consent.allowedCategories.length} data categories shared with Care'
                          : 'General guidance only · Personal history not shared',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.secondary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: colorScheme.secondary,
                    ),
                    onTap: () => context.push('/settings/privacy'),
                  ),
                ),
                const SizedBox(height: 20),

                // --- 7. HELP & SUPPORT ---
                _buildSectionHeader('HELP & SUPPORT', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: const Column(
                    children: [
                      _HelpEntry(
                        title: 'How does syncing work?',
                        body: 'When signed in, MenoMate saves each entry on this device first, then sends it to your account. If the connection drops, entries wait safely and sync later — nothing is lost.',
                      ),
                      _HelpEntry(
                        title: 'About using MenoMate without an account',
                        body: 'You can track periods, symptoms, and wellness without an account. Everything stays on this device. Sign in later to move it into an account — only ever with your explicit choice.',
                      ),
                      _HelpEntry(
                        title: 'Are predictions certain?',
                        body: 'No. Dates and phases are estimates based on your logged history and can vary from cycle to cycle. Treat them as context, not a diagnosis — and talk to a clinician you trust if something feels off.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // --- 8. ABOUT ---
                _buildSectionHeader('ABOUT', colorScheme),
                _GroupedCard(
                  colorScheme: colorScheme,
                  child: ListTile(
                    leading: Icon(
                      Icons.info_outline_rounded,
                      color: colorScheme.primary,
                    ),
                    title: const Text(
                      'MenoMate',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      'Version 1.0.0 · Understand your cycle. Support yourself.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.secondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 36),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _baselineSubtitle(Profile? profile) {
    if (profile == null) return 'User-provided starting values';
    final parts = <String>[];
    if (profile.usualCycleDays != null) {
      parts.add('${profile.usualCycleDays}d cycle');
    }
    if (profile.usualPeriodDays != null) {
      parts.add('${profile.usualPeriodDays}d period');
    }
    if (parts.isEmpty) return 'Not set · User-provided starting values';
    return '${parts.join(' · ')} (starting values)';
  }

  String _notificationSummary(NotificationPreferences prefs) {
    String fmt(int h, int m) {
      final p = h >= 12 ? 'PM' : 'AM';
      final h12 = h % 12 == 0 ? 12 : h % 12;
      return '$h12:${m.toString().padLeft(2, '0')} $p';
    }

    final parts = <String>[];
    if (prefs.dailyCheckInEnabled) {
      parts.add('Daily ${fmt(prefs.dailyHour, prefs.dailyMinute)}');
    }
    if (prefs.periodReminderEnabled) {
      parts.add('Period ${prefs.periodLeadDays}d before');
    }
    if (parts.isEmpty) return 'Reminders off';
    return parts.join(' · ');
  }

  List<String> _adoptionParts(OfflineAdoptionCounts counts) {
    return <String>[
      if (counts.cycles > 0)
        '${counts.cycles} ${counts.cycles == 1 ? 'period' : 'periods'}',
      if (counts.logs > 0)
        '${counts.logs} ${counts.logs == 1 ? 'daily log' : 'daily logs'}',
      if (counts.conditions > 0)
        '${counts.conditions} ${counts.conditions == 1 ? 'condition' : 'conditions'}',
      if (counts.medications > 0)
        '${counts.medications} ${counts.medications == 1 ? 'medication' : 'medications'}',
      if (counts.healthContext) 'health details',
    ];
  }

  String _adoptionDescription(OfflineAdoptionCounts counts) {
    return 'You have ${_adoptionParts(counts).join(' and ')} on this device from offline use. Move them into this account? Your offline display preferences will reset to this account\u2019s settings.';
  }

  String _conditionsSubtitle(
    AsyncValue<DataState<List<HealthCondition>>> asyncVal,
  ) {
    return asyncVal.maybeWhen(
      data: (state) {
        final list = state.dataOrNull?.where((c) => c.isActive).toList() ?? [];
        if (list.isEmpty) return 'No conditions added · Tap to add';
        if (list.length == 1) return list.first.displayLabel;
        return '${list.length} active conditions';
      },
      orElse: () => 'Tap to manage',
    );
  }

  String _medicationsSubtitle(
    AsyncValue<DataState<List<Medication>>> asyncVal,
  ) {
    return asyncVal.maybeWhen(
      data: (state) {
        final list = state.dataOrNull?.where((m) => m.isActive).toList() ?? [];
        if (list.isEmpty) return 'No medications added · Tap to add';
        if (list.length == 1) return list.first.name;
        return '${list.length} active medications';
      },
      orElse: () => 'Tap to manage',
    );
  }

  Widget _buildSectionHeader(String title, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: colorScheme.secondary,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _GroupedCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final Widget child;

  const _GroupedCard({required this.colorScheme, required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _ThemeOptionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color interaction;
  final Color secondary;
  final VoidCallback onTap;

  const _ThemeOptionButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.interaction,
    required this.secondary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? interaction.withValues(alpha: 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: selected ? interaction : secondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected ? interaction : secondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HelpEntry extends StatelessWidget {
  final String title;
  final String body;

  const _HelpEntry({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExpansionTile(
      title: Text(
        title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text(
          body,
          style: TextStyle(
            fontSize: 13,
            color: colorScheme.secondary,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}
