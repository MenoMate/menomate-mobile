import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/cycle_health_report.dart';
import '../data/app_database.dart' show toIsoDate;
import '../data/sync_policy.dart';
import '../providers/data_providers.dart';

class CycleHealthReportScreen extends ConsumerStatefulWidget {
  const CycleHealthReportScreen({super.key});

  @override
  ConsumerState<CycleHealthReportScreen> createState() =>
      _CycleHealthReportScreenState();
}

class _CycleHealthReportScreenState
    extends ConsumerState<CycleHealthReportScreen> {
  static const _shareChannel = MethodChannel('menomate/report_share');
  late var _range = DateTimeRange(
    start: DateUtils.addDaysToDate(DateTime.now(), -29),
    end: DateUtils.dateOnly(DateTime.now()),
  );
  bool _notes = false;
  bool _medications = false;
  bool _estimate = false;
  bool _busy = false;
  String? _preview;
  String? _previewUser;

  Future<void> _pickDates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (!mounted || picked == null) return;
    setState(() => _range = picked);
  }

  Future<void> _buildPreview() async {
    final userId = ref.read(currentUserIdProvider);
    if (_busy || userId == null) return;
    setState(() => _busy = true);
    try {
      final start = toIsoDate(_range.start);
      final end = toIsoDate(_range.end);
      final cycleRepo = ref.read(cycleRepositoryProvider);
      final logs = await ref
          .read(dailyLogRepositoryProvider)
          .loadLocalLogsInRange(userId, start: start, end: end);
      if (!mounted || ref.read(currentUserIdProvider) != userId) return;

      final cycles = await cycleRepo.loadCyclesLocal(userId);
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
    if (text == null || _previewUser != ref.read(currentUserIdProvider)) return;
    try {
      if (share) {
        await _shareChannel.invokeMethod<void>('shareReport', text);
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) _message('Preview copied');
      }
    } on PlatformException {
      if (mounted) _message('Could not send the report. Try again.');
    } on MissingPluginException {
      if (mounted) {
        _message('Sharing is unavailable here. Copy the report instead.');
      }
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
    return Scaffold(
      appBar: AppBar(title: const Text('Cycle-health report')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (preview == null) ...[
                const Text(
                  'Create a report from period and daily logs saved on this device. Review it before sharing.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickDates,
                  icon: const Icon(Icons.date_range_outlined),
                  label: Text('${date(_range.start)} – ${date(_range.end)}'),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include daily notes'),
                  value: _notes,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _notes = value),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include saved medications'),
                  subtitle: const Text(
                    'Current list, regardless of the dates you select.',
                  ),
                  value: _medications,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _medications = value),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include next-period estimate'),
                  subtitle: const Text(
                    'Shown separately from recorded periods.',
                  ),
                  value: _estimate,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _estimate = value),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy || user == null ? null : _buildPreview,
                  child: Text(_busy ? 'Preparing preview…' : 'Preview report'),
                ),
              ] else ...[
                Text(
                  'Report preview',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                const Text('Only the text shown here is copied or shared.'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => setState(() => _preview = null),
                      child: const Text('Edit report'),
                    ),
                    OutlinedButton(
                      onPressed: () => _sendPreview(share: false),
                      child: const Text('Copy report'),
                    ),
                    if (allowShare)
                      FilledButton.icon(
                        onPressed: () => _sendPreview(share: true),
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share report'),
                      ),
                  ],
                ),
                const Divider(height: 28),
                SelectableText(preview),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
