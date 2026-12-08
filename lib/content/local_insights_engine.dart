import '../data/app_database.dart' show isoDayDifference, parseIsoDate, toIsoDate;
import '../models/cycle.dart';
import '../models/daily_log.dart';

/// Shared local analytics contract (parity-tested against backend `pattern_engine.py`).
///
/// Strict rules:
/// - Missing logs or null pain values are NEVER imputed as 0 or symptom-free.
/// - Observed cycle lengths = start-to-start intervals between observed starts
///   filtered to 15..90 days (mirrors `calculate_cycle_lengths`), latest 6 in
///   chronological order.
/// - Period durations = `period_end - period_start + 1` for ended periods only,
///   latest 6 in chronological order.
/// - Tracking coverage starts from the user's actual earliest tracking date
///   within the 90-day window.
class LocalPatternSummary {
  final int windowDays;
  final ({String start, String end}) logWindow;
  final List<int> observedCycleLengths;
  final List<({String startDate, int days})> cycleLengthSeries;
  final List<int> recordedPeriodLengths;
  final List<({String startDate, int days})> periodDurationSeries;
  final List<({String date, int pain})> painSeries;
  final List<({String symptom, int count, double? avgSeverity})> symptomStats;
  final Map<String, Map<String, int>> symptomByCycleBucket;
  final Map<String, int> moodCounts;
  final ({
    int currentDay,
    ({String start, String end}) currentRange,
    ({String start, String end}) previousRange,
    double? currentPainAvg,
    double? previousPainAvg,
    int currentLogCount,
    int previousLogCount,
    int currentPainCount,
    int previousPainCount,
    bool isCurrentIncomplete,
  })?
  cycleComparison;
  final int loggedDays;
  final bool hasOlderLogs;
  final int effectiveWindowDays;
  final double coverageRatio;
  final int painLoggedDays;
  final int painAboveZeroDays;
  final int explicitZeroPainDays;
  final int unratedPainDays;
  final int unratedSymptomCount;

  const LocalPatternSummary({
    required this.windowDays,
    required this.logWindow,
    required this.observedCycleLengths,
    required this.cycleLengthSeries,
    required this.recordedPeriodLengths,
    required this.periodDurationSeries,
    required this.painSeries,
    required this.symptomStats,
    required this.symptomByCycleBucket,
    required this.moodCounts,
    required this.cycleComparison,
    required this.loggedDays,
    required this.hasOlderLogs,
    required this.effectiveWindowDays,
    required this.coverageRatio,
    required this.painLoggedDays,
    required this.painAboveZeroDays,
    required this.explicitZeroPainDays,
    required this.unratedPainDays,
    required this.unratedSymptomCount,
  });
}

String cycleDayBucketFor(int cycleDay) {
  if (cycleDay <= 2) return 'Days 1-2';
  if (cycleDay <= 5) return 'Days 3-5';
  if (cycleDay <= 12) return 'Days 6-12';
  if (cycleDay <= 16) return 'Days 13-16';
  return 'Days 17+';
}

List<T> _latestChronological<T>(List<T> items, int maxCount) {
  if (items.length <= maxCount) return List<T>.unmodifiable(items);
  return List<T>.unmodifiable(items.sublist(items.length - maxCount));
}

LocalPatternSummary computeLocalPatterns({
  required List<CycleResponse> cycles,
  required List<DailyLogResponse> logs,
  required DateTime today,
  int windowDays = 90,
  bool hasOlderLogs = false,
}) {
  final todayIsoStr = toIsoDate(today);
  final observedCycles = cycles
      .where((c) => toIsoDate(c.periodStart).compareTo(todayIsoStr) <= 0)
      .toList()
    ..sort((a, b) => a.periodStart.compareTo(b.periodStart));

  // Start-to-start cycle lengths (15..90 days)
  final allCycleSeries = <({String startDate, int days})>[];
  for (var i = 0; i < observedCycles.length - 1; i++) {
    final startIso = toIsoDate(observedCycles[i].periodStart);
    final delta = isoDayDifference(
      startIso,
      toIsoDate(observedCycles[i + 1].periodStart),
    );
    if (delta >= 15 && delta <= 90) {
      allCycleSeries.add((startDate: startIso, days: delta));
    }
  }
  final latestCycleSeries = _latestChronological(allCycleSeries, 6);

  // Recorded period durations (ended periods only)
  final allPeriodSeries = <({String startDate, int days})>[
    for (final c in observedCycles)
      if (c.periodLengthDays != null && c.periodLengthDays! > 0)
        (startDate: toIsoDate(c.periodStart), days: c.periodLengthDays!),
  ];
  final latestPeriodSeries = _latestChronological(allPeriodSeries, 6);

  final cutoff = DateTime(today.year, today.month, today.day - (windowDays - 1));
  final cutoffIso = toIsoDate(cutoff);
  final windowLogs = logs
      .where(
        (l) =>
            l.logDate.compareTo(cutoffIso) >= 0 &&
            l.logDate.compareTo(todayIsoStr) <= 0,
      )
      .toList()
    ..sort((a, b) => a.logDate.compareTo(b.logDate));

  // Effective tracking window from actual earliest record in [cutoff, today]
  final candidateStarts = <String>[
    for (final c in observedCycles)
      if (toIsoDate(c.periodStart).compareTo(cutoffIso) >= 0)
        toIsoDate(c.periodStart),
    for (final l in windowLogs) l.logDate,
  ];
  var effectiveWindowDays = 0;
  if (candidateStarts.isNotEmpty) {
    candidateStarts.sort();
    final actualStart = candidateStarts.first;
    final span = isoDayDifference(actualStart, todayIsoStr) + 1;
    effectiveWindowDays = span.clamp(1, windowDays);
  }

  final coverageRatio = effectiveWindowDays > 0
      ? double.parse(
          (windowLogs.length / effectiveWindowDays).toStringAsFixed(2),
        )
      : 0.0;

  final painSeries = <({String date, int pain})>[];
  var painAboveZeroDays = 0;
  var explicitZeroPainDays = 0;
  var unratedSymptomCount = 0;
  final symCounts = <String, int>{};
  final symSevs = <String, List<int>>{};
  final moodCounts = <String, int>{};
  final rawHeatmap = <String, Map<String, int>>{};

  int? cycleDayForIso(String logIso) {
    if (observedCycles.isEmpty) return null;
    CycleResponse? matched;
    for (final c in observedCycles) {
      if (toIsoDate(c.periodStart).compareTo(logIso) <= 0) {
        matched = c;
      } else {
        break;
      }
    }
    if (matched == null) return null;
    return isoDayDifference(toIsoDate(matched.periodStart), logIso) + 1;
  }

  for (final l in windowLogs) {
    if (l.pain != null) {
      painSeries.add((date: l.logDate, pain: l.pain!));
      if (l.pain! > 0) {
        painAboveZeroDays++;
      } else if (l.pain == 0) {
        explicitZeroPainDays++;
      }
    }
    for (final m in l.mood ?? const <String>[]) {
      moodCounts[m] = (moodCounts[m] ?? 0) + 1;
    }
    final cDay = cycleDayForIso(l.logDate);
    final bucket = cDay != null ? cycleDayBucketFor(cDay) : null;
    for (final s in l.symptoms) {
      symCounts[s.symptomType] = (symCounts[s.symptomType] ?? 0) + 1;
      if (s.severity > 0) {
        symSevs.putIfAbsent(s.symptomType, () => []).add(s.severity);
      } else {
        unratedSymptomCount++;
      }
      if (bucket != null) {
        rawHeatmap.putIfAbsent(s.symptomType, () => {});
        rawHeatmap[s.symptomType]![bucket] =
            (rawHeatmap[s.symptomType]![bucket] ?? 0) + 1;
      }
    }
  }

  // Deterministic sort: highest count first, alphabetical tie-breaker.
  final sortedSyms = symCounts.entries.toList()
    ..sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });

  final symptomStats = [
    for (final e in sortedSyms)
      (
        symptom: e.key,
        count: e.value,
        avgSeverity: symSevs[e.key] != null && symSevs[e.key]!.isNotEmpty
            ? double.parse(
                (symSevs[e.key]!.reduce((a, b) => a + b) /
                        symSevs[e.key]!.length)
                    .toStringAsFixed(1),
              )
            : null,
      ),
  ];

  // Top 4 most frequent symptoms in the 90-day window (deterministic order).
  final orderedHeatmap = <String, Map<String, int>>{};
  for (final e in sortedSyms) {
    final buckets = rawHeatmap[e.key];
    if (buckets != null && buckets.isNotEmpty) {
      orderedHeatmap[e.key] = buckets;
      if (orderedHeatmap.length >= 4) break;
    }
  }

  // Current vs previous cycle comparison at the same cycle day (1..currentDay)
  ({
    int currentDay,
    ({String start, String end}) currentRange,
    ({String start, String end}) previousRange,
    double? currentPainAvg,
    double? previousPainAvg,
    int currentLogCount,
    int previousLogCount,
    int currentPainCount,
    int previousPainCount,
    bool isCurrentIncomplete,
  })?
  comparison;
  if (observedCycles.length >= 2) {
    final curCycle = observedCycles.last;
    final prevCycle = observedCycles[observedCycles.length - 2];
    final curStart = toIsoDate(curCycle.periodStart);
    final prevStart = toIsoDate(prevCycle.periodStart);
    final elapsedDays = isoDayDifference(curStart, todayIsoStr) + 1;
    final previousDays = isoDayDifference(prevStart, curStart);
    // The previous cycle has no observations beyond its next period start.
    final curDay = elapsedDays < previousDays ? elapsedDays : previousDays;
    if (curDay >= 1) {
      final currentStart = parseIsoDate(curStart);
      final currentEndIso = toIsoDate(
        DateTime(currentStart.year, currentStart.month, currentStart.day + curDay - 1),
      );
      final prevCutoffDate = parseIsoDate(prevStart);
      final prevEndIso = toIsoDate(
        DateTime(
          prevCutoffDate.year,
          prevCutoffDate.month,
          prevCutoffDate.day + curDay - 1,
        ),
      );
      final curLogs = windowLogs
          .where(
            (l) =>
                l.logDate.compareTo(curStart) >= 0 &&
                l.logDate.compareTo(currentEndIso) <= 0,
          )
          .toList();
      final prevLogs = windowLogs
          .where(
            (l) =>
                l.logDate.compareTo(prevStart) >= 0 &&
                l.logDate.compareTo(prevEndIso) <= 0 &&
                l.logDate.compareTo(curStart) < 0,
          )
          .toList();
      final curPains = [
        for (final l in curLogs)
          if (l.pain != null) l.pain!,
      ];
      final prevPains = [
        for (final l in prevLogs)
          if (l.pain != null) l.pain!,
      ];
      comparison = (
        currentDay: curDay,
        currentRange: (
          start: curStart.compareTo(cutoffIso) < 0 ? cutoffIso : curStart,
          end: currentEndIso,
        ),
        previousRange: (
          start: prevStart.compareTo(cutoffIso) < 0 ? cutoffIso : prevStart,
          end: prevEndIso,
        ),
        currentPainAvg: curPains.isNotEmpty
            ? double.parse(
                (curPains.reduce((a, b) => a + b) / curPains.length)
                    .toStringAsFixed(1),
              )
            : null,
        previousPainAvg: prevPains.isNotEmpty
            ? double.parse(
                (prevPains.reduce((a, b) => a + b) / prevPains.length)
                    .toStringAsFixed(1),
              )
            : null,
        currentLogCount: curLogs.length,
        previousLogCount: prevLogs.length,
        currentPainCount: curPains.length,
        previousPainCount: prevPains.length,
        isCurrentIncomplete: curCycle.periodEnd == null,
      );
    }
  }

  return LocalPatternSummary(
    windowDays: windowDays,
    logWindow: (start: cutoffIso, end: todayIsoStr),
    observedCycleLengths: [for (final e in latestCycleSeries) e.days],
    cycleLengthSeries: latestCycleSeries,
    recordedPeriodLengths: [for (final e in latestPeriodSeries) e.days],
    periodDurationSeries: latestPeriodSeries,
    painSeries: painSeries,
    symptomStats: symptomStats,
    symptomByCycleBucket: orderedHeatmap,
    moodCounts: moodCounts,
    cycleComparison: comparison,
    loggedDays: windowLogs.length,
    hasOlderLogs: hasOlderLogs,
    effectiveWindowDays: effectiveWindowDays,
    coverageRatio: coverageRatio,
    painLoggedDays: painSeries.length,
    painAboveZeroDays: painAboveZeroDays,
    explicitZeroPainDays: explicitZeroPainDays,
    unratedPainDays: windowLogs.length - painSeries.length,
    unratedSymptomCount: unratedSymptomCount,
  );
}
