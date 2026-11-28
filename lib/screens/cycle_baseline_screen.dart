import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sync_policy.dart';
import '../providers/cycle_provider.dart';
import '../providers/data_providers.dart';
import '../providers/offline_mode_provider.dart';
import '../providers/profile_provider.dart';

class CycleBaselineScreen extends ConsumerStatefulWidget {
  const CycleBaselineScreen({super.key});

  @override
  ConsumerState<CycleBaselineScreen> createState() =>
      _CycleBaselineScreenState();
}

class _CycleBaselineScreenState extends ConsumerState<CycleBaselineScreen> {
  final _cycleController = TextEditingController();
  final _periodController = TextEditingController();
  bool _initialized = false;
  bool _isSaving = false;

  @override
  void dispose() {
    _cycleController.dispose();
    _periodController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cycleStr = _cycleController.text.trim();
    final periodStr = _periodController.text.trim();
    final cycleDays = cycleStr.isEmpty ? null : int.tryParse(cycleStr);
    final periodDays = periodStr.isEmpty ? null : int.tryParse(periodStr);

    if (cycleStr.isNotEmpty &&
        (cycleDays == null || cycleDays < 20 || cycleDays > 45)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Usual cycle length must be between 20 and 45 days.'),
        ),
      );
      return;
    }
    if (periodStr.isNotEmpty &&
        (periodDays == null || periodDays < 1 || periodDays > 12)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Usual period length must be between 1 and 12 days.'),
        ),
      );
      return;
    }

    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;

    setState(() => _isSaving = true);
    try {
      final result = await ref.read(profileRepositoryProvider).saveProfile(
            userId,
            {
              'usual_cycle_days': cycleDays,
              'usual_period_days': periodDays,
            },
            localOnly: ref.read(isOfflineTrackingProvider),
          );
      refreshAllAppData(ref);
      if (mounted) {
        final msg = switch (result) {
          PendingSync() => 'Saved locally. Will sync when online.',
          ConflictState(message: final m) => 'Saved locally, needs review: $m',
          _ => 'Cycle baseline saved.',
        };
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save baseline: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final profile = ref.watch(profileProvider).value?.dataOrNull;
    if (!_initialized && profile != null) {
      _cycleController.text = profile.usualCycleDays?.toString() ?? '';
      _periodController.text = profile.usualPeriodDays?.toString() ?? '';
      _initialized = true;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Cycle Baseline')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  'These are user-provided starting values, not averages calculated from your logged history. Once you record enough completed cycles, MenoMate prioritizes your observed cycle history.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colorScheme.outline),
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _cycleController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Usual Cycle Length (days)',
                        hintText: 'e.g. 28',
                        helperText: 'Leave blank if you\u2019re not sure.',
                        prefixIcon: Icon(Icons.repeat_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _periodController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Usual Period Length (days)',
                        hintText: 'e.g. 5',
                        helperText: 'Leave blank if you\u2019re not sure.',
                        prefixIcon: Icon(Icons.water_drop_outlined),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _save,
                        child: _isSaving
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colorScheme.onPrimary,
                                ),
                              )
                            : const Text('Save Cycle Baseline'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
