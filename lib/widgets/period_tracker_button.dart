import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/app_database.dart';
import '../data/sync_policy.dart';
import '../providers/cycle_provider.dart';
import '../providers/data_providers.dart';
import '../providers/notification_provider.dart';
import '../providers/offline_mode_provider.dart';

class PeriodTrackerButton extends ConsumerStatefulWidget {
  final bool isOngoing;

  /// Start of the currently ongoing period, if known. Enables the
  /// retrospective end-date correction (never inferred: the user picks it).
  final DateTime? ongoingStart;

  /// Runs when a period start is saved, including a pending local save.
  final VoidCallback? onStartSaved;
  final bool startAlreadyConfirmed;

  const PeriodTrackerButton({
    super.key,
    required this.isOngoing,
    this.ongoingStart,
    this.onStartSaved,
    this.startAlreadyConfirmed = false,
  });

  @override
  ConsumerState<PeriodTrackerButton> createState() =>
      _PeriodTrackerButtonState();
}

class _PeriodTrackerButtonState extends ConsumerState<PeriodTrackerButton> {
  bool _isLoading = false;

  Future<void> _togglePeriod() async {
    if (!widget.isOngoing) {
      final today = DateTime.now();
      if (!widget.startAlreadyConfirmed) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Start a new period?'),
            content: Text(
              'Record ${DateFormat.yMMMd().format(today)} as the first day?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Confirm start'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }
      await _submitStart(toIsoDate(today));
      return;
    }
    await _submitEnd(toIsoDate(DateTime.now()), isToday: true);
  }

  Future<void> _submitStart(String isoDate) async {
    setState(() {
      _isLoading = true;
    });

    try {
      final userId = ref.read(currentUserIdProvider);
      final offline = ref.read(isOfflineTrackingProvider);
      if (userId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Sign in or continue offline to log your period.'),
            ),
          );
        }
        return;
      }

      final repo = ref.read(cycleRepositoryProvider);
      final result = await repo.startPeriod(
        userId,
        isoDate,
        localOnly: offline,
      );

      if (result is! Unavailable) {
        await ref
            .read(notificationPrefsProvider.notifier)
            .cancelPeriodRemindersOnPeriodStart();
      }
      refreshAllAppData(ref);

      if (mounted) {
        const base = 'Period marked as started today.';
        final message = switch (result) {
          PendingSync() => '$base Will sync when you\'re online.',
          ConflictState(message: final m) => '$base Needs review: $m',
          Unavailable(message: final m) => m,
          _ => base,
        };
        final isError = result is ConflictState || result is Unavailable;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: isError
                ? Theme.of(context).colorScheme.error
                : null,
            duration: const Duration(seconds: 2),
          ),
        );
        if (result is! Unavailable) widget.onStartSaved?.call();
      }
    } catch (e) {
      debugPrint('Error updating period: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Couldn\'t update your period: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Ends the ongoing period on a user-chosen date. The same local row is
  /// updated (never a duplicate); sync follows the existing pending flow.
  Future<void> _submitEnd(String isoDate, {required bool isToday}) async {
    setState(() {
      _isLoading = true;
    });

    try {
      final userId = ref.read(currentUserIdProvider);
      final offline = ref.read(isOfflineTrackingProvider);
      if (userId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Sign in or continue offline to log your period.'),
            ),
          );
        }
        return;
      }

      // Local-first: the action is stored immediately and pushed when
      // reachable, so an offline tap is never lost.
      final repo = ref.read(cycleRepositoryProvider);
      final result = await repo.endOngoingPeriod(
        userId,
        isoDate,
        localOnly: offline,
      );

      refreshAllAppData(ref);

      if (mounted) {
        final base = isToday
            ? 'Period marked as ended today.'
            : 'Period ended ${DateFormat('MMM d').format(DateTime.parse(isoDate))} recorded.';
        final message = switch (result) {
          PendingSync() => '$base Will sync when you\'re online.',
          ConflictState(message: final m) => '$base Needs review: $m',
          Unavailable(message: final m) => m,
          _ => base,
        };
        final isError = result is ConflictState || result is Unavailable;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: isError
                ? Theme.of(context).colorScheme.error
                : null,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error updating period: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Couldn\'t update your period: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Retrospective correction: the user explicitly picks the actual past
  /// end date. Bounded to [periodStart, today]: never before the start,
  /// never in the future, never inferred.
  Future<void> _pickHistoricalEnd() async {
    final start = widget.ongoingStart;
    if (start == null) return;
    final startDay = DateTime(start.year, start.month, start.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: today.isBefore(startDay) ? startDay : today,
      firstDate: startDay,
      lastDate: today,
      helpText: 'When did your period end?',
    );
    if (picked == null || !mounted) return;
    final pickedDay = DateTime(picked.year, picked.month, picked.day);
    await _submitEnd(
      toIsoDate(pickedDay),
      isToday: pickedDay.isAtSameMomentAs(today),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: double.infinity,
          child: widget.isOngoing
              ? ElevatedButton.icon(
                  onPressed: _isLoading ? null : _togglePeriod,
                  icon: _isLoading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        )
                      : const Icon(Icons.stop_circle_rounded),
                  label: const Text(
                    'Log Period Ended Today',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                    foregroundColor: Theme.of(context)
                        .colorScheme
                        .onPrimaryContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                )
              : OutlinedButton.icon(
                  onPressed: _isLoading ? null : _togglePeriod,
                  icon: _isLoading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        )
                      : Icon(
                          Icons.water_drop_outlined,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  label: Text(
                    'Log Period Started Today',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.65),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
        ),
        if (widget.isOngoing && widget.ongoingStart != null)
          TextButton(
            onPressed: _isLoading ? null : _pickHistoricalEnd,
            child: const Text('Forgot to log when it ended?'),
          ),
      ],
    );
  }
}
