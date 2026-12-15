import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/format.dart';
import '../../data/app_database.dart' show toIsoDate;
import '../../data/sync_policy.dart';
import '../../models/care.dart';
import '../../models/daily_log.dart' show kLoggableSymptoms;
import '../../providers/cycle_provider.dart';
import 'home_tab.dart' show showPhaseInfoSheet;

export '../../providers/cycle_provider.dart' show careServerInsightsProvider;

/// Insights: MenoMate-generated understanding, kept strictly separate
/// from Health Context (information the *user* provides — conditions,
/// medications, context live under Profile & Health, never here).
///
/// V1 sections, all backed by real local data — no placeholders:
/// - "For you today": the deterministic daily pair (same source as Home).
/// - "Understand your cycle": the server-provided phase plus the shared
///   phase explainer. Phase display only; nothing here computes phases.
/// - "Symptom patterns": logged-days-per-symptom from the user's own
///   daily-log rows (local aggregate, never interpreted as conditions).
///
/// Future categories (sexual health, fertility, menopause, hormonal
/// health, nutrition, lifestyle, condition-specific education) slot in as
/// additional sections here once real content sources exist for them.
/// Nothing in this file may invent personalized medical claims.
class InsightsTab extends ConsumerWidget {
  const InsightsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      // Transparent: the shared ThemeAtmosphereBackground painted by
      // HomeScreen shows through, like every other tab.
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          'Insights',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => context.push('/cycle-health-report'),
              icon: const Icon(Icons.summarize_outlined),
              label: const Text('Report'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            children: [
              Row(
                children: [
                  Flexible(
                    child: _buildSectionHeader('My patterns', colorScheme),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: IconButton(
                      icon: const Icon(Icons.info_outline, size: 18),
                      tooltip: 'How patterns work',
                      color: colorScheme.secondary,
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(8),
                      ),
                      onPressed: () => _showPatternsInfoSheet(context),
                    ),
                  ),
                ],
              ),
              const _LeadInsightCard(),
              const SizedBox(height: 12),
              const _SymptomPatternsCard(),
              const _PatternDetailsCard(),
              const _ServerCareInsightsCard(),
              const SizedBox(height: 20),
              _buildSectionHeader('Understand your cycle', colorScheme),
              const _PhaseCard(),
              const SizedBox(height: 12),
              const _CycleBasicsTopicCard(),
              const SizedBox(height: 20),
              _buildSectionHeader('Symptoms & health concerns', colorScheme),
              const _LearnCard(),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    String title,
    ColorScheme colorScheme, {
    bool caption = false,
  }) {
    if (caption) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4, top: 4),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
            color: colorScheme.secondary,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// Current server-provided phase plus the shared explainer entry point.
/// Display only — phase strings are never computed or reinterpreted here.
class _PhaseCard extends ConsumerWidget {
  const _PhaseCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final cycleAsync = ref.watch(currentCycleProvider);
    final phase = cycleAsync.value?.dataOrNull?.phase;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            phase == null ? 'Phase unknown yet' : formatPhaseLabel(phase),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            phase == null ? 'Log periods to see phase-based guidance here.' : 'Estimated from your logged history — phases can vary from cycle to cycle.',
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.secondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => showPhaseInfoSheet(context),
            icon: const Icon(Icons.info_outline, size: 18),
            label: const Text('About cycle phases'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(48, 48),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lead observation or concise tracking summary from local cycles & logs.
class _LeadInsightCard extends ConsumerWidget {
  const _LeadInsightCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final cyclesAsync = ref.watch(cycleListProvider);
    final patternAsync = ref.watch(localPatternSummaryProvider);
    final freqsAsync = ref.watch(symptomFrequencyProvider);

    final cyclesState = cyclesAsync.value;
    final cycles = cyclesState?.dataOrNull ?? const [];
    final p = patternAsync.value;
    final freqs = freqsAsync.value;

    String? symptomToOpen;
    ({String start, String end})? symptomWindow;
    final hasAnyHistory =
        cycles.isNotEmpty ||
        (p != null && (p.loggedDays > 0 || p.hasOlderLogs)) ||
        (freqs != null && freqs.isNotEmpty);

    if (!hasAnyHistory &&
        (cyclesAsync.isLoading ||
            patternAsync.isLoading ||
            freqsAsync.isLoading)) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colorScheme.outline),
        ),
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final cyclesConfirmed =
        !cyclesAsync.hasError &&
        (cyclesState is NoData || cyclesState is Fresh);
    final logsLoaded = p != null && !patternAsync.hasError;
    late final String title;
    late final String body;

    if (!hasAnyHistory) {
      if (cyclesConfirmed && logsLoaded) {
        title = 'No cycles or daily logs yet';
        body = 'Log your period starts and daily check-ins to surface cycle and symptom patterns here.';
      } else {
        title = 'History unavailable';
        body = 'Cycle or daily log history couldn’t load. Try again later.';
      }
    } else if (p?.cycleComparison != null &&
        p!.cycleComparison!.currentPainAvg != null &&
        p.cycleComparison!.previousPainAvg != null) {
      final c = p.cycleComparison!;
      title = 'Cycle pain comparison (Days 1\u2013${c.currentDay})';
      body =
          'Avg pain is ${c.currentPainAvg}/10 this cycle (${_comparisonRange(context, c.currentRange)}, ${c.currentPainCount}/${c.currentLogCount} logs) vs ${c.previousPainAvg}/10 last cycle (${_comparisonRange(context, c.previousRange)}, ${c.previousPainCount}/${c.previousLogCount} logs).';
    } else if (p != null &&
        p.symptomStats.isNotEmpty &&
        p.symptomStats.first.count >= 2) {
      final top = p.symptomStats.first;
      final sev = top.avgSeverity != null
          ? ' (avg severity ${top.avgSeverity!.toStringAsFixed(1)}/5)'
          : '';
      title = '${_symptomLabel(top.symptom)} logged on ${top.count} days';
      symptomToOpen = top.symptom;
      symptomWindow = p.logWindow;
      final range = p.logWindow;
      body =
          '${top.count} of ${p.loggedDays} saved log days · '
          '${_comparisonRange(context, range)}$sev.';
    } else if (p != null && p.cycleLengthSeries.length >= 2) {
      final series = p.cycleLengthSeries;
      final lastStart = DateTime.parse(series.last.startDate);
      final end = DateUtils.addDaysToDate(lastStart, series.last.days);
      final range = (start: series.first.startDate, end: toIsoDate(end));
      title = 'Time between periods';
      body =
          '${_comparisonRange(context, range)} · '
          '${series.map((e) => '${e.days}d').join(', ')} between recorded period starts.';
    } else {
      final loggedDays = p?.loggedDays;
      title = 'Tracking summary';
      body = [
        if (cyclesConfirmed || cycles.isNotEmpty)
          '${cycles.length} ${cycles.length == 1 ? 'period start' : 'period starts'}'
        else
          'Cycle history unavailable',
        if (loggedDays != null)
          '$loggedDays daily ${loggedDays == 1 ? 'entry' : 'entries'} in the last ${p!.windowDays} days'
        else if (freqs != null && freqs.isNotEmpty)
          'Saved symptoms available'
        else
          'Daily log history unavailable',
        if (p?.hasOlderLogs == true) 'Older logs are outside this view',
      ].join(' · ');
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.secondary,
              height: 1.4,
            ),
          ),
          if (symptomToOpen != null && symptomWindow != null)
            TextButton(
              onPressed: () =>
                  _showSymptomEntries(context, symptomToOpen!, symptomWindow!),
              child: const Text('View matching entries'),
            ),
        ],
      ),
    );
  }
}

void _showSymptomEntries(
  BuildContext context,
  String symptom,
  ({String start, String end}) range,
) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(localLogsInRangeProvider(range));
        final dates = [
          for (final log in (state.value ?? const []).reversed)
            if (log.symptoms.any((entry) => entry.symptomType == symptom))
              log.logDate,
        ];
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: 0.65,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                Text(
                  _symptomLabel(symptom),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(_comparisonRange(context, range)),
                if (state.isLoading)
                  const Center(child: CircularProgressIndicator())
                else if (state.hasError)
                  const Text('Saved entries are unavailable.')
                else if (dates.isEmpty)
                  const Text('No matching saved entries in this period.')
                else
                  for (final date in dates)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        DateFormat.yMMMd().format(DateTime.parse(date)),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        final router = GoRouter.of(context);
                        Navigator.of(context).pop();
                        router.push('/calendar/day?date=$date');
                      },
                    ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String _comparisonRange(
  BuildContext context,
  ({String start, String end}) range,
) {
  final dates = DateFormat.yMMMd(Localizations.localeOf(context).toString());
  final start = dates.format(DateTime.parse(range.start));
  if (range.start == range.end) return start;
  return '$start – ${dates.format(DateTime.parse(range.end))}';
}

class _TrendChart extends StatelessWidget {
  final double height;
  final List<int> values;
  final List<String> subLabels;
  final int? fixedMax;
  final Color barColor;
  final Color labelColor;

  const _TrendChart({
    required this.height,
    required this.values,
    required this.subLabels,
    this.fixedMax,
    required this.barColor,
    required this.labelColor,
  });

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final factor = scale.scale(11) / 11;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(
          constraints.maxWidth,
          values.length * 36 * factor,
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            height: height + 32 * (factor - 1),
            child: CustomPaint(
              painter: _TrendBarsPainter(
                values: values,
                subLabels: subLabels,
                fixedMax: fixedMax,
                barColor: barColor,
                labelColor: labelColor,
                textScaler: scale,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Minimal bar chart: one rounded bar per value, scaled to the max, with
/// the day count under each bar. No gridlines, no smoothing, no trend
/// line — the bars show exactly what was logged and nothing more.
class _TrendBarsPainter extends CustomPainter {
  final List<int> values;
  final List<String>? subLabels;
  final int? fixedMax;
  final Color barColor;
  final Color labelColor;
  final TextScaler textScaler;

  _TrendBarsPainter({
    required this.values,
    this.subLabels,
    this.fixedMax,
    required this.barColor,
    required this.labelColor,
    required this.textScaler,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = fixedMax ?? values.reduce((a, b) => a > b ? a : b);
    if (maxValue <= 0) return;
    final hasSub = subLabels != null && subLabels!.length == values.length;
    final labelReserve = textScaler.scale(hasSub ? 32 : 20);
    final chartHeight = size.height - labelReserve;
    final slot = size.width / values.length;
    final barWidth = (slot * 0.5).clamp(12.0, 36.0);
    final barPaint = Paint()..color = barColor.withValues(alpha: 0.85);
    for (var i = 0; i < values.length; i++) {
      final fraction = (values[i] / maxValue).clamp(0.0, 1.0);
      final barHeight = values[i] == 0
          ? 4.0
          : (chartHeight * fraction).clamp(8.0, chartHeight);
      final centerX = slot * i + slot / 2;
      final rect = RRect.fromLTRBR(
        centerX - barWidth / 2,
        chartHeight - barHeight,
        centerX + barWidth / 2,
        chartHeight,
        const Radius.circular(6),
      );
      canvas.drawRRect(rect, barPaint);
      final labelPainter = TextPainter(
        text: TextSpan(
          text: '${values[i]}',
          style: TextStyle(fontSize: 11, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout(maxWidth: slot);
      labelPainter.paint(
        canvas,
        Offset(centerX - labelPainter.width / 2, chartHeight + 3),
      );
      if (hasSub) {
        final subPainter = TextPainter(
          text: TextSpan(
            text: subLabels![i],
            style: TextStyle(
              fontSize: 9,
              color: labelColor.withValues(alpha: 0.78),
            ),
          ),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout(maxWidth: slot);
        subPainter.paint(
          canvas,
          Offset(
            centerX - subPainter.width / 2,
            chartHeight + textScaler.scale(17),
          ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendBarsPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.subLabels != subLabels ||
        oldDelegate.fixedMax != fixedMax ||
        oldDelegate.barColor != barColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.textScaler != textScaler;
  }
}

/// Most-logged symptoms: logged days per symptom type from the user's own
/// daily-log rows (local aggregate, works offline). Raw counts with
/// canonical labels — ranked, never interpreted, never diagnosed.
/// Uses [symptomFrequencyProvider] on purpose: the history summary is
/// always assembled locally with empty frequencies, so it can never feed
/// this section.
class _SymptomPatternsCard extends ConsumerWidget {
  const _SymptomPatternsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final patternAsync = ref.watch(localPatternSummaryProvider);
    final frequenciesAsync = ref.watch(symptomFrequencyProvider);

    return patternAsync.when(
      data: (pattern) {
        final stats = pattern?.symptomStats;
        final fallbackFreqs = frequenciesAsync.value;
        final entries = (stats != null && stats.isNotEmpty)
            ? [
                for (final s in stats.take(5))
                  (
                    symptom: s.symptom,
                    count: s.count,
                    avgSeverity: s.avgSeverity,
                  ),
              ]
            : (stats == null &&
                  fallbackFreqs != null &&
                  fallbackFreqs.isNotEmpty)
            ? ((fallbackFreqs.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                  .take(5)
                  .map(
                    (e) => (
                      symptom: e.key,
                      count: e.value,
                      avgSeverity: null as double?,
                    ),
                  )
                  .toList())
            : const <({String symptom, int count, double? avgSeverity})>[];

        if (entries.isEmpty) {
          return const SizedBox.shrink();
        }
        final topCount = entries.first.count;

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colorScheme.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Most frequently logged symptoms',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                if (pattern != null)
                  Text(
                    '${pattern.loggedDays} saved log days · ${_comparisonRange(context, pattern.logWindow)}',
                  ),
                const SizedBox(height: 12),
                for (final entry in entries) ...[
                  Builder(
                    builder: (context) {
                      final buckets =
                          pattern?.symptomByCycleBucket[entry.symptom];
                      String? topWindow;
                      if (buckets != null && buckets.isNotEmpty) {
                        final sortedB = buckets.entries.toList()
                          ..sort((a, b) => b.value.compareTo(a.value));
                        topWindow = sortedB.first.key;
                      }
                      final sevText = entry.avgSeverity != null
                          ? ' · avg ${entry.avgSeverity!.toStringAsFixed(1)}/5'
                          : '';
                      final windowText = topWindow != null
                          ? ' · most often $topWindow'
                          : '';
                      final ratio = topCount > 0
                          ? (entry.count / topCount).clamp(0.1, 1.0)
                          : 0.0;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _symptomLabel(entry.symptom),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                                Text(
                                  entry.count == 1
                                      ? '1 day (single entry)'
                                      : '${entry.count} days',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: entry.count == 1
                                        ? colorScheme.secondary
                                        : colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 6,
                                backgroundColor: colorScheme.primary.withValues(
                                  alpha: 0.12,
                                ),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  entry.count == 1
                                      ? colorScheme.secondary
                                      : colorScheme.primary,
                                ),
                              ),
                            ),
                            if (entry.count > 1 &&
                                (sevText.isNotEmpty ||
                                    windowText.isNotEmpty)) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Logged ${entry.count}x$sevText$windowText',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colorScheme.secondary,
                                ),
                              ),
                            ],
                            if (pattern != null)
                              TextButton(
                                onPressed: () => _showSymptomEntries(
                                  context,
                                  entry.symptom,
                                  pattern.logWindow,
                                ),
                                child: Text(
                                  'View ${_symptomLabel(entry.symptom).toLowerCase()} entries',
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                if (entries.any((e) => e.count == 1)) ...[
                  const SizedBox(height: 4),
                  Text(
                    'A single entry needs repeated entries across cycles to form a pattern.',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.secondary,
                    ),
                  ),
                ],
                if (pattern != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Missing days are never assumed symptom-free. Correlation does not prove causation.',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.secondary.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colorScheme.outline),
        ),
        child: Text(
          'Couldn\u2019t load symptom patterns.',
          style: TextStyle(fontSize: 13, color: colorScheme.secondary),
        ),
      ),
    );
  }
}

/// Deterministic educational content (no AI, no diagnoses). Static
/// explainers already present in MenoMate: cycle basics, tracking tips,
/// and when to consider talking to a clinician. Tapping a topic shows a
class _LearnSectionItem {
  final String heading;
  final String body;
  final String? trackNote;
  final String? clinicianNote;

  const _LearnSectionItem({
    required this.heading,
    required this.body,
    this.trackNote,
    this.clinicianNote,
  });
}

class _LearnTopic {
  final IconData icon;
  final String title;
  final String subtitle;
  final String intro;
  final List<_LearnSectionItem> sections;
  final String? sourceNote;

  const _LearnTopic({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.intro,
    required this.sections,
    this.sourceNote,
  });
}

/// Categorized LEARN / EXPLORE cards — each card opens a calm, medically
/// grounded detail sheet instead of crowding the main scroll view.
class _LearnCard extends StatelessWidget {
  const _LearnCard();

  static const List<_LearnTopic> _topics = [
    _LearnTopic(
      icon: Icons.track_changes_outlined,
      title: 'Common concerns',
      subtitle: 'What to track for cramps, heavy flow, PMS, and fatigue.',
      intro: 'Recording concrete details helps you and a clinician see whether symptoms follow a cycle pattern or are changing over time.',
      sections: [
        _LearnSectionItem(
          heading: 'Cramps & pelvic pain',
          body: 'Primary dysmenorrhea is caused by uterine prostaglandins and usually peaks in the first 1–3 days of bleeding.',
          trackNote: 'Pain score (0–10), cycle day, and heat/rest relief.',
          clinicianNote: 'Seek evaluation if pain stops daily activities, worsens over cycles, or occurs outside bleeding.',
        ),
        _LearnSectionItem(
          heading: 'Heavy menstrual bleeding',
          body: 'Consistently heavy bleeding can interfere with daily life and lower iron stores over time.',
          trackNote:
              'Flow intensity, number of bleeding days, and clots/fatigue.',
          clinicianNote: 'Consult a clinician if bleeding regularly lasts >7–8 days or you soak through a pad/tampon hourly for 2+ hours.',
        ),
        _LearnSectionItem(
          heading: 'PMS & mood shifts',
          body: 'Luteal-phase hormone shifts commonly coincide with irritability, low mood, bloating, or breast tenderness that ease after bleeding starts.',
          trackNote: 'Moods, bloating, sleep/fatigue, and cycle day.',
          clinicianNote: 'Discuss persistent or severe premenstrual distress (such as PMDD symptoms) with a healthcare provider.',
        ),
        _LearnSectionItem(
          heading: 'Irregular or delayed periods',
          body: 'Occasional variation is normal, especially during stress or perimenopause, while repeated cycles <21 or >35 days deserve review.',
          trackNote: 'All period start/end dates and flow changes.',
        ),
      ],
      sourceNote:
          'Based on ACOG & NHS patient education. Not a medical diagnosis.',
    ),
    _LearnTopic(
      icon: Icons.medical_information_outlined,
      title: 'Health conditions guide',
      subtitle:
          'Delayed periods, PCOS, endometriosis, fibroids, thyroid & more.',
      intro: 'These medically recognized conditions can affect menstrual patterns. MenoMate cannot diagnose conditions — use this guide to understand what observations are helpful to share with a clinician.',
      sections: [
        _LearnSectionItem(
          heading: 'Delayed or missed periods (amenorrhea / oligomenorrhea)',
          body: 'Cycles >35 days apart or missed periods can stem from stress, sudden weight/exercise changes, PCOS, thyroid disorders, high prolactin, or pregnancy (if applicable).',
          trackNote: 'Start/end dates, stress/illness notes, and accompanying symptoms.',
          clinicianNote: 'See a clinician if you miss 3+ periods in a row or cycles repeatedly exceed 35 days.',
        ),
        _LearnSectionItem(
          heading: 'PCOS (Polycystic Ovary Syndrome)',
          body: 'A common endocrine condition involving ovulatory irregularity and elevated androgen levels, often linked with infrequent/prolonged cycles, acne, or excess hair growth.',
          trackNote: 'Cycle intervals, acne, low energy, and mood patterns across 3+ months.',
          clinicianNote: 'Diagnosis requires clinical criteria, blood tests, and/or pelvic ultrasound.',
        ),
        _LearnSectionItem(
          heading: 'Endometriosis',
          body: 'Tissue similar to the uterine lining grows outside the uterus, often causing severe menstrual cramps, chronic pelvic pain, lower back pain, fatigue, or painful bowel/bladder symptoms.',
          trackNote: 'Pain scores (0–10) before/during/after bleeding and symptom severity.',
          clinicianNote: 'Discuss progressive pelvic pain or pain that disrupts work, school, or sleep.',
        ),
        _LearnSectionItem(
          heading: 'Uterine fibroids',
          body: 'Benign (non-cancerous) muscle growths in the uterus that can cause heavy or prolonged bleeding, pelvic pressure, lower back ache, or frequent urination.',
          trackNote:
              'Heavy flow days, bleeding duration, and pelvic/back pain.',
        ),
        _LearnSectionItem(
          heading: 'Thyroid & hormonal shifts',
          body: 'Both hypothyroidism (underactive) and hyperthyroidism (overactive) can alter cycle frequency and flow volume alongside fatigue, temperature sensitivity, or mood changes.',
          trackNote: 'Cycle length changes, energy/fatigue, and mood.',
        ),
        _LearnSectionItem(
          heading: 'Perimenopause transitions',
          body: 'In the years before menopause, fluctuating estrogen and fewer ovulatory cycles commonly cause irregular intervals, heavier or lighter flow, hot flashes, and sleep changes.',
          trackNote: 'Cycle-length variability, flow changes, and fatigue across 3–6 months.',
        ),
        _LearnSectionItem(
          heading: 'Iron deficiency & fatigue',
          body: 'Repeated heavy menstrual bleeding is a leading cause of low iron/anemia, causing persistent tiredness, shortness of breath, or dizziness.',
          trackNote: 'Heavy flow days alongside low energy or lightheadedness.',
        ),
      ],
      sourceNote: 'Educational summary aligned with ACOG, WHO, and NHS clinical guidance. Always consult a qualified clinician for diagnosis.',
    ),
    _LearnTopic(
      icon: Icons.health_and_safety_outlined,
      title: 'When to seek care',
      subtitle: 'Urgent warning signs that need prompt clinical attention.',
      intro: 'Do not wait for an app pattern if you experience acute or severe warning signs.',
      sections: [
        _LearnSectionItem(
          heading: 'Seek urgent / emergency care for:',
          body:
              '• Soaking through 1 or more pads/tampons every hour for 2+ consecutive hours\n'
              '• Sudden, severe, or worsening abdominal/pelvic pain\n'
              '• Fainting, severe dizziness, shortness of breath, or chest pain\n'
              '• High fever or foul-smelling discharge with pelvic pain\n'
              '• Bleeding after menopause or unexpected heavy bleeding',
        ),
      ],
      sourceNote: 'ACOG / NHS urgent warning-sign guidance.',
    ),
  ];

  void _openTopicSheet(BuildContext context, _LearnTopic topic) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (ctx, scrollController) => SafeArea(
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(topic.icon, color: scheme.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      topic.title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                topic.intro,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 16),
              for (final sec in topic.sections) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: scheme.outline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sec.heading,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        sec.body,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: scheme.secondary,
                        ),
                      ),
                      if (sec.trackNote != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'What to track: ${sec.trackNote}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                          ),
                        ),
                      ],
                      if (sec.clinicianNote != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'When to see a clinician: ${sec.clinicianNote}',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurface.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (topic.sourceNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 16),
                  child: Text(
                    topic.sourceNote!,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.secondary.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        children: [
          for (int i = 0; i < _topics.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 56,
                color: scheme.outline.withValues(alpha: 0.6),
              ),
            Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(_topics[i].icon, color: scheme.primary, size: 20),
                ),
                title: Text(
                  _topics[i].title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  _topics[i].subtitle,
                  style: TextStyle(fontSize: 12, color: scheme.secondary),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: scheme.secondary,
                ),
                onTap: () => _openTopicSheet(context, _topics[i]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Canonical backend label when known; otherwise a neutral humanization
/// of the id (underscores to spaces, capitalized). Unknown ids are shown
/// as-is in shape — never mapped to a condition or claim.
String _symptomLabel(String id) {
  for (final symptom in kLoggableSymptoms) {
    if (symptom.id == id) return symptom.label;
  }
  final words = id.replaceAll('_', ' ').trim();
  if (words.isEmpty) return id;
  return words[0].toUpperCase() + words.substring(1);
}

class _PatternDetailsCard extends ConsumerWidget {
  const _PatternDetailsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final cycles = ref.watch(cycleListProvider).value?.dataOrNull ?? const [];
    final patternAsync = ref.watch(localPatternSummaryProvider);
    final p = patternAsync.value;

    final hasCycles = cycles.isNotEmpty;
    final hasLogs = p != null && p.loggedDays > 0;
    if (!hasCycles && !hasLogs) {
      return const SizedBox.shrink();
    }

    final cycleSeries = p?.cycleLengthSeries ?? const [];
    final periodSeries = p?.periodDurationSeries ?? const [];
    final recentPains = (p != null && p.painSeries.length > 7)
        ? p.painSeries.sublist(p.painSeries.length - 7)
        : (p?.painSeries ?? const []);
    final hasHeatmap =
        p != null &&
        p.symptomByCycleBucket.values
                .expand((m) => m.values)
                .fold<int>(0, (a, b) => a + b) >=
            2;
    final hasMoods =
        p != null && p.moodCounts.values.fold<int>(0, (a, b) => a + b) >= 3;

    String shortDate(String iso) {
      final dt = DateTime.tryParse(iso);
      return dt != null ? DateFormat('M/d').format(dt) : iso;
    }

    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          title: Text(
            'Charts & pattern details',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          subtitle: Text(
            (hasLogs || cycleSeries.isNotEmpty || hasHeatmap)
                ? 'Coverage, pain breakdown, charts & heatmap'
                : 'Evidence and charts unlock as more entries are logged',
            style: TextStyle(fontSize: 12, color: colorScheme.secondary),
          ),
          children: [
            if (p != null && p.loggedDays > 0) ...[
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${(p.coverageRatio * 100).round()}%',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            '${p.loggedDays}/${p.effectiveWindowDays} active days',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colorScheme.tertiary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${p.painAboveZeroDays}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            'Pain >0 (${p.explicitZeroPainDays} at 0 · ${p.unratedPainDays} unrated)',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (cycleSeries.isNotEmpty) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Latest ${cycleSeries.length} observed cycle lengths (days, start to start)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              _TrendChart(
                height: 98,
                values: [for (final e in cycleSeries) e.days],
                subLabels: [
                  for (final e in cycleSeries) shortDate(e.startDate),
                ],
                barColor: colorScheme.tertiary,
                labelColor: colorScheme.secondary,
              ),
            ] else if (hasCycles) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Two period starts are needed to measure a cycle length.',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.secondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
            if (periodSeries.isNotEmpty) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Latest ${periodSeries.length} recorded period durations (days)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              _TrendChart(
                height: 98,
                values: [for (final e in periodSeries) e.days],
                subLabels: [
                  for (final e in periodSeries) shortDate(e.startDate),
                ],
                barColor: colorScheme.primary,
                labelColor: colorScheme.secondary,
              ),
            ],
            if (recentPains.length >= 2) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Recent pain scores (0\u201310 fixed scale · last ${recentPains.length})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              _TrendChart(
                height: 88,
                values: [for (final e in recentPains) e.pain],
                subLabels: [
                  for (final e in recentPains)
                    DateFormat('M/d').format(DateTime.parse(e.date)),
                ],
                fixedMax: 10,
                barColor: colorScheme.secondary,
                labelColor: colorScheme.secondary,
              ),
            ] else if (hasLogs) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Log pain on at least 2 days to chart your pain trend.',
                  style: TextStyle(fontSize: 12, color: colorScheme.secondary),
                ),
              ),
            ],
            if (p?.cycleComparison != null) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Same-day cycle comparison (Days 1\u2013${p!.cycleComparison!.currentDay}${p.cycleComparison!.isCurrentIncomplete ? ' · ongoing cycle' : ''})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  p.cycleComparison!.currentPainAvg != null &&
                          p.cycleComparison!.previousPainAvg != null
                      ? 'Current cycle avg pain: ${p.cycleComparison!.currentPainAvg}/10 (${p.cycleComparison!.currentPainCount} pain-rated of ${p.cycleComparison!.currentLogCount} logs) vs previous cycle: ${p.cycleComparison!.previousPainAvg}/10 (${p.cycleComparison!.previousPainCount} pain-rated of ${p.cycleComparison!.previousLogCount} logs).'
                      : 'Need pain-rated logs in both current and previous cycles through Day ${p.cycleComparison!.currentDay} to compare.',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.secondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
            if (hasHeatmap) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Symptom-by-cycle-day heatmap',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              _SymptomCycleHeatmap(
                data: p.symptomByCycleBucket,
                colorScheme: colorScheme,
              ),
            ],
            if (hasMoods) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Mood distribution',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m
                        in (p.moodCounts.entries.toList()
                          ..sort((a, b) => b.value.compareTo(a.value))))
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          '${m.key} (${m.value})',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerCareInsightsCard extends ConsumerWidget {
  const _ServerCareInsightsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(careServerInsightsProvider);
    final result = async.value;
    if (result == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    if (result.serverUnavailable) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: scheme.outline),
          ),
          child: Row(
            children: [
              Icon(Icons.cloud_off_outlined, size: 16, color: scheme.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Server insights unavailable right now.',
                  style: TextStyle(fontSize: 12, color: scheme.secondary),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Synced findings provide a period label but no date bounds to confirm
    // they describe the same observation and window as local calculations.
    final insights = result.items;
    if (insights.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: scheme.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Patterns from synced records',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Calculated from your synced account records.',
                        style: TextStyle(fontSize: 11, color: scheme.secondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.info_outline, size: 18),
                  tooltip: 'Synced pattern details',
                  color: scheme.secondary,
                  style: IconButton.styleFrom(padding: const EdgeInsets.all(8)),
                  onPressed: () =>
                      _showSyncedPatternsDetailsSheet(context, insights),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < insights.length; i++) ...[
              Text(
                _syncedInsightTitle(insights[i]),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _syncedInsightEvidence(insights[i]),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: scheme.secondary,
                ),
              ),
              if (i < insights.length - 1) const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

String _syncedSymptomName(String id) {
  switch (id) {
    case 'low_energy':
      return 'Low energy';
    case 'back_pain':
      return 'Lower back pain';
    case 'breast_tenderness':
      return 'Breast tenderness';
    case 'acne':
      return 'Acne';
    case 'sleep_difficulty':
      return 'Sleep difficulty';
    case 'appetite_change':
      return 'Appetite changes';
    case 'dizziness':
      return 'Dizziness';
    default:
      return _symptomLabel(id);
  }
}

String _humanizeInsightText(String text) {
  var result = text;
  for (final symptom in kLoggableSymptoms) {
    final label = _syncedSymptomName(symptom.id);
    result = result.replaceAll(
      RegExp(RegExp.escape(symptom.id), caseSensitive: false),
      label,
    );
  }
  return result.replaceAll('_', ' ');
}

String _syncedInsightTitle(CareInsight item) {
  final counts = item.supportingCounts;
  if (item.insightType == 'cycle_day_pattern') {
    final symRaw = counts['symptom']?.toString();
    final windowRaw = counts['cycle_day_window']?.toString();
    if (symRaw != null && windowRaw != null) {
      final sym = _syncedSymptomName(symRaw);
      final normalizedWindow = windowRaw
          .replaceFirst(
            RegExp(r'^days\s+', caseSensitive: false),
            'cycle days ',
          )
          .replaceAll('-', '–');
      return '$sym around $normalizedWindow';
    }
  }
  if (item.insightType == 'frequent_symptom' &&
      (item.title.startsWith('Most frequently logged symptom:') ||
          item.title.contains('_'))) {
    final symFromId = item.insightId.startsWith('freq_')
        ? item.insightId.substring('freq_'.length)
        : null;
    final prefix = 'Most frequently logged symptom:';
    final symFromTitle = item.title.startsWith(prefix)
        ? item.title.substring(prefix.length).trim()
        : null;
    final sym = symFromId ?? symFromTitle;
    if (sym != null && sym.isNotEmpty) {
      return '${_syncedSymptomName(sym)} logged most often';
    }
  }
  if (item.insightType == 'pain_trend' &&
      item.title == 'Pain severity compared with previous cycle') {
    return 'Pain severity vs. previous cycle';
  }
  if (item.insightType == 'mood_pain_cooccurrence' &&
      (item.title.startsWith('Mood & pain logged together:') ||
          item.title.contains('_'))) {
    final mood = counts['mood']?.toString();
    if (mood != null && mood.isNotEmpty) {
      final cleanMood = _syncedSymptomName(mood);
      return '$cleanMood logged alongside pain';
    }
  }
  if (item.title.contains('_')) {
    return _humanizeInsightText(item.title)
        .replaceAll(RegExp(r'\bdays (\d+)-(\d+)\b'), r'cycle days $1–$2');
  }
  return item.title.replaceAll(
    RegExp(r'\bdays (\d+)-(\d+)\b'),
    r'cycle days $1–$2',
  );
}

String _syncedInsightEvidence(CareInsight item) {
  final counts = item.supportingCounts;
  if (item.insightType == 'cycle_day_pattern') {
    final cyclesWith = counts['cycles_with_symptom'];
    final tracked = counts['tracked_cycles'];
    if (cyclesWith != null && tracked != null) {
      return 'Logged in $cyclesWith of $tracked tracked cycles.';
    }
  }
  if (item.insightType == 'frequent_symptom') {
    final occ = counts['occurrences'];
    final logged = counts['logged_days'];
    if (occ != null && logged != null) {
      return 'Logged on $occ of $logged logged days.';
    }
  }
  if (item.insightType == 'pain_trend') {
    final recentAvg = counts['recent_avg_pain'];
    final prevAvg = counts['prior_avg_pain'];
    final recentCount = counts['recent_count'];
    final prevCount = counts['prior_count'];
    if (recentAvg != null &&
        prevAvg != null &&
        recentCount != null &&
        prevCount != null) {
      return '$recentAvg/10 ($recentCount logs) vs $prevAvg/10 ($prevCount logs) last cycle.';
    }
  }
  if (item.insightType == 'mood_pain_cooccurrence') {
    final days = counts['cooccurring_days'];
    final avgPain = counts['avg_pain'];
    if (days != null && avgPain != null) {
      return 'Logged together on $days days (avg pain $avgPain/10).';
    }
  }
  final cleanExplanation = item.explanation.contains('_')
      ? _humanizeInsightText(item.explanation)
      : item.explanation;
  if (item.timePeriod.isNotEmpty &&
      !cleanExplanation.toLowerCase().contains(item.timePeriod.toLowerCase())) {
    return '$cleanExplanation (${item.timePeriod})';
  }
  return cleanExplanation;
}

void _showSyncedPatternsDetailsSheet(
  BuildContext context,
  List<CareInsight> insights,
) {
  final scheme = Theme.of(context).colorScheme;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.35,
        maxChildSize: 0.9,
        builder: (ctx, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Text(
              'Synced pattern details',
              style: Theme.of(ctx).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Unlogged days are never treated as symptom-free or pain-free. Missing pain scores are excluded from averages rather than counted as 0.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: scheme.secondary,
              ),
            ),
            const SizedBox(height: 16),
            for (final item in insights) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: scheme.outline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _syncedInsightTitle(item),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _humanizeInsightText(item.explanation),
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: scheme.secondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (item.timePeriod.isNotEmpty)
                          _detailChip(ctx, 'Range: ${item.timePeriod}'),
                        _detailChip(
                          ctx,
                          item.confidence.isEmpty
                              ? 'Unknown confidence'
                              : '${item.confidence[0].toUpperCase()}${item.confidence.substring(1)} confidence',
                        ),
                        if (_coverageText(item) != null)
                          _detailChip(ctx, _coverageText(item)!),
                      ],
                    ),
                    if (item.caveat != null && item.caveat!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Unlogged days & limits: ${item.caveat}',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: scheme.secondary.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

String? _coverageText(CareInsight item) {
  final comp = item.dataCompleteness;
  final logged = comp['logged_days'];
  final window = comp['window_days'];
  final ratio = comp['coverage_ratio'];
  if (logged is num && window is num && window > 0) {
    final pct = ratio is num
        ? (ratio * 100).round()
        : ((logged / window) * 100).round();
    return 'Coverage: $logged/$window days ($pct%)';
  }
  return null;
}

Widget _detailChip(BuildContext context, String label) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: scheme.outline),
    ),
    child: Text(label, style: TextStyle(fontSize: 11, color: scheme.onSurface)),
  );
}

class _CycleBasicsTopicCard extends StatelessWidget {
  const _CycleBasicsTopicCard();

  static const _cycleTopic = _LearnTopic(
    icon: Icons.loop_rounded,
    title: 'Cycle basics & phase estimates',
    subtitle: 'What a cycle is, phases, why lengths vary, and estimate limits.',
    intro: 'A menstrual cycle runs from Day 1 of bleeding to the day before your next period. Typical adult cycles commonly range from 21–35 days, and natural variation from month to month is common.',
    sections: [
      _LearnSectionItem(
        heading: 'Menstrual phase (Day 1 onward)',
        body: 'Shedding of the uterine lining when estrogen and progesterone are low. Cramps, lower back ache, and fatigue are commonly logged here.',
      ),
      _LearnSectionItem(
        heading: 'Follicular phase',
        body: 'Overlaps menstruation and continues until ovulation as rising estrogen rebuilds the uterine lining.',
      ),
      _LearnSectionItem(
        heading: 'Ovulatory phase (estimate only)',
        body: 'Estimated around ~14 days before your next expected period. Calendar phase dates cannot confirm ovulation or hormone activity without lab, ultrasound, or validated ovulation tracking.',
      ),
      _LearnSectionItem(
        heading: 'Luteal phase',
        body: 'Spans from estimated ovulation until the next period; progesterone rises and then falls, which can coincide with PMS-related symptoms.',
      ),
      _LearnSectionItem(
        heading: 'Why cycle lengths vary',
        body: 'Sleep changes, stress, illness, travel, intense exercise, and life-stage transitions can shift ovulation timing and cycle length.',
      ),
    ],
    sourceNote:
        'Grounded in ACOG & NHS menstrual cycle guidance. Informational only.',
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outline),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(_cycleTopic.icon, color: scheme.primary, size: 20),
        ),
        title: Text(
          _cycleTopic.title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          _cycleTopic.subtitle,
          style: TextStyle(fontSize: 12, color: scheme.secondary),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: scheme.secondary),
        onTap: () => const _LearnCard()._openTopicSheet(context, _cycleTopic),
      ),
    );
  }
}

class _SymptomCycleHeatmap extends StatelessWidget {
  final Map<String, Map<String, int>> data;
  final ColorScheme colorScheme;

  const _SymptomCycleHeatmap({required this.data, required this.colorScheme});

  static const _buckets = [
    'Days 1-2',
    'Days 3-5',
    'Days 6-12',
    'Days 13-16',
    'Days 17+',
  ];

  @override
  Widget build(BuildContext context) {
    final rows = data.entries.take(4).toList();
    int maxCount = 1;
    for (final r in rows) {
      for (final c in r.value.values) {
        if (c > maxCount) maxCount = c;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final factor = MediaQuery.textScalerOf(context).scale(11) / 11;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(constraints.maxWidth, 280 * factor),
            child: Column(
              children: [
                Row(
                  children: [
                    SizedBox(width: 84 * factor),
                    for (final b in _buckets)
                      Expanded(
                        child: Text(
                          b.replaceFirst('Days ', 'D'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.secondary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 84 * factor,
                          child: Text(
                            _symptomLabel(row.key),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        for (final b in _buckets)
                          Expanded(
                            child: Container(
                              height: 22 * factor,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: (row.value[b] ?? 0) > 0
                                    ? colorScheme.primary.withValues(
                                        alpha:
                                            (0.18 +
                                                    0.65 *
                                                        ((row.value[b] ?? 0) /
                                                            maxCount))
                                                .clamp(0.18, 0.85),
                                      )
                                    : colorScheme.outline.withValues(
                                        alpha: 0.2,
                                      ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                (row.value[b] ?? 0) > 0
                                    ? '${row.value[b]}'
                                    : '·',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: (row.value[b] ?? 0) > 0
                                      ? colorScheme.onSurface
                                      : colorScheme.secondary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<void> _showPatternsInfoSheet(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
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
              'How patterns work',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'On-device patterns summarize up to 90 days from your earliest recorded entry. Active-day coverage counts only days you logged; missing days are never assumed symptom-free, and unrated pain is kept separate from 0 (no pain).',
              style: TextStyle(
                fontSize: 14,
                color: scheme.secondary,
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
