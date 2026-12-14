import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/wearable_state.dart';
import '../providers/wearable_config_provider.dart';
import '../services/ble_service.dart';
import '../widgets/wearable_control_panel.dart';

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen>
    with WidgetsBindingObserver {
  Timer? _heatHeartbeat;
  bool _keepHeatForeground = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancelHeatHeartbeat();
  }

  void _cancelHeatHeartbeat() {
    _keepHeatForeground = false;
    _heatHeartbeat?.cancel();
    _heatHeartbeat = null;
  }

  void _updateHeatHeartbeat(WearableDeviceStatus? status) {
    if (!_keepHeatForeground ||
        status?.isConnected != true ||
        status?.motorBench?.heat?.selection == null) {
      _heatHeartbeat?.cancel();
      _heatHeartbeat = null;
      if (status?.isConnected != true) _keepHeatForeground = false;
      return;
    }
    _heatHeartbeat ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) {
        _cancelHeatHeartbeat();
        return;
      }
      unawaited(ref.read(bleServiceProvider).keepHeatBenchAlive());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelHeatHeartbeat();
    super.dispose();
  }

  Future<void> _startHeatBench(
    HeatBenchSelection selection, {
    int? customTarget,
  }) async {
    _keepHeatForeground = true;
    try {
      final ble = ref.read(bleServiceProvider);
      if (customTarget == null) {
        await ble.startHeatBench(selection);
      } else {
        await ble.startCustomHeatBench(customTarget);
      }
    } catch (_) {
      _cancelHeatHeartbeat();
    }
  }

  Future<void> _startMotorBench(MotorBenchPattern pattern, int level) async {
    try {
      await ref.read(bleServiceProvider).startMotorBench(pattern, level);
    } catch (_) {
      // BleService exposes the command error through bleErrorProvider.
    }
  }

  Future<void> _stopMotorBench() async {
    _cancelHeatHeartbeat();
    try {
      await ref.read(bleServiceProvider).allOff();
    } catch (_) {
      // BleService exposes the command error through bleErrorProvider.
    }
  }

  Future<void> _connectDiscovered(DiscoveredWearable item) async {
    final bleService = ref.read(bleServiceProvider);
    await bleService.connect(item.device);
    if (bleService.isConnected) {
      await ref
          .read(wearableConfigProvider.notifier)
          .setConfiguredDevice(id: item.device.remoteId.str, name: item.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(wearableStatusProvider, (_, next) {
      _updateHeatHeartbeat(next.value);
    });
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
                              ? 'Searching for nearby MenoMate prototypes…'
                              : 'Power on your prototype nearby, then tap Scan for Wearable.',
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
                    onMotorStop: _stopMotorBench,
                    onHeatStart: _startHeatBench,
                    onCustomHeatStart: (target) => _startHeatBench(
                      HeatBenchSelection.custom,
                      customTarget: target,
                    ),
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
                          await bleService.disconnect();
                          await ref
                              .read(wearableConfigProvider.notifier)
                              .clearConfiguredDevice();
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
