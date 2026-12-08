import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_database.dart' show toIsoDate;
import '../data/sync_policy.dart';
import '../models/cycle.dart';
import '../providers/cycle_provider.dart';
import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';
import '../widgets/records_section.dart';

class PeriodHistoryScreen extends ConsumerStatefulWidget {
  const PeriodHistoryScreen({super.key});

  @override
  ConsumerState<PeriodHistoryScreen> createState() =>
      _PeriodHistoryScreenState();
}

class _PeriodHistoryScreenState extends ConsumerState<PeriodHistoryScreen> {
  bool _saving = false;

  Future<void> _correct(CycleResponse cycle, {required bool remove}) async {
    if (_saving) return;
    final date = MaterialLocalizations.of(context).formatMediumDate;
    DateTimeRange? dates;
    if (remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Remove this period?'),
          content: Text(
            'This removes the period starting ${date(cycle.periodStart)}. Daily Wellness logs are kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove period'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    } else {
      dates = await showDialog<DateTimeRange>(
        context: context,
        builder: (context) => _PeriodDatesDialog(cycle: cycle),
      );
      if (dates == null) return;
    }

    if (!mounted || ref.read(currentUserIdProvider) != cycle.userId) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(cycleRepositoryProvider)
          .correctPeriod(
            cycle.userId,
            cycle.id,
            localOnly: ref.read(isOfflineTrackingProvider),
            remove: remove,
            start: dates == null ? null : toIsoDate(dates.start),
            end: dates == null || cycle.periodEnd == null
                ? null
                : toIsoDate(dates.end),
          );
      if (!mounted) return;
      refreshAllAppData(ref);
      _message(remove ? 'Period removed.' : 'Period dates updated.');
    } on NetworkUnavailable {
      if (mounted) {
        _message('Connect to the internet to change this synced record.');
      }
    } on ApiError catch (error) {
      if (mounted) _message(error.message);
    } catch (_) {
      if (mounted) _message('Could not update this period. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final cycles = ref.watch(cycleListProvider);
    final records = cycles.value?.dataOrNull ?? const <CycleResponse>[];
    final date = MaterialLocalizations.of(context).formatMediumDate;
    return Scaffold(
      appBar: AppBar(title: const Text('Period history')),
      body: RefreshIndicator(
        onRefresh: () => refreshAndAwaitAppData(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (_saving)
              const LinearProgressIndicator(semanticsLabel: 'Updating period'),
            if (records.isEmpty)
              if (cycles.isLoading)
                const Center(child: CircularProgressIndicator())
              else if (cycles.hasError || cycles.value is Unavailable)
                const Text('Could not load period history. Pull to refresh.')
              else
                const Text('No periods recorded yet.'),
            for (final cycle in records) ...[
              RecordsSection(
                title: date(cycle.periodStart),
                description: cycle.periodEnd == null
                    ? 'No end date recorded'
                    : 'Ended ${date(cycle.periodEnd!)}',
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.edit_calendar_outlined),
                        label: const Text('Edit dates'),
                        onPressed: _saving
                            ? null
                            : () => _correct(cycle, remove: false),
                      ),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => _correct(cycle, remove: true),
                        child: const Text('Remove'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class _PeriodDatesDialog extends StatefulWidget {
  const _PeriodDatesDialog({required this.cycle});
  final CycleResponse cycle;

  @override
  State<_PeriodDatesDialog> createState() => _PeriodDatesDialogState();
}

class _PeriodDatesDialogState extends State<_PeriodDatesDialog> {
  late DateTime _start = DateUtils.dateOnly(widget.cycle.periodStart);
  late DateTime? _end = widget.cycle.periodEnd == null
      ? null
      : DateUtils.dateOnly(widget.cycle.periodEnd!);

  Future<void> _pick({required bool start}) async {
    final current = start ? _start : _end!;
    final today = DateUtils.dateOnly(DateTime.now());
    final last = start && _end != null && _end!.isBefore(today) ? _end! : today;
    final first = start ? DateTime(1900) : _start;
    final initial = current.isAfter(last) ? last : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first.isAfter(last) ? last : first,
      lastDate: last,
      helpText: start ? 'Period start date' : 'Period end date',
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context).formatMediumDate;
    return AlertDialog(
      scrollable: true,
      title: const Text('Edit period dates'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            onPressed: () => _pick(start: true),
            child: Text('Start: ${date(_start)}'),
          ),
          if (_end case final end?)
            TextButton(
              onPressed: () => _pick(start: false),
              child: Text('End: ${date(end)}'),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            DateTimeRange(start: _start, end: _end ?? _start),
          ),
          child: const Text('Save dates'),
        ),
      ],
    );
  }
}
