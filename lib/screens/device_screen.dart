import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/therapy.dart';
import '../models/wearable_state.dart';
import '../providers/auth_provider.dart';
import '../providers/wearable_config_provider.dart';
import '../services/api_service.dart';
import '../services/ble_service.dart';
import '../widgets/wearable_control_panel.dart';

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  bool _savingSession = false;

  Future<void> _saveSession(
    WearableSessionRecord session,
    bool? helped, {
    int? painBefore,
    int? painAfter,
  }) async {
    if (_savingSession) return;
    if (ref.read(authStateProvider).value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to save wearable sessions.')),
      );
      return;
    }
    setState(() => _savingSession = true);
    final ble = ref.read(bleServiceProvider);
    try {
      await ref
          .read(apiServiceProvider)
          .saveWearableSession(
            session,
            helped: helped,
            painBefore: painBefore,
            painAfter: painAfter,
          );
      ble.dismissSessionReview(session);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Wearable session saved.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save the session. Try again when connected.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingSession = false);
    }
  }

  Future<void> _reviewPain(WearableSessionRecord session) async {
    int? before;
    int? after;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pain ratings'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, update) in [
              ('Before the session', (int? value) => before = value),
              ('After the session', (int? value) => after = value),
            ])
              DropdownButtonFormField<int>(
                decoration: InputDecoration(labelText: label),
                hint: const Text('Optional · 0–10'),
                items: [
                  for (var score = 0; score <= 10; score++)
                    DropdownMenuItem(value: score, child: Text('$score')),
                ],
                onChanged: update,
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save session'),
          ),
        ],
      ),
    );
    if (mounted && save == true) {
      await _saveSession(session, null, painBefore: before, painAfter: after);
    }
  }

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
                        'Prototype discovery',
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
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (reviews.isNotEmpty) ...[
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reviews.first.interrupted
                            ? 'Interrupted session'
                            : 'Recent session',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Text(
                        'Did this session help? Saved sessions can inform Care if you share Device session history.',
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: _savingSession
                                ? null
                                : () => _saveSession(reviews.first, true),
                            child: const Text('Yes, save'),
                          ),
                          TextButton(
                            onPressed: _savingSession
                                ? null
                                : () => _saveSession(reviews.first, false),
                            child: const Text('No, save'),
                          ),
                          TextButton(
                            onPressed: _savingSession
                                ? null
                                : () => _saveSession(reviews.first, null),
                            child: const Text('Save without feedback'),
                          ),
                          TextButton(
                            onPressed: _savingSession
                                ? null
                                : () => _reviewPain(reviews.first),
                            child: const Text('Add pain ratings'),
                          ),
                          TextButton(
                            onPressed: _savingSession
                                ? null
                                : () => bleService.dismissSessionReview(
                                    reviews.first,
                                  ),
                            child: const Text('Discard'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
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

              if (kDebugMode) ...[
                const SizedBox(height: 16),
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 8),
                    title: const Text(
                      'Developer Diagnostics',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Service UUID: ${BleService.serviceUuid}\n'
                          'Configured ID: ${config.configuredDeviceId ?? 'None'}',
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.secondary,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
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
