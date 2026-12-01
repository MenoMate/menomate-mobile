import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../content/insight_library.dart';
import '../content/local_insights_engine.dart';
import '../data/app_database.dart' show toIsoDate;
import '../data/sync_policy.dart';
import '../models/cycle.dart';
import '../providers/cycle_provider.dart';
import '../providers/data_providers.dart';

final dailyInsightClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class DailyInsightNotifier extends Notifier<AsyncValue<InsightPair?>> {
  String? _date;
  int _revision = 0;
  Map<String, dynamic> _choice = {};

  @override
  AsyncValue<InsightPair?> build() {
    ref.watch(currentUserIdProvider);
    _date = null;
    _choice = {};
    unawaited(_resolve());
    return const AsyncLoading();
  }

  Future<void> refresh() async {
    if (_date != null) await _resolve();
  }

  Future<void> _resolve() async {
    final time = ref.read(dailyInsightClockProvider)();
    final date = toIsoDate(time);
    if (_date == date) return;
    _date = date;
    final revision = ++_revision;
    final userId = ref.read(currentUserIdProvider);
    final key = 'daily_insight_rotation.$userId';
    final input = await _readInsightInput();
    if (!ref.mounted || revision != _revision) return;

    SharedPreferences? prefs;
    if (userId != null) {
      try {
        prefs = await SharedPreferences.getInstance();
        if (!ref.mounted || revision != _revision) return;
        final saved = prefs.getString(key);
        if (saved != null) _choice = jsonDecode(saved) as Map<String, dynamic>;
      } catch (_) {
        // The tip remains usable if local preferences are unavailable.
      }
    }
    if (!ref.mounted || revision != _revision) return;
    InsightPair pair;
    try {
      _choice = advanceDailyInsight(_choice, date, contextFor(input));
      pair = dailyPair(_choice);
    } catch (_) {
      _choice = advanceDailyInsight({}, date, contextFor(input));
      pair = dailyPair(_choice);
    }

    // A recurring symptom can replace an occasional general tip.
    if (userId != null && _choice['index'] == 2) {
      LocalPatternSummary? summary;
      try {
        summary = await ref
            .read(localPatternSummaryProvider.future)
            .timeout(const Duration(milliseconds: 800));
      } catch (_) {
        // A general tip is available even when local analytics cannot load.
      }
      if (!ref.mounted || revision != _revision) return;
      final cramps = summary?.symptomStats
          .where((s) => s.symptom == 'cramps')
          .firstOrNull;
      if (summary != null &&
          summary.loggedDays >= 5 &&
          cramps != null &&
          cramps.count >= 3) {
        pair = InsightPair(
          insight: InsightPiece(
            body:
                'You logged cramps on ${cramps.count} of ${summary.loggedDays} check-in days in the last ${summary.windowDays} days.',
          ),
          action: const InsightPiece(
            body: 'If they come up again, note what helped you feel more comfortable.',
          ),
        );
      }
    }

    state = AsyncData(pair);
    try {
      await prefs?.setString(key, jsonEncode(_choice));
    } catch (_) {
      // The selected tip stays available in memory.
    }
  }

  Future<InsightInput> _readInsightInput() async {
    final settled = await _firstSettledCycle();
    final data = settled.value?.dataOrNull;
    return InsightInput(
      hasData: data?.hasData ?? false,
      phase: data?.phase ?? 'unknown',
      menstrualDay: (data?.isBleeding ?? false) ? data?.currentCycleDay : null,
    );
  }

  /// First terminal cycle state. Reads the provider as data and, only
  /// while still loading, waits for the next settled state via a
  /// short-lived listener — never by awaiting the provider future,
  /// which does not complete when the provider is in error.
  Future<AsyncValue<DataState<CurrentCycleResponse?>>>
  _firstSettledCycle() async {
    final current = ref.read(currentCycleProvider);
    if (current.hasValue || current.hasError) return current;
    final completer = Completer<AsyncValue<DataState<CurrentCycleResponse?>>>();
    final sub = ref.listen<AsyncValue<DataState<CurrentCycleResponse?>>>(
      currentCycleProvider,
      (previous, next) {
        if ((next.hasValue || next.hasError) && !completer.isCompleted) {
          completer.complete(next);
        }
      },
    );
    try {
      return await completer.future;
    } finally {
      sub.close();
    }
  }
}

final dailyInsightProvider =
    NotifierProvider<DailyInsightNotifier, AsyncValue<InsightPair?>>(
      DailyInsightNotifier.new,
    );

class DailyInsightCard extends ConsumerStatefulWidget {
  const DailyInsightCard({super.key});

  @override
  ConsumerState<DailyInsightCard> createState() => _DailyInsightCardState();
}

class _DailyInsightCardState extends ConsumerState<DailyInsightCard> {
  bool _isDismissed = false;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _scheduleRotation();
    Future.microtask(() {
      if (mounted) unawaited(ref.read(dailyInsightProvider.notifier).refresh());
    });
  }

  void _scheduleRotation() {
    final now = ref.read(dailyInsightClockProvider)();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() => _isDismissed = false);
      unawaited(ref.read(dailyInsightProvider.notifier).refresh());
      _scheduleRotation();
    });
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }

  void _showSources(InsightPiece insight, InsightPiece? action) {
    final sources = {
      for (final piece in [insight, ?action])
        if (piece.sourceId != null) piece.sourceId!: piece.sourceName!,
    };
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sources for today’s insight'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final source in sources.entries) ...[
              Text(source.value),
              SelectableText(source.key),
              TextButton.icon(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: source.key)),
                icon: const Icon(Icons.copy_outlined),
                label: const Text('Copy source link'),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isDismissed) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final insightAsync = ref.watch(dailyInsightProvider);

    return Dismissible(
      key: const Key('daily_insight_card'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) {
        setState(() {
          _isDismissed = true;
        });
      },
      child: Card(
        elevation: 0,
        // No outer margin: parent columns already set the screen inset,
        // so the card aligns with sibling sections instead of double
        // indenting.
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        color: colorScheme.surface,
        child: Padding(
          // Tight vertical padding; the card height is driven by the
          // content, with only enough room to breathe.
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: insightAsync.when(
            // Stacked, not swiped: the personalized piece reads first at
            // full weight, the complementary action follows quieter. No
            // fixed heights — the card sizes to its content on any device
            // or text scale.
            data: (pair) {
              final insight =
                  pair?.insight ??
                  const InsightPiece(
                    body: 'Listen to your body today and take it easy.',
                  );
              final action = pair?.action;
              return Column(
                key: const Key('daily_insight_content'),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: InsightSectionLabel(text: 'For you today'),
                      ),
                      if (insight.sourceId != null || action?.sourceId != null)
                        IconButton(
                          tooltip: 'Sources for today’s insight',
                          icon: const Icon(Icons.info_outline, size: 18),
                          onPressed: () => _showSources(insight, action),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  InsightPieceBody(piece: insight),
                  if (action != null && action.body.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    InsightPieceBody(piece: action, quiet: true),
                  ],
                ],
              );
            },
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(8.0),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (_, _) => Text(
              'Could not fetch your daily insight. Please try again later.',
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurface
                    .withValues(alpha: 0.7),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small-caps section label: quiet metadata, never competing with body.
/// Shared with the Insights tab so both surfaces read as one system.
class InsightSectionLabel extends StatelessWidget {
  final String text;

  const InsightSectionLabel({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.8,
        color: Theme.of(context).colorScheme.secondary,
      ),
    );
  }
}

/// One compact piece: 1–2 sentence body, and a tiny source label only
/// when the piece opts into visible attribution. The complementary action
/// renders quieter so the personalized insight stays dominant. Shared
/// with the Insights tab.
class InsightPieceBody extends StatelessWidget {
  final InsightPiece piece;
  final bool quiet;

  const InsightPieceBody({super.key, required this.piece, this.quiet = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          piece.body,
          style: TextStyle(
            fontSize: 14,
            color: quiet
                ? colorScheme.onSurface.withValues(alpha: 0.75)
                : colorScheme.onSurface,
            height: 1.35,
          ),
        ),
        if (piece.showAttribution && piece.attributionLabel != null) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              piece.attributionLabel!,
              style: TextStyle(
                fontSize: 10,
                color: colorScheme.secondary.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
