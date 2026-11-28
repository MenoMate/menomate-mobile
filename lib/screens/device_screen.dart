import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device.dart';
import '../models/wearable_state.dart';
import '../providers/offline_mode_provider.dart';
import '../providers/wearable_config_provider.dart';
import '../services/api_service.dart';
import '../services/ble_service.dart';

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  final _identifierController = TextEditingController();
  bool _isRegistering = false;

  @override
  void dispose() {
    _identifierController.dispose();
    super.dispose();
  }

  Future<void> _connectDiscovered(DiscoveredWearable item) async {
    final bleService = ref.read(bleServiceProvider);
    await bleService.connect(item.device);
    if (bleService.isConnected) {
      await ref.read(wearableConfigProvider.notifier).setConfiguredDevice(
            id: item.device.remoteId.str,
            name: item.name,
          );
    }
  }

  Future<void> _registerIdentifier() async {
    final id = _identifierController.text.trim();
    if (id.isEmpty) return;
    setState(() => _isRegistering = true);
    try {
      final api = ref.read(apiServiceProvider);
      await api.registerDevice(DeviceCreate(deviceIdentifier: id));
      await ref.read(wearableConfigProvider.notifier).setConfiguredDevice(
            id: id,
            name: 'MenoMate Wearable',
          );
      _identifierController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Device registered to your account.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not register device: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isRegistering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bleService = ref.watch(bleServiceProvider);
    final status =
        ref.watch(bleConnectionStatusProvider).value ?? bleService.connectionStatus;
    final discovered =
        ref.watch(discoveredWearablesProvider).value ?? bleService.discoveredDevices;
    final error = ref.watch(bleErrorProvider).value ?? bleService.errorMessage;
    final deviceStatus =
        ref.watch(wearableStatusProvider).value ?? bleService.deviceStatus;
    final config = ref.watch(wearableConfigProvider);
    final offline = ref.watch(isOfflineTrackingProvider);

    final isConnected = status == BleConnectionStatus.connected;
    final isScanning = status == BleConnectionStatus.scanning;
    final isConnecting = status == BleConnectionStatus.connecting;
    final showDiscovery = !config.isConfigured && !isConnected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('MenoMate Wearable'),
      ),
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
                            color: (isConnected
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
                          color: colorScheme.errorContainer.withValues(alpha: 0.4),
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
                              icon: const Icon(Icons.link_off_rounded, size: 18),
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
                        'Available Devices',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (discovered.isEmpty)
                        Text(
                          isScanning
                              ? 'Searching nearby for MenoMate wearables...'
                              : 'Tap "Scan for Wearable" above while your device is powered on nearby.',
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

              // 3. Controls & Safety Gate (shown when configured or connected)
              if (!showDiscovery) ...[
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            config.hardwareSafetyValidated
                                ? Icons.verified_user_outlined
                                : Icons.shield_outlined,
                            color: colorScheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Wearable Controls & Safety',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (!config.hardwareSafetyValidated)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: colorScheme.primary.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            'Actuator controls (heater and vibration) are disabled while the wearable prototype undergoes thermal and electrical safety validation. Connection status and session tracking remain available.',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        'Capabilities: Thermal comfort relay · Vibration motor',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Reported device state: Power ${deviceStatus.isPowerOn ? 'ON' : 'OFF'} · Heat ${deviceStatus.heatLevel.label} · Motor ${deviceStatus.motorMode.label}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 4. Session Status & Truthful Lifecycle
                _DeviceCard(
                  colorScheme: colorScheme,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Session Status',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isConnected
                            ? 'Ready — no active actuator session running. Commands are only marked acknowledged or completed when confirmed by the device.'
                            : 'Disconnected — connect your wearable to view live hardware status.',
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.secondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // 5. Developer / Account Registration & Diagnostics (collapsed)
              _DeviceCard(
                colorScheme: colorScheme,
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 8),
                  title: const Text(
                    'Account Registration & Diagnostics',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Link device ID to account and view BLE diagnostics',
                    style: TextStyle(fontSize: 12, color: colorScheme.secondary),
                  ),
                  children: [
                    if (!offline) ...[
                      TextField(
                        controller: _identifierController,
                        decoration: const InputDecoration(
                          labelText: 'Device identifier or MAC',
                          hintText: 'e.g. 00:1A:2B:3C:4D:5E',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _isRegistering ? null : _registerIdentifier,
                          child: _isRegistering
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Register Device to Account'),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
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
                    if (config.isConfigured) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () async {
                            await bleService.disconnect();
                            await ref
                                .read(wearableConfigProvider.notifier)
                                .clearConfiguredDevice();
                          },
                          child: const Text('Forget Paired Wearable'),
                        ),
                      ),
                    ],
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
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}
