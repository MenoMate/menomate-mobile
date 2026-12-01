/// Offline Daily Insight content and daily rotation.
class InsightPiece {
  final String body;
  final String? sourceName;
  final String? sourceType;
  final String? sourceId;
  final bool showAttribution;
  final String? attributionLabel;

  const InsightPiece({
    required this.body,
    this.sourceName,
    this.sourceType,
    this.sourceId,
    this.showAttribution = false,
    this.attributionLabel,
  });
}

/// The two complementary slides served together for one context.
class InsightPair {
  final InsightPiece insight;
  final InsightPiece action;

  const InsightPair({required this.insight, required this.action});
}

/// Deterministic insight context: the complete input a resolution needs.
///
/// The notifier builds this from already-available cycle facts; the local
/// selector below consumes it. A future optional AI enrichment provider
/// would consume exactly this object and return an [InsightPair] — the UI
/// only ever sees [InsightPair], so such a layer plugs in without touching
/// widget code. No AI is implemented here: the local library stays the
/// authoritative fallback and works fully offline.
class InsightInput {
  final bool hasData;
  final String phase;
  final int? menstrualDay;

  const InsightInput({
    required this.hasData,
    required this.phase,
    this.menstrualDay,
  });
}

/// Contexts the selector distinguishes. Menstrual day comes from the
/// server-provided cycle day while bleeding; it is read, never computed.
enum InsightContext {
  menstrualEarly,
  menstrualLate,
  menstrualUnknown,
  follicular,
  ovulation,
  luteal,
  noData,
}

const _periodPain = 'https://www.nhs.uk/symptoms/period-pain/';
const _phases = 'https://www.ncbi.nlm.nih.gov/books/NBK500020/';
const _food = 'https://medlineplus.gov/ency/article/002470.htm';

const _heat = InsightPair(
  insight: InsightPiece(
    body: 'Gentle warmth may ease period cramps.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
  action: InsightPiece(
    body: 'Try a warm bath or wrap a hot water bottle in a towel.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
);
const _move = InsightPair(
  insight: InsightPiece(
    body: 'Gentle movement may ease period pain.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
  action: InsightPiece(
    body: 'Try an easy walk or gentle stretching if it feels comfortable.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
);
const _foodTip = InsightPair(
  insight: InsightPiece(
    body: 'Fruit, vegetables, beans and whole grains provide dietary fiber.',
    sourceName: 'MedlinePlus · Fiber',
    sourceId: _food,
  ),
  action: InsightPiece(
    body: 'Add a food you enjoy, such as beans or fruit, to your next meal.',
  ),
);
const _checkIn = InsightPair(
  insight: InsightPiece(
    body: 'A short check-in can give you something concrete to look back on.',
  ),
  action: InsightPiece(
    body: 'Write one line about how you feel and what helped today.',
  ),
);
const _plan = InsightPair(
  insight: InsightPiece(
    body: 'Pick one small wellbeing habit that fits your day.',
  ),
  action: InsightPiece(
    body: 'Choose when you want to do it, such as right after lunch.',
  ),
);
const _before = InsightPair(
  insight: InsightPiece(
    body: 'The time from the start of a period to egg release varies.',
    sourceName: 'StatPearls · Menstrual cycle',
    sourceId: _phases,
  ),
  action: InsightPiece(
    body: 'Record the first day of your period when you notice it.',
  ),
);
const _fluid = InsightPair(
  insight: InsightPiece(
    body: 'Cervical fluid may become thinner around egg release.',
    sourceName: 'StatPearls · Menstrual cycle',
    sourceId: _phases,
  ),
  action: InsightPiece(
    body: 'If you find it useful, make a short note of changes you notice.',
  ),
);
const _after = InsightPair(
  insight: InsightPiece(
    body: 'The part of the cycle after egg release continues until the next period begins.',
    sourceName: 'StatPearls · Menstrual cycle',
    sourceId: _phases,
  ),
  action: InsightPiece(
    body: 'If a symptom comes up, note when it started and how it felt.',
  ),
);

const insightPairs = <InsightContext, InsightPair>{
  InsightContext.menstrualEarly: _heat,
  InsightContext.menstrualLate: _move,
  InsightContext.menstrualUnknown: _foodTip,
  InsightContext.follicular: _before,
  InsightContext.ovulation: _fluid,
  InsightContext.luteal: _after,
  InsightContext.noData: _checkIn,
};

const _periodPool = [_heat, _move, _foodTip];
const dailyInsightPools = <InsightContext, List<InsightPair>>{
  InsightContext.menstrualEarly: _periodPool,
  InsightContext.menstrualLate: _periodPool,
  InsightContext.menstrualUnknown: _periodPool,
  InsightContext.follicular: [_before, _plan, _checkIn],
  InsightContext.ovulation: [_fluid, _checkIn, _plan],
  InsightContext.luteal: [_after, _checkIn, _foodTip],
  InsightContext.noData: [_checkIn, _foodTip, _plan],
};

/// Advances only the pool shown on a new local date. Keeps the daily choice
/// even if the cycle estimate changes during that day.
Map<String, dynamic> advanceDailyInsight(
  Map<String, dynamic> stored,
  String date,
  InsightContext context,
) {
  if (stored['date'] == date) return stored;
  final pool = switch (context) {
    InsightContext.menstrualLate ||
    InsightContext.menstrualUnknown => InsightContext.menstrualEarly,
    _ => context,
  };
  final cursors = Map<String, dynamic>.from(stored['cursors'] as Map? ?? {});
  final position = (cursors[pool.name] as int? ?? -1) + 1;
  cursors[pool.name] = position % dailyInsightPools[pool]!.length;
  return {
    'date': date,
    'pool': pool.name,
    'index': cursors[pool.name],
    'cursors': cursors,
  };
}

InsightPair dailyPair(Map<String, dynamic> choice) {
  final pool = InsightContext.values.byName(choice['pool'] as String);
  return dailyInsightPools[pool]![choice['index'] as int];
}

/// Deterministic context selection from already-available cycle facts.
///
/// - [InsightInput.hasData] false or an unrecognized phase → [InsightContext.noData].
/// - Menstrual phase: [InsightInput.menstrualDay] (server cycle day while
///   bleeding) picks early (≤2), late (≥3), or unknown (null).
/// - Other phases map directly. No inference, no calculations.
InsightContext contextFor(InsightInput input) {
  if (!input.hasData) return InsightContext.noData;
  switch (input.phase.toLowerCase()) {
    case 'menstrual':
      if (input.menstrualDay == null) return InsightContext.menstrualUnknown;
      return input.menstrualDay! <= 2
          ? InsightContext.menstrualEarly
          : InsightContext.menstrualLate;
    case 'follicular':
      return InsightContext.follicular;
    case 'ovulation':
      return InsightContext.ovulation;
    case 'luteal':
      return InsightContext.luteal;
    default:
      return InsightContext.noData;
  }
}

/// Selects the served pair. Pure and total: every input yields a pair.
InsightPair selectInsightPair(InsightInput input) {
  return insightPairs[contextFor(input)]!;
}
