import '../data/app_database.dart' show toIsoDate;
import '../models/cycle.dart';
import '../models/daily_log.dart';
import '../models/health_context.dart';

/// Formats the exact text shown in the share preview. All inputs are local.
String buildCycleHealthReport({
  required String start,
  required String end,
  required List<CycleResponse> cycles,
  required List<DailyLogResponse> logs,
  bool includeNotes = false,
  List<Medication>? medications,
  DateTime? estimatedNextPeriod,
  bool includeEstimate = false,
}) {
  final text = StringBuffer('MenoMate cycle-health report\n')
    ..writeln('Recorded dates: $start to $end (inclusive)')
    ..writeln()
    ..writeln('Recorded periods');
  final periods = cycles.where((cycle) {
    final periodStart = toIsoDate(cycle.periodStart);
    final periodEnd = toIsoDate(cycle.periodEnd ?? cycle.periodStart);
    return periodStart.compareTo(end) <= 0 && periodEnd.compareTo(start) >= 0;
  }).toList()..sort((a, b) => a.periodStart.compareTo(b.periodStart));
  if (periods.isEmpty) {
    text.writeln('No saved period dates in this range.');
  }
  for (final cycle in periods) {
    final periodStart = toIsoDate(cycle.periodStart);
    final periodEnd = cycle.periodEnd;
    if (periodEnd == null) {
      text.writeln('$periodStart • End date not logged');
      continue;
    }
    final endDate = toIsoDate(periodEnd);
    final startsEarlier = periodStart.compareTo(start) < 0;
    final endsLater = endDate.compareTo(end) > 0;
    text.writeln(
      [
        '${startsEarlier ? start : periodStart} to ${endsLater ? end : endDate}',
        if (startsEarlier) 'started before range',
        if (endsLater) 'ended after range',
      ].join(' · '),
    );
  }

  text
    ..writeln()
    ..writeln('Daily logs');
  final labels = {
    for (final symptom in kLoggableSymptoms) symptom.id: symptom.label,
  };
  final daily =
      logs
          .where(
            (log) =>
                log.logDate.compareTo(start) >= 0 &&
                log.logDate.compareTo(end) <= 0,
          )
          .toList()
        ..sort((a, b) => a.logDate.compareTo(b.logDate));
  if (daily.isEmpty) {
    text.writeln('No saved daily logs in this range.');
  }
  for (final log in daily) {
    final flow = log.flow;
    final notes = log.notes;
    final values = [
      if (flow != null) 'Flow: $flow',
      if (log.pain != null) 'Pain: ${log.pain}/10',
      if (log.dailyImpact case final impact?) 'Daily impact: ${impact.label}',
      if (log.symptoms.isNotEmpty)
        'Symptoms: ${log.symptoms.map((item) => labels[item.symptomType] ?? item.symptomType.replaceAll('_', ' ')).join(', ')}',
    ];
    final hasNotes = includeNotes && notes != null && notes.trim().isNotEmpty;
    text
      ..writeln()
      ..writeln(log.logDate);
    if (values.isNotEmpty || !hasNotes) {
      text.writeln(
        values.isEmpty ? 'No report fields logged' : values.join(' · '),
      );
    }
    if (hasNotes) text.writeln('Notes: ${notes.trim()}');
  }

  if (medications != null) {
    text
      ..writeln()
      ..writeln('Current saved medication list (outside the date filter)');
    if (medications.isEmpty) {
      text.writeln('No medications saved on this device.');
    }
    for (final medication in medications) {
      text.writeln(
        '${medication.name} (${medication.isActive ? 'active' : 'inactive'})',
      );
    }
  }
  if (includeEstimate) {
    text
      ..writeln()
      ..writeln('Current estimate (separate from recorded periods)');
    text.writeln(
      estimatedNextPeriod == null
          ? 'No upcoming estimate available on this device.'
          : 'Estimated next period: ${toIsoDate(estimatedNextPeriod)}',
    );
  }
  return text.toString().trimRight();
}
