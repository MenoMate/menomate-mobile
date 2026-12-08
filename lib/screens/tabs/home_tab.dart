import '../../core/format.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/sync_policy.dart';
import '../../core/theme.dart';
import '../../providers/profile_provider.dart';
import '../../providers/cycle_provider.dart';
import '../../widgets/offline_banner.dart';
import '../../widgets/guest_adoption_card.dart';
import '../../widgets/symptom_logger_card.dart';
import '../../widgets/wearable_entry_card.dart';
import '../../widgets/period_tracker_button.dart';
import '../../widgets/interactive_cycle_ring.dart';
import '../../widgets/daily_insight_card.dart';
import '../../widgets/menomate_logo.dart';
import '../../providers/logo_variant_provider.dart';

String _greetingForHour(int hour) {
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

class HomeTab extends ConsumerStatefulWidget {
  const HomeTab({super.key});

  @override
  ConsumerState<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends ConsumerState<HomeTab> {
  int _insightRefresh = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final profileAsync = ref.watch(profileProvider);
    final cycleAsync = ref.watch(currentCycleProvider);

    return Scaffold(
      // Transparent: the shared ThemeAtmosphereBackground painted by
      // HomeScreen shows through; tab content cards stay opaque.
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        // Root tab: never show a back arrow here. Detail screens pushed
        // from Home carry their own (automatic) back affordance.
        automaticallyImplyLeading: false,
        title: profileAsync.when(
          data: (profileState) {
            final profile = profileState.dataOrNull;
            final now = DateTime.now();
            final greeting = _greetingForHour(now.hour);
            final dateStr = DateFormat('EEE, MMM d, yyyy').format(now);
            return Row(
              children: [
                // Home greeting logo is FIXED brand identity (standard
                // circle) and never follows the launcher-icon selector in
                // Settings. See docs/launcher_icon.md.
                const MenoMateLogo(size: 34, variant: AppLogoVariant.standard),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$greeting, ${profile?.name ?? "MenoMate User"}',
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        dateStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.secondary,
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
          loading: () => Text(
            'MenoMate',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
          error: (_, _) => Text(
            'MenoMate',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () {
          setState(() => _insightRefresh++);
          return refreshAndAwaitAppData(ref);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const GuestAdoptionCard(),
              // Current Cycle Overview Card
              cycleAsync.when(
                data: (cycleState) {
                  if (cycleState is Unavailable) {
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colorScheme.outline),
                      ),
                      child: Center(
                        child: Text(
                          'Couldn\'t load cycle data. Check your connection and pull to refresh.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colorScheme.secondary),
                        ),
                      ),
                    );
                  }
                  final cycleData = cycleState.dataOrNull;
                  if (cycleData == null) {
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colorScheme.outline),
                      ),
                      child: Center(
                        child: Text(
                          'No cycle data available. Log your period to begin.',
                          style: TextStyle(color: colorScheme.secondary),
                        ),
                      ),
                    );
                  }

                  // Predict text — Rule J: display backend results, no client date math.
                  // Rule F: never show negative countdown.
                  // Hierarchy: one compact primary line; confidence is a
                  // subtle secondary suffix, never equal-weight text.
                  // Confidence is server-provided and optional: unknown
                  // sentinels render as no suffix rather than jargon such as
                  // "None confidence".
                  String? confidenceSuffix(String conf) {
                    final c = conf.trim().toLowerCase();
                    if (c.isEmpty ||
                        c == 'none' ||
                        c == 'unknown' ||
                        c == 'insufficient_data') {
                      return null;
                    }
                    return '${conf.trim()} confidence';
                  }

                  String nextPeriodMain = 'Log cycles to calculate prediction';
                  String? nextPeriodSuffix;
                  if (cycleData.predictionSource == 'user_logged' &&
                      cycleData.latestPeriodStart != null) {
                    // Recorded user entry, not a forecast: plain recorded
                    // wording with no confidence suffix.
                    final loggedStr = DateFormat('MMM d')
                        .format(cycleData.latestPeriodStart!);
                    final daysLeft = cycleData.daysUntilNextPeriod;
                    if (daysLeft == null || daysLeft <= 0) {
                      nextPeriodMain = 'Logged period for $loggedStr';
                    } else {
                      nextPeriodMain =
                          'Logged period starting $loggedStr (in ~$daysLeft days)';
                    }
                  } else if (cycleData.predictedNextPeriod != null) {
                    final nextDateStr = DateFormat('MMM d')
                        .format(cycleData.predictedNextPeriod!);
                    final daysLeft = cycleData.daysUntilNextPeriod;
                    final status = cycleData.predictionStatus;
                    final conf = cycleData.predictionConfidence;
                    if (daysLeft == null) {
                      nextPeriodMain = 'Expected around $nextDateStr';
                      nextPeriodSuffix = confidenceSuffix(conf);
                    } else if (status == 'awaiting_next_start') {
                      nextPeriodMain =
                          'Expected around $nextDateStr — Log your next period when it starts';
                    } else if (daysLeft <= 0 || status == 'today') {
                      // Backend clamps passed predictions to 0; treat as today/expected.
                      nextPeriodMain = 'Next period: $nextDateStr (today)';
                      nextPeriodSuffix = confidenceSuffix(conf);
                    } else {
                      nextPeriodMain =
                          'Next period: $nextDateStr (in ~$daysLeft days)';
                      nextPeriodSuffix = confidenceSuffix(conf);
                    }
                  }

                  // Tracked period/bleeding status. Intentionally separate from
                  // the backend cycle-phase classification in the ring above:
                  // this line reports only whether the user's logged period
                  // is ongoing or has ended, from stored start/end facts.
                  // It derives no phase, prediction, or confidence.
                  String? periodStatus;
                  int? lastPeriodDays;
                  if (cycleData.hasData &&
                      cycleData.latestPeriodStart != null) {
                    if (cycleData.isOngoing) {
                      periodStatus = 'Period in progress';
                    } else if (cycleData.latestPeriodEnd != null) {
                      final start = cycleData.latestPeriodStart!;
                      final end = cycleData.latestPeriodEnd!;
                      final endDay = DateTime(end.year, end.month, end.day);
                      lastPeriodDays =
                          DateTime.utc(end.year, end.month, end.day)
                              .difference(
                                DateTime.utc(
                                  start.year,
                                  start.month,
                                  start.day,
                                ),
                              )
                              .inDays +
                          1;
                      periodStatus =
                          'Last period ended ${DateFormat('MMM d').format(endDay)}';
                    }
                  }

                  return Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      // The cycle card is menstrual home: neutral white in
                      // light mode, faint dusty-rose navy in dark mode.
                      color: theme.brightness == Brightness.dark
                          ? MenoMateTheme.starrySurfaceRose
                          : colorScheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colorScheme.outline),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.symmetric(
                      vertical: 20,
                      horizontal: 16,
                    ),
                    child: Column(
                      children: [
                        SyncStatusChip(state: cycleState),
                        PeriodTrackerButton(
                          isOngoing: cycleData.isOngoing,
                          ongoingStart: cycleData.isOngoing
                              ? cycleData.latestPeriodStart
                              : null,
                        ),
                        const SizedBox(height: 12),
                        if (cycleData.currentCycleDay case final day?)
                          InteractiveCycleRing(
                            phase: cycleData.phase,
                            currentDay: day,
                            cycleLength:
                                cycleState is PendingSync ||
                                    cycleState is ConflictState
                                ? 0
                                : cycleData.predictedCycleLength ?? 0,
                            periodLength:
                                cycleData.averagePeriodLength ??
                                profileAsync
                                    .value
                                    ?.dataOrNull
                                    ?.usualPeriodDays ??
                                5,
                            onPhaseInfoTap: () => showPhaseInfoSheet(context),
                          )
                        else
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              'Log a period start to see your cycle day.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        const SizedBox(height: 14),

                        // Separated Next-period estimate vs Last recorded period.
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.03,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: colorScheme.outline.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Icon(
                                      Icons.event_outlined,
                                      size: 15,
                                      color: colorScheme.tertiary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          cycleData.predictionSource ==
                                                  'user_logged'
                                              ? 'Logged next period'
                                              : 'Next-period estimate',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: colorScheme.secondary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text.rich(
                                          TextSpan(
                                            children: [
                                              TextSpan(text: nextPeriodMain),
                                              if (nextPeriodSuffix != null)
                                                TextSpan(
                                                  text: ' · $nextPeriodSuffix',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: colorScheme.secondary
                                                        .withValues(alpha: 0.8),
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: colorScheme.onSurface,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (cycleData.predictedNextPeriod != null &&
                                  cycleData.predictionSource != 'user_logged')
                                TextButton(
                                  onPressed: () => showModalBottomSheet<void>(
                                    context: context,
                                    showDragHandle: true,
                                    builder: (context) => SafeArea(
                                      child: SingleChildScrollView(
                                        padding: const EdgeInsets.fromLTRB(
                                          24,
                                          0,
                                          24,
                                          24,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Why this estimate?',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleLarge,
                                            ),
                                            const SizedBox(height: 8),
                                            Text(switch (cycleData
                                                .predictionSource) {
                                              'usual_cycle' => 'Based on the usual cycle length you entered in Settings.',
                                              'history' => 'Based on the time between your recorded period starts.',
                                              _ => 'The source of this estimate is unavailable.',
                                            }),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: const Text('Why this estimate?'),
                                ),
                              if (periodStatus != null) ...[
                                Divider(
                                  height: 16,
                                  color: colorScheme.outline.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Icon(
                                        Icons.water_drop_outlined,
                                        size: 15,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            cycleData.isOngoing
                                                ? 'Current period'
                                                : 'Last recorded period',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: colorScheme.secondary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          if (cycleData.currentCycleDay !=
                                                  null &&
                                              cycleData.latestPeriodStart !=
                                                  null)
                                            Text(
                                              'Cycle started ${DateFormat.MMMd().format(cycleData.latestPeriodStart!)}',
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          Text(
                                            periodStatus,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: colorScheme.onSurface,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        if ((cycleState is PendingSync ||
                                cycleState is ConflictState) &&
                            cycleData.predictedNextPeriod != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Forecast may update after local period changes sync.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.secondary.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),

                        Builder(
                          builder: (context) {
                            final profile = profileAsync.value?.dataOrNull;
                            final usualCycle =
                                profile?.usualCycleDays ??
                                (cycleData.predictionSource == 'usual_cycle'
                                    ? cycleData.predictedCycleLength
                                    : null);
                            return _CycleDetailsExpander(
                              avgCycleDays: cycleData.averageCycleLength,
                              usualCycleDays: usualCycle,
                              avgPeriodDays: cycleData.averagePeriodLength,
                              lastPeriodDays: lastPeriodDays,
                              isOngoing: cycleData.isOngoing,
                              recordedCycles: ref
                                  .watch(cycleListProvider)
                                  .value
                                  ?.dataOrNull
                                  ?.length,
                            );
                          },
                        ),
                      ],
                    ),
                  );
                },
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32.0),
                    child: CircularProgressIndicator(),
                  ),
                ),
                error: (err, _) {
                  debugPrint('HomeTab cycle load error: $err');
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colorScheme.outline),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Couldn\u2019t load your cycle overview right now.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colorScheme.secondary),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => ref.invalidate(currentCycleProvider),
                          icon: const Icon(Icons.refresh, size: 16),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  );
                },
              ),

              const SizedBox(height: 20),

              const SymptomLoggerCard(),
              const SizedBox(height: 24),

              // Daily Insight: one glanceable section, matching the
              // sibling section headers below.
              Text(
                'Today\'s Insight',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              DailyInsightCard(key: ValueKey(_insightRefresh)),

              const SizedBox(height: 24),

              // Section: Wearable Device
              Text(
                'MenoMate Wearable',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              const WearableEntryCard(),

              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

class _CycleDetailsExpander extends StatelessWidget {
  final int? avgCycleDays;
  final int? usualCycleDays;
  final int? avgPeriodDays;
  final int? lastPeriodDays;
  final bool isOngoing;
  final int? recordedCycles;

  const _CycleDetailsExpander({
    required this.avgCycleDays,
    this.usualCycleDays,
    required this.avgPeriodDays,
    this.lastPeriodDays,
    this.isOngoing = false,
    required this.recordedCycles,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.outline.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  'Cycle details',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.info_outline, size: 17),
                tooltip: 'About cycle stats',
                color: colorScheme.secondary,
                style: IconButton.styleFrom(padding: const EdgeInsets.all(8)),
                onPressed: () => _showCycleDetailsInfoSheet(context),
              ),
            ],
          ),
          subtitle: Text(
            'Usual baseline, observed averages & recorded history',
            style: TextStyle(fontSize: 11, color: colorScheme.secondary),
          ),
          children: [
            _detailRow(
              label: 'Observed cycle average',
              caption: 'From your logged period starts',
              value: avgCycleDays != null
                  ? '${avgCycleDays}d'
                  : 'Not enough history',
              colorScheme: colorScheme,
            ),
            const SizedBox(height: 8),
            _detailRow(
              label: 'User-entered usual cycle',
              caption: 'Baseline preference from Settings',
              value: usualCycleDays != null ? '${usualCycleDays}d' : 'Not set',
              colorScheme: colorScheme,
            ),
            const SizedBox(height: 8),
            _detailRow(
              label: 'Observed period average',
              value: avgPeriodDays != null ? '${avgPeriodDays}d' : '—',
              colorScheme: colorScheme,
            ),
            const SizedBox(height: 8),
            _detailRow(
              label: 'Last period duration',
              value: lastPeriodDays != null
                  ? formatDayCount(lastPeriodDays!, 'day')
                  : (isOngoing ? 'In progress' : '—'),
              colorScheme: colorScheme,
            ),
            const SizedBox(height: 8),
            _detailRow(
              label: 'Recorded periods',
              value: recordedCycles != null ? '$recordedCycles' : '—',
              colorScheme: colorScheme,
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow({
    required String label,
    String? caption,
    required String value,
    required ColorScheme colorScheme,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurface,
                ),
              ),
              if (caption != null)
                Text(
                  caption,
                  style: TextStyle(fontSize: 11, color: colorScheme.secondary),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

Future<void> _showCycleDetailsInfoSheet(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'About cycle stats',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Observed cycle average and observed period average are calculated strictly from your recorded period dates. User-entered usual cycle is the baseline you set in Settings and is used only when fewer than two completed cycles are recorded.',
              style: TextStyle(
                fontSize: 14,
                color: colorScheme.secondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Calm explainer for the cycle-phase label.
Future<void> showPhaseInfoSheet(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'About cycle phases',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Your phase is estimated from your logged history. '
              'Phases can vary from cycle to cycle — treat them as '
              'context, not a diagnosis.',
              style: TextStyle(
                fontSize: 14,
                color: colorScheme.secondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'If something feels off, consider talking to a clinician you trust.',
              style: TextStyle(
                fontSize: 14,
                color: colorScheme.secondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
