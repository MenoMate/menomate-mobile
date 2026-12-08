import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/notification_provider.dart';
import '../services/notification_service.dart';

class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen>
    with WidgetsBindingObserver {
  bool? _notificationsEnabled;
  bool _exactTiming = true;
  List<int>? _scheduledIds;
  int _statusRequest = 0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_refreshStatus);
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refreshStatus(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _update(ref.read(notificationPrefsProvider.notifier).syncNow());
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    if (!mounted) return;
    final request = ++_statusRequest;
    final service = ref.read(notificationServiceProvider);
    final enabled = await service.notificationsEnabled();
    final exact = await service.canScheduleExactAlarms();
    final ids = await service.pendingNotificationIds();
    if (mounted && request == _statusRequest) {
      setState(() {
        _notificationsEnabled = enabled;
        _exactTiming = exact;
        _scheduledIds = ids;
      });
    }
  }

  Future<void> _update(Future<void> action) async {
    await action;
    await _refreshStatus();
  }

  Future<void> _pickTime({
    required TimeOfDay initial,
    required Future<void> Function(int, int) save,
  }) async {
    final time = await showTimePicker(context: context, initialTime: initial);
    if (mounted && time != null) {
      await _update(save(time.hour, time.minute));
    }
  }

  Widget _group(List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(notificationPrefsProvider);
    final notifier = ref.read(notificationPrefsProvider.notifier);
    final active = prefs.dailyCheckInEnabled || prefs.periodReminderEnabled;
    final blocked = !(_notificationsEnabled ?? !prefs.permissionDenied);
    final dailyTime = TimeOfDay(
      hour: prefs.dailyHour,
      minute: prefs.dailyMinute,
    );
    final periodTime = TimeOfDay(
      hour: prefs.periodHour,
      minute: prefs.periodMinute,
    );
    final dailyScheduled = _scheduledIds?.contains(
      NotificationService.dailyCheckInId,
    );
    final periodScheduled = _scheduledIds?.any(
      (id) =>
          id >= NotificationService.periodReminderBaseId &&
          id <
              NotificationService.periodReminderBaseId +
                  NotificationService.maxPeriodReminderIds,
    );
    final showBlocked = blocked && (active || prefs.permissionDenied);

    return Scaffold(
      appBar: AppBar(title: const Text('Reminders & Notifications')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (showBlocked)
                _group([
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.notifications_off_outlined),
                    title: Text('Notifications are off'),
                    subtitle: Text(
                      'To receive reminders, turn on MenoMate notifications in your phone’s settings.',
                    ),
                  ),
                ]),
              if (active && !blocked && !_exactTiming)
                _group([
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.schedule_outlined),
                    title: Text('Reminders may arrive late'),
                    subtitle: Text(
                      'Android can delay reminders when exact timing is off.',
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await ref
                          .read(notificationServiceProvider)
                          .requestExactAlarmsPermission();
                      if (mounted) await _update(notifier.syncNow());
                    },
                    child: const Text('Allow exact timing'),
                  ),
                ]),
              _group([
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Discreet reminders'),
                  subtitle: const Text(
                    'Use general wording so notifications do not mention periods or symptoms.',
                  ),
                  value: prefs.discreetReminders,
                  onChanged: (value) =>
                      _update(notifier.setDiscreetReminders(value)),
                ),
              ]),
              const SizedBox(height: 16),
              _group([
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Daily check-in'),
                  subtitle:
                      !prefs.dailyCheckInEnabled ||
                          blocked ||
                          dailyScheduled == null
                      ? null
                      : Text(
                          dailyScheduled
                              ? 'Scheduled on this device'
                              : 'No reminder is scheduled yet',
                        ),
                  value: prefs.dailyCheckInEnabled,
                  onChanged: (value) =>
                      _update(notifier.setDailyCheckInEnabled(value)),
                ),
                if (prefs.dailyCheckInEnabled) ...[
                  TextButton.icon(
                    onPressed: () => _pickTime(
                      initial: dailyTime,
                      save: notifier.setDailyTime,
                    ),
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      ['Time', dailyTime.format(context)].join(' · '),
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Skip if already logged today'),
                    value: prefs.skipIfLoggedToday,
                    onChanged: (value) =>
                        _update(notifier.setSkipIfLoggedToday(value)),
                  ),
                ],
              ]),
              const SizedBox(height: 12),
              _group([
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Upcoming period'),
                  subtitle:
                      !prefs.periodReminderEnabled ||
                          blocked ||
                          periodScheduled == null
                      ? null
                      : Text(
                          periodScheduled
                              ? 'Scheduled on this device'
                              : 'No upcoming reminder is scheduled.',
                        ),
                  value: prefs.periodReminderEnabled,
                  onChanged: (value) =>
                      _update(notifier.setPeriodReminderEnabled(value)),
                ),
                if (prefs.periodReminderEnabled) ...[
                  const Text('Days before estimated start'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final days in NotificationService.allowedLeadDays)
                        ChoiceChip(
                          label: Text('$days'),
                          selected: prefs.periodLeadDays == days,
                          onSelected: (_) =>
                              _update(notifier.setPeriodLeadDays(days)),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final mode in PeriodReminderMode.values)
                        ChoiceChip(
                          label: Text(
                            mode == PeriodReminderMode.oneShot
                                ? 'Once'
                                : 'Daily until estimated start',
                          ),
                          selected: prefs.periodMode == mode,
                          onSelected: (_) =>
                              _update(notifier.setPeriodMode(mode)),
                        ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: () => _pickTime(
                      initial: periodTime,
                      save: notifier.setPeriodTime,
                    ),
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      ['Time', periodTime.format(context)].join(' · '),
                    ),
                  ),
                ],
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
