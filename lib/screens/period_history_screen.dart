import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/app_database.dart' show toIsoDate;
import '../data/sync_policy.dart';
import '../models/cycle.dart';
import '../providers/cycle_provider.dart';
import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';

typedef _PeriodDates = ({DateTime start, DateTime? end});

enum _PeriodAction { edit, remove }

class PeriodHistoryScreen extends ConsumerStatefulWidget {
  const PeriodHistoryScreen({super.key});

  @override
  ConsumerState<PeriodHistoryScreen> createState() =>
      _PeriodHistoryScreenState();
}

class _PeriodHistoryScreenState extends ConsumerState<PeriodHistoryScreen> {
  bool _saving = false;

  Future<void> _correct(
    CycleResponse cycle, {
    required bool remove,
    required bool isCurrent,
  }) async {
    if (_saving) return;
    final date = MaterialLocalizations.of(context).formatMediumDate;
    _PeriodDates? dates;
    if (remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Remove this period?'),
          content: Text(
            'Remove the period starting ${date(cycle.periodStart)}? If this is the latest start, the cycle day and forecast will use your previous recorded start again. Daily Wellness logs stay saved.',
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
      dates = await showDialog<_PeriodDates>(
        context: context,
        builder: (context) =>
            _PeriodDatesDialog(cycle: cycle, isCurrent: isCurrent),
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
            end: dates?.end == null ? null : toIsoDate(dates!.end!),
            clearEnd: dates != null && dates.end == null,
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
    final current = ref.watch(currentCycleProvider).value?.dataOrNull;
    final date = DateFormat.yMMMd();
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
            for (final cycle in records)
              _periodTile(cycle, current?.latestPeriodStart, date),
          ],
        ),
      ),
    );
  }

  Widget _periodTile(
    CycleResponse cycle,
    DateTime? currentStart,
    DateFormat date,
  ) {
    final isCurrent = DateUtils.isSameDay(currentStart, cycle.periodStart);
    final labels = [
      if (isCurrent) 'Current cycle started here',
      if (cycle.periodEnd == null)
        isCurrent ? 'Period ongoing' : 'No end date recorded',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          title: Text(
            cycle.periodEnd == null
                ? date.format(cycle.periodStart)
                : '${date.format(cycle.periodStart)} – ${date.format(cycle.periodEnd!)}',
          ),
          subtitle: labels.isEmpty ? null : Text(labels.join('\n')),
          trailing: PopupMenuButton<_PeriodAction>(
            tooltip: 'Period options',
            enabled: !_saving,
            onSelected: (action) => _correct(
              cycle,
              remove: action == _PeriodAction.remove,
              isCurrent: isCurrent,
            ),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _PeriodAction.edit,
                child: Text('Edit dates'),
              ),
              PopupMenuItem(value: _PeriodAction.remove, child: Text('Remove')),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeriodDatesDialog extends StatefulWidget {
  const _PeriodDatesDialog({required this.cycle, required this.isCurrent});
  final CycleResponse cycle;
  final bool isCurrent;

  @override
  State<_PeriodDatesDialog> createState() => _PeriodDatesDialogState();
}

class _PeriodDatesDialogState extends State<_PeriodDatesDialog> {
  late DateTime _start = DateUtils.dateOnly(widget.cycle.periodStart);
  late DateTime? _end = widget.cycle.periodEnd == null
      ? null
      : DateUtils.dateOnly(widget.cycle.periodEnd!);

  Future<void> _pick({required bool start}) async {
    final current = start ? _start : _end;
    final today = DateUtils.dateOnly(DateTime.now());
    final first = DateTime(1900);
    final initial = current?.isAfter(today) == true ? today : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: today,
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
    final endLabel = widget.isCurrent ? 'Ongoing' : 'No end date recorded';
    return AlertDialog(
      scrollable: true,
      title: const Text('Edit period dates'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('First day of bleeding'),
            subtitle: Text(date(_start)),
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: () => _pick(start: true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_end == null ? 'End date' : 'Last day of bleeding'),
            subtitle: Text(_end == null ? endLabel : date(_end!)),
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: () => _pick(start: false),
          ),
          if (_end != null)
            TextButton(
              onPressed: () => setState(() => _end = null),
              child: const Text('Clear end date'),
            ),
          if (_end?.isBefore(_start) == true)
            const Text('The last day cannot be before the first day.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _end?.isBefore(_start) == true
              ? null
              : () => Navigator.pop(context, (start: _start, end: _end)),
          child: const Text('Save dates'),
        ),
      ],
    );
  }
}
