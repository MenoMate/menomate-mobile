import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/therapy.dart';
import '../models/wearable_state.dart';
import '../providers/auth_provider.dart';
import '../providers/wearable_config_provider.dart';
import '../services/api_service.dart';
import '../services/ble_service.dart';
import '../widgets/wearable_control_panel.dart';

/// Account-scoped wearable therapy sessions fetched from `/api/v1/therapy/sessions`.
final therapyHistoryProvider =
    FutureProvider.autoDispose<List<TherapySessionResponse>>((ref) async {
      final user = ref.watch(authStateProvider).value;
      if (user == null) return const <TherapySessionResponse>[];
      return ref.watch(apiServiceProvider).getTherapyHistory();
    });

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  Future<void> _startHeatBench(
    HeatBenchSelection selection, {
    int? customTarget,
  }) async {
    try {
      final ble = ref.read(bleServiceProvider);
      if (customTarget == null) {
        await ble.startHeatBench(selection);
      } else {
        await ble.startCustomHeatBench(customTarget);
      }
    } catch (_) {
      // BleService exposes the command error through bleErrorProvider.
    }
  }

  Future<void> _startMotorBench(MotorBenchPattern pattern, int level) async {
    try {
      await ref.read(bleServiceProvider).startMotorBench(pattern, level);
    } catch (_) {
      // BleService exposes the command error through bleErrorProvider.
    }
  }

  Future<void> _stopOutput(Future<void> Function(BleService) action) async {
    try {
      await action(ref.read(bleServiceProvider));
    } catch (_) {
      // BleService exposes the command error through bleErrorProvider.
    }
  }

  Future<void> _connectDiscovered(DiscoveredWearable item) async {
    final bleService = ref.read(bleServiceProvider);
    await bleService.connect(item.device);
    if (mounted && bleService.isConnected) {
      await ref
          .read(wearableConfigProvider.notifier)
          .setConfiguredDevice(id: item.device.remoteId.str, name: item.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bleService = ref.watch(bleServiceProvider);
    final status =
        ref.watch(bleConnectionStatusProvider).value ??
        bleService.connectionStatus;
    final discovered =
        ref.watch(discoveredWearablesProvider).value ??
        bleService.discoveredDevices;
    final error = ref.watch(bleErrorProvider).value ?? bleService.errorMessage;
    final isBusy = ref.watch(bleIsBusyProvider).value ?? bleService.isBusy;
    final deviceStatus =
        ref.watch(wearableStatusProvider).value ?? bleService.deviceStatus;
    final config = ref.watch(wearableConfigProvider);
    final reviews =
        ref.watch(wearableSessionReviewProvider).value ??
        const <WearableSessionRecord>[];
    final activeSessionStartedAt =
        ref.watch(activeWearableSessionStartProvider).value ??
        bleService.activeSessionStartedAt;

    final isConnected = status == BleConnectionStatus.connected;
    final isScanning = status == BleConnectionStatus.scanning;
    final isConnecting = status == BleConnectionStatus.connecting;
    final showDiscovery = !config.isConfigured && !isConnected;

    return Scaffold(
      appBar: AppBar(title: const Text('MenoMate Wearable')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // 1. Connection & Identity Card
              _DeviceCard(
                colorScheme: colorScheme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color:
                                (isConnected
                                        ? colorScheme.primary
                                        : colorScheme.secondary)
                                    .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: (isScanning || isConnecting)
                              ? Padding(
                                  padding: const EdgeInsets.all(11),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colorScheme.primary,
                                  ),
                                )
                              : Icon(
                                  isConnected
                                      ? Icons.bluetooth_connected_rounded
                                      : Icons.bluetooth_disabled_rounded,
                                  color: isConnected
                                      ? colorScheme.primary
                                      : colorScheme.secondary,
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                config.configuredDeviceName ??
                                    (isConnected
                                        ? 'MenoMate Wearable'
                                        : 'No wearable paired'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                status.displayName,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isConnected
                                      ? colorScheme.primary
                                      : colorScheme.secondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (error != null && error.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer.withValues(
                            alpha: 0.4,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          error,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (isConnected)
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => bleService.disconnect(),
                              icon: const Icon(
                                Icons.link_off_rounded,
                                size: 18,
                              ),
                              label: const Text('Disconnect'),
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: isConnecting
                                  ? null
                                  : () {
                                      if (isScanning) {
                                        bleService.stopScan();
                                      } else {
                                        bleService.startScan();
                                      }
                                    },
                              icon: Icon(
                                isScanning
                                    ? Icons.stop_rounded
                                    : Icons.bluetooth_searching_rounded,
                              ),
                              label: Text(
                                isScanning
                                    ? 'Stop Scan'
                                    : (config.isConfigured
                                          ? 'Scan to Reconnect'
                                          : 'Scan for Wearable'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (!isConnected && !isScanning && config.isConfigured)
                      TextButton(
                        onPressed: isConnecting
                            ? null
                            : () => bleService.connectSaved(
                                config.configuredDeviceId!,
                              ),
                        child: const Text('Reconnect to saved wearable'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. Discovery list (shown in discovery mode or while scanning)
              if (showDiscovery || isScanning || discovered.isNotEmpty) ...[
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Nearby wearables',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (discovered.isEmpty)
                        Text(
                          isScanning
                              ? 'Searching for nearby MenoMate wearables…'
                              : 'Power on the wearable and scan. If Android asks, enter the PIN supplied with your wearable.',
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.secondary,
                            height: 1.4,
                          ),
                        )
                      else
                        for (final item in discovered)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.sensors_rounded,
                              color: colorScheme.primary,
                            ),
                            title: Text(
                              item.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              'Signal: ${item.rssi} dBm',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.secondary,
                              ),
                            ),
                            trailing: FilledButton.tonal(
                              onPressed: isConnecting
                                  ? null
                                  : () => _connectDiscovered(item),
                              child: const Text('Connect'),
                            ),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (!showDiscovery) ...[
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: WearableControlPanel(
                    isConnected: isConnected,
                    status: deviceStatus,
                    isBusy: isBusy,
                    onMotorStart: _startMotorBench,
                    onMotorStop: () => _stopOutput((ble) => ble.allOff()),
                    onStopHeat: () =>
                        _stopOutput((ble) => ble.stopWearableHeat()),
                    onStopVibration: () =>
                        _stopOutput((ble) => ble.stopWearableVibration()),
                    onHeatStart: _startHeatBench,
                    onCustomHeatStart: (target) => _startHeatBench(
                      HeatBenchSelection.custom,
                      customTarget: target,
                    ),
                    activeSessionStartedAt: activeSessionStartedAt,
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (reviews.isNotEmpty) ...[
                _SessionReviewCard(
                  key: ValueKey(
                    '${reviews.first.startedAt.microsecondsSinceEpoch}_${reviews.first.endedAt.microsecondsSinceEpoch}',
                  ),
                  session: reviews.first,
                  colorScheme: colorScheme,
                ),
                const SizedBox(height: 16),
              ],
              _TherapyHistoryCard(colorScheme: colorScheme),
              const SizedBox(height: 16),
              if (config.isConfigured)
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Paired Wearable',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              config.configuredDeviceName ??
                                  'MenoMate Wearable',
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final forgotBond = await bleService.forgetSaved(
                            config.configuredDeviceId!,
                          );
                          if (!mounted) return;
                          await ref
                              .read(wearableConfigProvider.notifier)
                              .clearConfiguredDevice();
                          if (context.mounted && !forgotBond) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Wearable removed from MenoMate. To remove its Bluetooth pairing too, forget it in Android Bluetooth settings.',
                                ),
                              ),
                            );
                          }
                        },
                        child: const Text('Forget'),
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

class _TherapyHistoryCard extends ConsumerWidget {
  final ColorScheme colorScheme;

  const _TherapyHistoryCard({required this.colorScheme});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    if (user == null) {
      return _DeviceCard(
        colorScheme: colorScheme,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Therapy history',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Sign in to view saved wearable sessions.',
              style: TextStyle(fontSize: 13, color: colorScheme.secondary),
            ),
          ],
        ),
      );
    }

    final historyAsync = ref.watch(therapyHistoryProvider);
    return _DeviceCard(
      colorScheme: colorScheme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Therapy history',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                tooltip: 'Refresh therapy history',
                onPressed: () => ref.invalidate(therapyHistoryProvider),
              ),
            ],
          ),
          historyAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
            error: (_, _) => Text(
              'Saved therapy history is unavailable offline. Reconnect to sync.',
              style: TextStyle(fontSize: 13, color: colorScheme.secondary),
            ),
            data: (sessions) {
              if (sessions.isEmpty) {
                return Text(
                  'No saved wearable sessions yet.',
                  style: TextStyle(fontSize: 13, color: colorScheme.secondary),
                );
              }
              final recent = sessions.take(6).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < recent.length; i++) ...[
                    _TherapyHistoryRow(
                      session: recent[i],
                      colorScheme: colorScheme,
                    ),
                    if (i < recent.length - 1)
                      Divider(
                        height: 16,
                        color: colorScheme.outline.withValues(alpha: 0.6),
                      ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TherapyHistoryRow extends StatelessWidget {
  final TherapySessionResponse session;
  final ColorScheme colorScheme;

  const _TherapyHistoryRow({required this.session, required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    final hasHeat = session.targetTemperatureC != null;
    final hasVibration =
        session.vibrationMode != null && session.vibrationMode != 'off';
    final title = formatSessionTitle(
      hasHeat: hasHeat,
      hasVibration: hasVibration,
    );
    final dateAndDuration = formatSessionDateTimeAndDuration(
      session.startedAt,
      session.endedAt,
    );
    final settings = formatSessionSettings(
      heatTargetC: session.targetTemperatureC,
      vibrationMode: session.vibrationMode,
      vibrationIntensity: session.vibrationIntensity,
    );
    final feedback =
        _formatFeedback(session.feedback) ??
        (session.noticedImprovement == true
            ? 'Helped'
            : session.noticedImprovement == false
            ? 'Did not help'
            : null);
    final pain = session.painBefore != null && session.painAfter != null
        ? 'Pain ${session.painBefore}/10 → ${session.painAfter}/10'
        : session.painBefore != null
        ? 'Pain before ${session.painBefore}/10'
        : session.painAfter != null
        ? 'Pain after ${session.painAfter}/10'
        : null;
    final outcome = [?pain, ?feedback].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          dateAndDuration,
          style: TextStyle(fontSize: 12, color: colorScheme.secondary),
        ),
        const SizedBox(height: 2),
        Text(
          settings,
          style: TextStyle(fontSize: 12.5, color: colorScheme.onSurface),
        ),
        if (outcome.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            outcome,
            style: TextStyle(fontSize: 12, color: colorScheme.secondary),
          ),
        ],
      ],
    );
  }

  String? _formatFeedback(String? raw) {
    switch (raw) {
      case 'just_right':
        return 'Felt just right';
      case 'too_hot':
        return 'Felt too warm';
      case 'insufficient_relief':
        return 'Needed more relief';
      default:
        return null;
    }
  }
}

class _SessionReviewCard extends ConsumerStatefulWidget {
  final WearableSessionRecord session;
  final ColorScheme colorScheme;

  const _SessionReviewCard({
    super.key,
    required this.session,
    required this.colorScheme,
  });

  @override
  ConsumerState<_SessionReviewCard> createState() => _SessionReviewCardState();
}

class _SessionReviewCardState extends ConsumerState<_SessionReviewCard> {
  bool? _helped;
  int? _painBefore;
  int? _painAfter;
  bool _saving = false;

  Future<void> _submit() async {
    if (_saving) return;
    if (ref.read(authStateProvider).value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Signing in is required to save this session to your account.',
          ),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final ble = ref.read(bleServiceProvider);
    try {
      await ref
          .read(apiServiceProvider)
          .saveWearableSession(
            widget.session,
            helped: _helped,
            painBefore: _painBefore,
            painAfter: _painAfter,
          );
      ble.dismissSessionReview(widget.session);
      ref.invalidate(therapyHistoryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Session saved')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save session. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.colorScheme;
    final isSignedIn = ref.watch(authStateProvider).value != null;
    final bleService = ref.read(bleServiceProvider);
    final heatTarget = widget.session.effectiveHeatTargetC;
    final pattern = widget.session.effectivePattern;
    final level = widget.session.effectiveLevel;
    final title = formatSessionTitle(
      hasHeat: heatTarget != null,
      hasVibration: pattern != null,
    );
    final dateAndDuration = formatSessionDateTimeAndDuration(
      widget.session.startedAt,
      widget.session.endedAt,
      interrupted: widget.session.interrupted,
    );
    final settings = formatSessionSettings(
      heatTargetC: heatTarget,
      vibrationMode: pattern?.name,
      vibrationLevel: level,
    );

    return _DeviceCard(
      colorScheme: scheme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent session',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.secondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            dateAndDuration,
            style: TextStyle(fontSize: 12.5, color: scheme.secondary),
          ),
          const SizedBox(height: 2),
          Text(
            settings,
            style: TextStyle(fontSize: 13, color: scheme.onSurface),
          ),
          const SizedBox(height: 12),
          const Text(
            'Did it help?',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Yes'),
                selected: _helped == true,
                onSelected: _saving
                    ? null
                    : (selected) =>
                          setState(() => _helped = selected ? true : null),
              ),
              ChoiceChip(
                label: const Text('No'),
                selected: _helped == false,
                onSelected: _saving
                    ? null
                    : (selected) =>
                          setState(() => _helped = selected ? false : null),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 6, bottom: 6),
              title: const Text(
                'Pain ratings (optional)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
              ),
              children: [
                DropdownButtonFormField<int?>(
                  initialValue: _painBefore,
                  decoration: const InputDecoration(
                    labelText: 'Before the session',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Not rated'),
                    ),
                    for (var score = 0; score <= 10; score++)
                      DropdownMenuItem<int?>(
                        value: score,
                        child: Text('$score / 10'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _painBefore = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: _painAfter,
                  decoration: const InputDecoration(
                    labelText: 'After the session',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Not rated'),
                    ),
                    for (var score = 0; score <= 10; score++)
                      DropdownMenuItem<int?>(
                        value: score,
                        child: Text('$score / 10'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _painAfter = v),
                ),
              ],
            ),
          ),
          if (!isSignedIn) ...[
            const SizedBox(height: 4),
            Text(
              'Sign in to save this session to your account.',
              style: TextStyle(fontSize: 12.5, color: scheme.secondary),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save session'),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => bleService.dismissSessionReview(widget.session),
                child: const Text('Discard session'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final Widget child;

  const _DeviceCard({required this.colorScheme, required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}
