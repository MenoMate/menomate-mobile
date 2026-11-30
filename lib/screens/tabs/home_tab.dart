import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/sync_policy.dart';
import '../../core/format.dart';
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

class HomeTab extends ConsumerWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        onRefresh: () => refreshAndAwaitAppData(ref),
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
                  if (cycleData.hasData &&
                      cycleData.latestPeriodStart != null) {
                    if (cycleData.isOngoing) {
                      periodStatus = 'Period in progress';
                    } else if (cycleData.latestPeriodEnd != null) {
                      final start = cycleData.latestPeriodStart!;
                      final end = cycleData.latestPeriodEnd!;
                      final endDay = DateTime(end.year, end.month, end.day);
                      final days =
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
                          'Period ended ${DateFormat('MMM d').format(endDay)} · ${formatDayCount(days, 'day')}';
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
                        // Cycle ring: Day N + server phase stay dominant.
                        // No fake 28-day default: the progress arc needs a
                        // real length. A known day still renders its labels;
                        // a fully unknown position renders an unknown state.
                        Builder(
                          builder: (context) {
                            final cycleLength =
                                cycleData.predictedCycleLength ??
                                cycleData.averageCycleLength;
                            final currentDay = cycleData.currentCycleDay;
                            if (currentDay == null) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                  horizontal: 16,
                                ),
                                child: Text(
                                  'Not enough data yet — log more periods to see your cycle ring.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colorScheme.secondary,
                                    height: 1.4,
                                  ),
                                ),
                              );
                            }
                            if (cycleLength == null) {
                              final phaseColor = MenoMateTheme.ringPhaseColor(
                                isDark: theme.brightness == Brightness.dark,
                                phase: cycleData.phase,
                              );
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 20,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      'Day $currentDay',
                                      style: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.bold,
                                        color: colorScheme.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      formatPhaseLabel(cycleData.phase),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: phaseColor,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                InteractiveCycleRing(
                                  phase: cycleData.phase,
                                  currentDay: currentDay,
                                  cycleLength: cycleLength,
                                  periodLength:
                                      cycleData.averagePeriodLength ??
                                      profileAsync
                                          .value
                                          ?.dataOrNull
                                          ?.usualPeriodDays ??
                                      5,
                                  onPhaseInfoTap: () =>
                                      showPhaseInfoSheet(context),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 12),

                        // Compact prediction line + subtle confidence suffix.
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: nextPeriodMain),
                              if (nextPeriodSuffix != null)
                                TextSpan(
                                  text: ' · $nextPeriodSuffix',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorScheme.secondary.withValues(
                                      alpha: 0.75,
                                    ),
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        // Tracked period status: quieter secondary line,
                        // smaller than Day and phase, no phase-color semantics.
                        if (periodStatus != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            periodStatus,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.secondary.withValues(
                                alpha: 0.85,
                              ),
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                        if ((cycleState is PendingSync ||
                                cycleState is ConflictState) &&
                            cycleData.predictedNextPeriod != null) ...[
                          const SizedBox(height: 4),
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
                            return _CompactCycleStatsRow(
                              avgCycleDays: cycleData.averageCycleLength,
                              usualCycleDays: usualCycle,
                              avgPeriodDays: cycleData.averagePeriodLength,
                              recordedCycles: ref
                                  .watch(cycleListProvider)
                                  .value
                                  ?.dataOrNull
                                  ?.length,
                            );
                          },
                        ),
                        const SizedBox(height: 12),

                        // Period Start / End Toggle Button
                        Builder(
                          builder: (context) {
                            // Source of truth: current cycle response from backend
                            // IF: current cycle exists AND period_start is set AND period_end is null
                            final bool isPeriodOngoing =
                                cycleData.hasData &&
                                cycleData.latestPeriodStart != null &&
                                cycleData.latestPeriodEnd == null;

                            return PeriodTrackerButton(
                              isOngoing: isPeriodOngoing,
                              // Enables the retrospective end-date correction
                              // only while a period is actually ongoing.
                              ongoingStart: isPeriodOngoing
                                  ? cycleData.latestPeriodStart
                                  : null,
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
              const DailyInsightCard(),

              const SizedBox(height: 24),

              // Section: Daily Wellness
              Text(
                'Today\'s Wellness',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              const SymptomLoggerCard(),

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

class _CompactCycleStatsRow extends StatelessWidget {
  final int? avgCycleDays;
  final int? usualCycleDays;
  final int? avgPeriodDays;
  final int? recordedCycles;

  const _CompactCycleStatsRow({
    required this.avgCycleDays,
    this.usualCycleDays,
    required this.avgPeriodDays,
    required this.recordedCycles,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final String cycleLabel = avgCycleDays != null || usualCycleDays == null
        ? 'Avg cycle'
        : 'Usual cycle';
    final int? cycleValue = avgCycleDays ?? usualCycleDays;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _stat(
          cycleLabel,
          cycleValue != null ? '${cycleValue}d' : '—',
          colorScheme,
        ),
        _stat(
          'Avg period',
          avgPeriodDays != null ? '${avgPeriodDays}d' : '—',
          colorScheme,
        ),
        _stat(
          'Recorded periods',
          recordedCycles != null ? '$recordedCycles' : '—',
          colorScheme,
        ),
      ],
    );
  }

  Widget _stat(String label, String value, ColorScheme colorScheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: colorScheme.secondary),
        ),
      ],
    );
  }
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
