import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/cycle_health_report.dart';
import '../data/app_database.dart' show toIsoDate;
import '../data/sync_policy.dart';
import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';
import '../widgets/records_section.dart';

class CycleHealthReportScreen extends ConsumerStatefulWidget {
  const CycleHealthReportScreen({super.key});

  @override
  ConsumerState<CycleHealthReportScreen> createState() =>
      _CycleHealthReportScreenState();
}

class _CycleHealthReportScreenState
    extends ConsumerState<CycleHealthReportScreen> {
  static const _shareChannel = MethodChannel('menomate/report_share');
  late DateTimeRange _range = _lastDays(30);
  int? _presetDays = 30;
  bool _notes = false;
  bool _medications = false;
  bool _estimate = false;
  bool _busy = false;
  bool _sending = false;
  String? _preview;
  String? _previewUser;

  static DateTimeRange _lastDays(int days) {
    final today = DateUtils.dateOnly(DateTime.now());
    return DateTimeRange(
      start: DateUtils.addDaysToDate(today, 1 - days),
      end: today,
    );
  }

  void _choosePreset(int days) {
    setState(() {
      _presetDays = days;
      _range = _lastDays(days);
    });
  }

  void _editReport() {
    setState(() {
      _preview = null;
      _previewUser = null;
    });
  }

  Future<void> _pickDates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDateRange: _range,
      helpText: 'Report dates',
    );
    if (!mounted || picked == null) return;
    setState(() {
      _range = picked;
      _presetDays = null;
    });
  }

  Future<void> _buildPreview() async {
    final userId = ref.read(currentUserIdProvider);
    if (_busy || userId == null) return;
    setState(() => _busy = true);
    try {
      final start = toIsoDate(_range.start);
      final end = toIsoDate(_range.end);
      final offline = ref.read(isOfflineTrackingProvider);
      final cycleRepo = ref.read(cycleRepositoryProvider);
      final logRepo = ref.read(dailyLogRepositoryProvider);
      final logs = offline
          ? await logRepo.loadLocalLogsInRange(userId, start: start, end: end)
          : await logRepo.refreshLogsInRange(userId, start: start, end: end);
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;

      final cycles = offline
          ? await cycleRepo.loadCyclesLocal(userId)
          : await cycleRepo.loadCycles(userId);
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;

      final medications = _medications
          ? (await ref
                    .read(healthContextRepositoryProvider)
                    .loadMedicationsLocal(userId))
                .dataOrNull
          : null;
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;

      final forecast = _estimate
          ? (await cycleRepo.loadCurrentLocal(userId)).dataOrNull
          : null;
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;
      final preview = buildCycleHealthReport(
        start: start,
        end: end,
        cycles: cycles.dataOrNull ?? const [],
        logs: logs,
        includeNotes: _notes,
        medications: _medications ? medications ?? const [] : null,
        includeEstimate: _estimate,
        estimatedNextPeriod: forecast?.predictionSource != 'user_logged'
            ? forecast?.predictedNextPeriod
            : null,
      );
      setState(() {
        _preview = preview;
        _previewUser = userId;
      });
    } catch (_) {
      if (mounted) _message('Could not read saved records. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendPreview({required bool share}) async {
    final text = _preview;
    if (_sending ||
        text == null ||
        _previewUser != ref.read(currentUserIdProvider)) {
      return;
    }
    setState(() => _sending = true);
    try {
      if (share) {
        await _shareChannel.invokeMethod<void>('shareReport', text);
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) _message('Preview copied');
      }
    } on PlatformException {
      if (mounted) {
        _message(
          share
              ? 'Could not open sharing. Try again.'
              : 'Could not copy the report. Try again.',
        );
      }
    } on MissingPluginException {
      if (mounted) {
        _message(
          share
              ? 'Sharing is unavailable here. You can copy the report.'
              : 'Copying is unavailable here.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserIdProvider);
    final preview = user != null && _previewUser == user ? _preview : null;
    final allowShare =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final date = MaterialLocalizations.of(context).formatMediumDate;
    return PopScope(
      canPop: preview == null && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && preview != null && !_sending) _editReport();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Cycle-health report')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              // A long preview opens at the top, even if the form was scrolled.
              key: ValueKey(preview != null),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: preview == null
                  ? [
                      RecordsSection(
                        title: 'Report dates',
                        children: [
                          Text('${date(_range.start)} – ${date(_range.end)}'),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final days in [30, 90])
                                ChoiceChip(
                                  label: Text('Last $days days'),
                                  selected: _presetDays == days,
                                  onSelected: _busy
                                      ? null
                                      : (_) => _choosePreset(days),
                                ),
                            ],
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _busy ? null : _pickDates,
                              icon: const Icon(Icons.date_range_outlined),
                              label: const Text('Choose dates'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      RecordsSection(
                        title: 'What’s included',
                        description: 'Saved periods, flow, pain, daily impact, and symptoms on this phone.',
                        children: [
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Include daily notes'),
                            value: _notes,
                            onChanged: _busy
                                ? null
                                : (value) =>
                                      setState(() => _notes = value ?? false),
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Include saved medications'),
                            subtitle: const Text(
                              'Uses your current list for any date range.',
                            ),
                            value: _medications,
                            onChanged: _busy
                                ? null
                                : (value) => setState(
                                    () => _medications = value ?? false,
                                  ),
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Include next-period estimate'),
                            subtitle: const Text(
                              'Appears separately from recorded periods.',
                            ),
                            value: _estimate,
                            onChanged: _busy
                                ? null
                                : (value) => setState(
                                    () => _estimate = value ?? false,
                                  ),
                          ),
                        ],
                      ),
                    ]
                  : [
                      RecordsSection(
                        title: 'Report preview',
                        description: 'Only the text below is copied or shared.',
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _sending ? null : _editReport,
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Edit report'),
                            ),
                          ),
                          const Divider(height: 24),
                          SelectableText(
                            preview,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(height: 1.55),
                          ),
                        ],
                      ),
                    ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Center(
              heightFactor: 1,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (preview == null)
                    FilledButton(
                      onPressed: _busy || user == null ? null : _buildPreview,
                      child: Text(
                        _busy ? 'Preparing preview…' : 'Preview report',
                      ),
                    )
                  else ...[
                    OutlinedButton.icon(
                      onPressed: _sending
                          ? null
                          : () => _sendPreview(share: false),
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('Copy report'),
                    ),
                    if (allowShare)
                      FilledButton.icon(
                        onPressed: _sending
                            ? null
                            : () => _sendPreview(share: true),
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share report'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
