import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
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
            'This removes the period that started ${date(cycle.periodStart)}. '
            '${isCurrent ? 'Your cycle day and forecast will be recalculated. ' : ''}'
            'Your Daily Wellness logs stay saved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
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
    final currentStart = current?.currentCycleDay == null
        ? null
        : current?.latestPeriodStart;
    CycleResponse? currentPeriod;
    final pastByYear = <int, List<CycleResponse>>{};
    for (final cycle in records) {
      if (DateUtils.isSameDay(currentStart, cycle.periodStart)) {
        currentPeriod = cycle;
      } else {
        pastByYear.putIfAbsent(cycle.periodStart.year, () => []).add(cycle);
      }
    }
    final theme = Theme.of(context);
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
            if (currentPeriod != null) ...[
              _sectionHeading('Current cycle'),
              Card(
                margin: const EdgeInsets.only(bottom: 24),
                color: theme.brightness == Brightness.dark
                    ? MenoMateTheme.starrySurfaceRose
                    : theme.colorScheme.surface,
                child: _periodTile(currentPeriod, isCurrent: true),
              ),
            ],
            for (final group in pastByYear.entries) ...[
              _sectionHeading(DateFormat.y().format(DateTime(group.key))),
              Card(
                margin: const EdgeInsets.only(bottom: 20),
                child: Column(
                  children: [
                    for (var i = 0; i < group.value.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: theme.colorScheme.outline,
                        ),
                      _periodTile(group.value[i], isCurrent: false),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionHeading(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(label, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }

  Widget _periodTile(CycleResponse cycle, {required bool isCurrent}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final end = cycle.periodEnd;
    final status = end == null
        ? (isCurrent ? 'Ongoing' : 'No end date recorded')
        : (isCurrent ? 'Bleeding ended' : null);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      onTap: _saving
          ? null
          : () => _correct(cycle, remove: false, isCurrent: isCurrent),
      leading: isCurrent
          ? CircleAvatar(
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
              child: const Icon(Icons.water_drop_outlined, size: 20),
            )
          : null,
      title: Text(
        _dateRange(cycle, includeYear: isCurrent),
        style: theme.textTheme.titleMedium,
      ),
      subtitle: status == null
          ? null
          : Text(
              status,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.secondary,
              ),
            ),
      trailing: PopupMenuButton<_PeriodAction>(
        tooltip: 'Period options',
        enabled: !_saving,
        onSelected: (action) => _correct(
          cycle,
          remove: action == _PeriodAction.remove,
          isCurrent: isCurrent,
        ),
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _PeriodAction.edit,
            child: Text(
              'Edit dates',
              style: TextStyle(color: MenoMateTheme.interactionColor(isDark)),
            ),
          ),
          PopupMenuItem(
            value: _PeriodAction.remove,
            child: Text('Remove', style: TextStyle(color: colors.error)),
          ),
        ],
      ),
    );
  }

  String _dateRange(CycleResponse cycle, {required bool includeYear}) {
    final start = cycle.periodStart;
    final end = cycle.periodEnd;
    final short = DateFormat('d MMM');
    final full = DateFormat('d MMM y');
    if (end == null || DateUtils.isSameDay(start, end)) {
      return (includeYear ? full : short).format(start);
    }
    if (start.year != end.year) {
      return '${full.format(start)} – ${full.format(end)}';
    }
    final first = start.month == end.month
        ? DateFormat.d().format(start)
        : short.format(start);
    final last = (includeYear ? full : short).format(end);
    return start.month == end.month ? '$first–$last' : '$first – $last';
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
