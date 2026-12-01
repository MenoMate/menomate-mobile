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
const _phases =
    'https://www.msdmanuals.com/home/women-s-health-issues/biology-of-the-female-reproductive-system/menstrual-cycle';
const _pms = 'https://www.nhs.uk/conditions/pre-menstrual-syndrome/';

const _heat = InsightPair(
  insight: InsightPiece(
    body: 'Gentle warmth may ease period cramps.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
  action: InsightPiece(
    body: 'Try a warm bath or wrap a hot water bottle in a towel.',
  ),
);

const _move = InsightPair(
  insight: InsightPiece(
    body: 'Gentle movement may ease period pain.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
  action: InsightPiece(body: 'Try an easy walk if it feels comfortable.'),
);

const _massage = InsightPair(
  insight: InsightPiece(
    body: 'A gentle massage may ease period pain.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
  action: InsightPiece(
    body: 'Try rubbing your lower belly or back if it feels comfortable.',
  ),
);

const _care = InsightPair(
  insight: InsightPiece(
    body: 'Consider a medical appointment if period pain disrupts your usual activities.',
    sourceName: 'NHS · Period pain',
    sourceId: _periodPain,
  ),
  action: InsightPiece(
    body: 'Mention when it started and which activities you had to skip.',
  ),
);

const _dayOne = InsightPair(
  insight: InsightPiece(
    body: 'The first day of your period counts as day one of a new cycle.',
    sourceName: 'Office on Women’s Health · Your menstrual cycle',
    sourceId: 'https://womenshealth.gov/menstrual-cycle/your-menstrual-cycle',
  ),
  action: InsightPiece(body: 'Record the date your period started.'),
);

const _shedding = InsightPair(
  insight: InsightPiece(
    body: 'During a period, the uterus sheds part of its lining.',
    sourceName: 'MSD Manual · Menstrual cycle',
    sourceId: _phases,
  ),
  action: InsightPiece(body: ''),
);

const _before = InsightPair(
  insight: InsightPiece(
    body: 'Egg release can happen earlier or later because the lead-up to it varies in length.',
    sourceName: 'MSD Manual · Menstrual cycle',
    sourceId: _phases,
  ),
  action: InsightPiece(body: ''),
);

const _fluid = InsightPair(
  insight: InsightPiece(
    body: 'Cervical fluid can become clearer and more slippery before egg release.',
    sourceName: 'Office on Women’s Health · Your menstrual cycle',
    sourceId: 'https://womenshealth.gov/menstrual-cycle/your-menstrual-cycle',
  ),
  action: InsightPiece(
    body: 'If you notice a change, you can record it in your daily log.',
  ),
);

const _after = InsightPair(
  insight: InsightPiece(
    body: 'The luteal phase starts after egg release and usually ends just before the next period.',
    sourceName: 'MSD Manual · Menstrual cycle',
    sourceId: _phases,
  ),
  action: InsightPiece(
    body: 'If a symptom comes up, note when it started and how it felt.',
  ),
);

const _bloating = InsightPair(
  insight: InsightPiece(
    body: 'Bloating can occur before a period.',
    sourceName: 'NHS · PMS',
    sourceId: _pms,
  ),
  action: InsightPiece(body: 'If you prefer, try smaller meals more often.'),
);

const _headache = InsightPair(
  insight: InsightPiece(
    body: 'Headaches can occur before a period.',
    sourceName: 'NHS · PMS',
    sourceId: _pms,
  ),
  action: InsightPiece(
    body: 'Note when they start and whether they recur in later cycles.',
  ),
);

const _mood = InsightPair(
  insight: InsightPiece(
    body: 'Mood changes can occur before a period.',
    sourceName: 'NHS · PMS',
    sourceId: _pms,
  ),
  action: InsightPiece(
    body: 'If they disrupt daily life, consider talking with a healthcare professional.',
  ),
);

const _iron = InsightPair(
  insight: InsightPiece(
    body: 'Iron helps make hemoglobin, which carries oxygen in your blood.',
    sourceName: 'NIH ODS · Iron',
    sourceId: 'https://ods.od.nih.gov/factsheets/Iron-Consumer/',
  ),
  action: InsightPiece(
    body: 'Food sources include lentils, spinach and iron-fortified cereal.',
  ),
);

const _b12 = InsightPair(
  insight: InsightPiece(
    body: 'Your blood and nerve cells need vitamin B12.',
    sourceName: 'NIH ODS · Vitamin B12',
    sourceId: 'https://ods.od.nih.gov/factsheets/VitaminB12-Consumer/',
  ),
  action: InsightPiece(
    body: 'Food sources include eggs, milk and cereal fortified with B12.',
  ),
);

const _vitaminD = InsightPair(
  insight: InsightPiece(
    body: 'Vitamin D helps your body absorb calcium for strong bones.',
    sourceName: 'NIH ODS · Vitamin D',
    sourceId: 'https://ods.od.nih.gov/factsheets/VitaminD-Consumer/',
  ),
  action: InsightPiece(
    body: 'Food sources include mackerel, egg yolks and milk fortified with vitamin D.',
  ),
);

const _magnesium = InsightPair(
  insight: InsightPiece(
    body: 'Magnesium helps muscles and nerves work properly.',
    sourceName: 'NIH ODS · Magnesium',
    sourceId: 'https://ods.od.nih.gov/factsheets/Magnesium-HealthProfessional/',
  ),
  action: InsightPiece(
    body: 'Food sources include spinach, almonds and yogurt.',
  ),
);

const _foodTip = InsightPair(
  insight: InsightPiece(
    body: 'Fiber and fluids help make stools easier to pass.',
    sourceName: 'NIDDK · Fiber and fluids',
    sourceId: 'https://www.niddk.nih.gov/health-information/digestive-diseases/constipation/eating-diet-nutrition',
  ),
  action: InsightPiece(
    body: 'Try oatmeal, lentils or a pear, and have water with your next meal.',
  ),
);

const _checkIn = InsightPair(
  insight: InsightPiece(
    body: 'A short check-in can give you something concrete to look back on.',
  ),
  action: InsightPiece(
    body: 'Write one line about when a symptom happened and how it affected your day.',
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

const _periodPool = [
  _heat,
  _move,
  _foodTip,
  _massage,
  _dayOne,
  _care,
  _shedding,
  _iron,
  _checkIn,
];
const dailyInsightPools = <InsightContext, List<InsightPair>>{
  InsightContext.menstrualEarly: _periodPool,
  InsightContext.menstrualLate: _periodPool,
  InsightContext.menstrualUnknown: _periodPool,
  InsightContext.follicular: [
    _before,
    _dayOne,
    _checkIn,
    _shedding,
    _b12,
    _magnesium,
    _iron,
  ],
  InsightContext.ovulation: [
    _fluid,
    _checkIn,
    _before,
    _dayOne,
    _vitaminD,
    _b12,
    _magnesium,
  ],
  InsightContext.luteal: [
    _after,
    _checkIn,
    _foodTip,
    _bloating,
    _headache,
    _mood,
    _magnesium,
    _vitaminD,
  ],
  InsightContext.noData: [
    _checkIn,
    _foodTip,
    _iron,
    _b12,
    _vitaminD,
    _magnesium,
  ],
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
