import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:menomate_mobile/content/insight_library.dart';
import 'package:menomate_mobile/core/theme.dart';
import 'package:menomate_mobile/data/sync_policy.dart';
import 'package:menomate_mobile/models/cycle.dart';
import 'package:menomate_mobile/providers/cycle_provider.dart';
import 'package:menomate_mobile/widgets/daily_insight_card.dart';

/// Batch 2B: the insight library is small, deterministic, evidence-bounded,
/// and complementary — never a ring-fact dump, never an overconfident
/// medical claim.
void main() {
  List<InsightPair> allPairs() =>
      dailyInsightPools.values.expand((pool) => pool).toSet().toList();

  List<String> allBodies() {
    final out = <String>[];
    for (final p in allPairs()) {
      out.add(p.insight.body);
      out.add(p.action.body);
    }
    return out;
  }

  group('context selection', () {
    test('menstrual day boundary: 2 -> early, 3 -> late', () {
      expect(
        selectInsightPair(
          const InsightInput(
            hasData: true,
            phase: 'menstrual',
            menstrualDay: 1,
          ),
        ),
        same(insightPairs[InsightContext.menstrualEarly]),
      );
      expect(
        selectInsightPair(
          const InsightInput(
            hasData: true,
            phase: 'menstrual',
            menstrualDay: 2,
          ),
        ),
        same(insightPairs[InsightContext.menstrualEarly]),
      );
      expect(
        selectInsightPair(
          const InsightInput(
            hasData: true,
            phase: 'menstrual',
            menstrualDay: 3,
          ),
        ),
        same(insightPairs[InsightContext.menstrualLate]),
      );
      expect(
        selectInsightPair(
          const InsightInput(
            hasData: true,
            phase: 'menstrual',
            menstrualDay: 9,
          ),
        ),
        same(insightPairs[InsightContext.menstrualLate]),
      );
    });

    test('menstrual without a day -> unknown pair', () {
      expect(
        selectInsightPair(
          const InsightInput(hasData: true, phase: 'menstrual'),
        ),
        same(insightPairs[InsightContext.menstrualUnknown]),
      );
    });

    test('phases map directly (case-insensitive)', () {
      expect(
        selectInsightPair(
          const InsightInput(hasData: true, phase: 'follicular'),
        ),
        same(insightPairs[InsightContext.follicular]),
      );
      expect(
        selectInsightPair(
          const InsightInput(hasData: true, phase: 'Ovulation'),
        ),
        same(insightPairs[InsightContext.ovulation]),
      );
      expect(
        selectInsightPair(const InsightInput(hasData: true, phase: 'LUTEAL')),
        same(insightPairs[InsightContext.luteal]),
      );
    });

    test('no data / unknown phase -> safe fallback pair', () {
      expect(
        selectInsightPair(
          const InsightInput(
            hasData: false,
            phase: 'menstrual',
            menstrualDay: 2,
          ),
        ),
        same(insightPairs[InsightContext.noData]),
      );
      expect(
        selectInsightPair(const InsightInput(hasData: true, phase: 'mystery')),
        same(insightPairs[InsightContext.noData]),
      );
      expect(
        selectInsightPair(const InsightInput(hasData: true, phase: '')),
        same(insightPairs[InsightContext.noData]),
      );
    });

    test('exactly seven contexts, one pair each', () {
      expect(insightPairs.length, InsightContext.values.length);
    });
  });

  test('local-day rotation persists a choice and cycles through each pool', () {
    final unknown = contextFor(
      const InsightInput(hasData: true, phase: 'unknown'),
    );
    expect(unknown, InsightContext.noData);
    var state = advanceDailyInsight({}, '2026-12-01', unknown);
    final first = dailyPair(state);
    state = advanceDailyInsight(state, '2026-12-01', InsightContext.luteal);
    expect(dailyPair(state), same(first));
    state = advanceDailyInsight(state, '2026-12-04', unknown);
    final second = dailyPair(state);
    expect(second, isNot(same(first)));
    state = advanceDailyInsight(state, '2026-12-05', InsightContext.luteal);
    expect(dailyPair(state), same(insightPairs[InsightContext.luteal]));
    state = advanceDailyInsight(state, '2026-12-06', unknown);
    expect(dailyPair(state), isNot(anyOf(same(first), same(second))));
    for (var day = 7; day <= 8; day++) {
      state = advanceDailyInsight(state, '2026-12-0$day', unknown);
      expect(dailyPair(state), isNot(same(first)));
    }
    expect(
      dailyPair(advanceDailyInsight(state, '2026-12-09', unknown)),
      isNot(same(first)),
    );
    state = advanceDailyInsight(state, '2026-12-09', unknown);
    expect(
      dailyPair(advanceDailyInsight(state, '2026-12-10', unknown)),
      same(first),
    );
  });

  test(
    'all 18 distinct tips are reachable and every pool cycles without repeats',
    () {
      final reached = <String>{};
      for (final context in InsightContext.values) {
        final pool = dailyInsightPools[context]!;
        expect(pool.length, greaterThanOrEqualTo(6));
        var state = <String, dynamic>{};
        final seen = <String>{};
        for (var day = 1; day <= pool.length; day++) {
          state = advanceDailyInsight(
            state,
            DateTime(2026, 12, day).toIso8601String(),
            context,
          );
          expect(seen.add(dailyPair(state).insight.body), isTrue);
        }
        reached.addAll(seen);
        state = advanceDailyInsight(state, '2027-01-01', context);
        expect(dailyPair(state), same(pool.first));
      }
      expect(reached, hasLength(18));
    },
  );

  group('complementarity + compactness', () {
    test('insight and action differ and stay glanceable', () {
      for (final pair in allPairs()) {
        expect(
          pair.insight.body.isNotEmpty,
          isTrue,
          reason: '${pair.insight.body} insight empty',
        );
        expect(
          pair.insight.body,
          isNot(pair.action.body),
          reason: '${pair.insight.body} slides duplicate each other',
        );
        // Readable in seconds: no paragraph walls on a compact card.
        expect(
          pair.insight.body.length,
          lessThanOrEqualTo(140),
          reason: '${pair.insight.body} insight too long',
        );
        expect(
          pair.action.body.length,
          lessThanOrEqualTo(140),
          reason: '${pair.insight.body} action too long',
        );
      }
    });

    test('nutrition appears in context-appropriate actions', () {
      expect(
        selectInsightPair(const InsightInput(hasData: true, phase: 'luteal'))
            .action
            .body,
        contains('symptom'),
      );
      expect(
        selectInsightPair(const InsightInput(hasData: true, phase: 'menstrual'))
            .action
            .body,
        contains('next meal'),
      );
    });
  });

  group('ring non-duplication', () {
    // General phase and day-one explanations are useful context.
    final banned = RegExp(
      r'\b\d+\b|confiden|predict|average|cycle day|\b(jan|feb|mar|apr|jun|jul|aug|sep|oct|nov|dec)\b',
      caseSensitive: false,
    );

    test('no body repeats ring-owned facts', () {
      for (final body in allBodies()) {
        expect(banned.hasMatch(body), isFalse, reason: 'banned fact in: $body');
      }
    });
  });

  group('medical safety wording', () {
    // Inappropriate certainty, diagnosis, prescriptions, dosages,
    // hormone-mechanism claims, and drug/supplement recommendations.
    // Food-based magnesium ("magnesium-rich food") is allowed; magnesium
    // supplements and all dosages are not.
    final banned = RegExp(
      r'\bwill\b|\balways\b|\bnever\b|\bguarantee[sd]?\b|\bproven\b|'
      r'you have \w+ (disease|disorder|syndrome|condition)|diagnos|'
      r'\bmg\b|\bmcg\b|\bml\b|dosage|\bdose\b|supplement\b|'
      r'magnesium\s+(supplement|pill|capsule|tablet|powder|oil)|'
      r'estrogen|progesterone|prostaglandin|testosterone|hormonal|'
      r'ibuprofen|naproxen|NSAID|paracetamol|acetaminophen|contracept|'
      r'zinc|ginger',
      caseSensitive: false,
    );

    test('no banned medical wording in any body', () {
      for (final body in allBodies()) {
        expect(
          banned.hasMatch(body),
          isFalse,
          reason: 'banned wording in: $body',
        );
      }
    });
  });

  group('nutrition conservatism', () {
    // Foods may be named as nutrient sources, never as treatments.
    final treatmentClaim = RegExp(
      r'(chocolate|oranges?|magnesium|vitamin|ginger|zinc|food|meals?|'
      r'fruit|vegetables?|nuts?|seeds?|beans?|greens?|grains?)'
      r'[^.]{0,80}\b(reduc\w*|cur\w*|fix\w*|treat\w*|prevent\w*|heal\w*|'
      r'reliev\w*|fight\w*)',
      caseSensitive: false,
    );

    test('no food-as-treatment claims in any body', () {
      for (final body in allBodies()) {
        expect(
          treatmentClaim.hasMatch(body),
          isFalse,
          reason: 'treatment claim in: $body',
        );
      }
    });

    test('chocolate is absent: not an established treatment', () {
      for (final body in allBodies()) {
        expect(
          body.toLowerCase(),
          isNot(contains('chocolate')),
          reason: 'chocolate in: $body',
        );
      }
    });

    test('nutrition is an option among others, never dosed', () {
      final foodHint = RegExp(
        r'meals?|fruit|vegetables?|nuts?|seeds?|beans?|greens?|grains?|magnesium-rich',
        caseSensitive: false,
      );
      final withFood = [
        for (final p in allPairs())
          if (foodHint.hasMatch(p.action.body)) p,
      ];
      // A little nutrition, not every card.
      expect(withFood.length, greaterThanOrEqualTo(1));
      expect(withFood.length, lessThanOrEqualTo(8));
      final dosage = RegExp(
        r'\bmg\b|dosage|dose|supplement',
        caseSensitive: false,
      );
      for (final p in withFood) {
        expect(
          dosage.hasMatch(p.action.body),
          isFalse,
          reason: 'dosage talk in: ${p.action.body}',
        );
      }
    });
  });

  group('evidence metadata', () {
    // Substantive medical claims carry real source metadata; display stays
    // quiet (only designated pieces show a tiny label).
    final claimHints = RegExp(
      r'cramp|pain|sleep|exercis|movement|walk|heat|relax|breath|bleed',
      caseSensitive: false,
    );

    test('claim-bearing pieces all carry real source metadata', () {
      for (final pair in allPairs()) {
        for (final piece in [pair.insight, pair.action]) {
          if (claimHints.hasMatch(piece.body)) {
            final source = piece.sourceId == null ? pair.insight : piece;
            expect(
              source.sourceName,
              isNotNull,
              reason: 'missing sourceName: ${piece.body}',
            );
            expect(
              source.sourceId,
              isNotNull,
              reason: 'missing sourceId: ${piece.body}',
            );
            expect(
              source.sourceId,
              isNot(contains('TODO')),
              reason: 'placeholder source: ${piece.body}',
            );
          }
        }
      }
    });

    test('sourced tips link to HTTPS guidance', () {
      for (final pool in dailyInsightPools.values) {
        for (final pair in pool) {
          for (final piece in [pair.insight, pair.action]) {
            if (piece.sourceName != null) {
              expect(Uri.parse(piece.sourceId!).scheme, 'https');
            }
          }
        }
      }
    });
  });

  group('card stacked sections UX', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required DataState<CurrentCycleResponse?> cycle,
      required ThemeData theme,
    }) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentCycleProvider.overrideWith((ref) => Future.value(cycle)),
          ],
          // Center: loose constraints like the scrolling Home, so the
          // card shrink-wraps instead of stretching to the viewport.
          child: MaterialApp(
            theme: theme,
            home: const Center(child: DailyInsightCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    DataState<CurrentCycleResponse?> menstrualDay2() {
      return Fresh<CurrentCycleResponse?>(
        CurrentCycleResponse(
          hasData: true,
          currentCycleDay: 2,
          phase: 'menstrual',
          isBleeding: true,
          isOngoing: true,
          latestPeriodStart: DateTime(2026, 9, 12),
          predictionConfidence: 'low',
        ),
      );
    }

    testWidgets('both sections visible at once, no swipe needed', (
      tester,
    ) async {
      await pumpCard(
        tester,
        cycle: menstrualDay2(),
        theme: MenoMateTheme.sakuraTheme,
      );

      // Relevant first, exploratory second — simultaneously visible.
      expect(find.text('FOR YOU TODAY'), findsOneWidget);
      expect(
        find.textContaining('Gentle warmth may ease period cramps.'),
        findsOneWidget,
      );
      expect(find.textContaining('Try a warm bath'), findsOneWidget);
      // Tiny attribution only on attributed pieces.
      await tester.tap(find.byTooltip('Sources for today’s insight'));
      await tester.pumpAndSettle();
      expect(find.text('NHS · Period pain'), findsOneWidget);
      expect(
        find.text('https://www.nhs.uk/symptoms/period-pain/'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      // No swipe mechanics remain.
      expect(find.byType(PageView), findsNothing);
    });

    testWidgets('dark mode renders the pair without overflow', (tester) async {
      await pumpCard(
        tester,
        cycle: menstrualDay2(),
        theme: MenoMateTheme.starryNightTheme,
      );

      expect(find.text('FOR YOU TODAY'), findsOneWidget);
      expect(
        find.textContaining('Gentle warmth may ease period cramps.'),
        findsOneWidget,
      );
    });

    testWidgets('natural height: card sizes to content, hierarchy holds', (
      tester,
    ) async {
      await pumpCard(
        tester,
        cycle: menstrualDay2(),
        theme: MenoMateTheme.sakuraTheme,
      );

      // Companion, not a section: stacked content with room to breathe,
      // well under half the viewport — no fixed slide area, no dots.
      expect(
        tester.getSize(find.byKey(const Key('daily_insight_content'))).height,
        lessThan(320),
      );
      expect(tester.getSize(find.byType(Card)).height, lessThan(360));
      // Proportion lock: quiet labels, Home-scale body, tiny source.
      expect(
        tester.widget<Text>(find.text('FOR YOU TODAY')).style?.fontSize,
        11.0,
      );
      expect(
        tester
            .widget<Text>(
              find.textContaining('Gentle warmth may ease period cramps.'),
            )
            .style
            ?.fontSize,
        14.0,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('phone width renders light and dark without overflow', (
      tester,
    ) async {
      for (final theme in [
        MenoMateTheme.sakuraTheme,
        MenoMateTheme.starryNightTheme,
      ]) {
        tester.view.physicalSize = const Size(380, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentCycleProvider.overrideWith(
                (ref) => Future.value(menstrualDay2()),
              ),
            ],
            child: MaterialApp(theme: theme, home: const DailyInsightCard()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('FOR YOU TODAY'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('fallback pair renders when context is missing', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentCycleProvider.overrideWith(
              (ref) =>
                  Future<DataState<CurrentCycleResponse?>>.error('offline'),
            ),
          ],
          child: MaterialApp(
            theme: MenoMateTheme.sakuraTheme,
            home: const DailyInsightCard(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('FOR YOU TODAY'), findsOneWidget);
      expect(find.textContaining('A short check-in'), findsOneWidget);
      expect(find.textContaining('Write one line'), findsOneWidget);
    });
  });
}
