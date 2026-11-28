import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/wearable_state.dart';
import '../providers/wearable_config_provider.dart';
import '../services/ble_service.dart';

/// Compact Home entry point for the dedicated Device/Wearable screen.
///
/// Intentionally contains no actuator controls or raw BLE diagnostics.
class WearableEntryCard extends ConsumerWidget {
  const WearableEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final bleService = ref.watch(bleServiceProvider);
    final statusAsync = ref.watch(bleConnectionStatusProvider);
    final errorAsync = ref.watch(bleErrorProvider);
    final config = ref.watch(wearableConfigProvider);

    final status = statusAsync.value ?? bleService.connectionStatus;
    final error = errorAsync.value ?? bleService.errorMessage;
    final isConnecting = status == BleConnectionStatus.scanning ||
        status == BleConnectionStatus.connecting;
    final isConnected = status == BleConnectionStatus.connected;
    final hasError = !isConnected && !isConnecting && error != null && error.isNotEmpty;

    final String title;
    final String subtitle;
    final IconData icon;
    final Color accent;

    if (isConnected) {
      title = config.configuredDeviceName ?? 'MenoMate Wearable';
      subtitle = 'Connected · Open controls';
      icon = Icons.bluetooth_connected_rounded;
      accent = colorScheme.primary;
    } else if (isConnecting) {
      title = status == BleConnectionStatus.scanning
          ? 'Searching for wearable...'
          : 'Connecting to wearable...';
      subtitle = 'Tap to view progress';
      icon = Icons.bluetooth_searching_rounded;
      accent = colorScheme.primary;
    } else if (hasError) {
      title = 'Connection failed';
      subtitle = '$error · Tap to retry';
      icon = Icons.error_outline_rounded;
      accent = colorScheme.error;
    } else if (config.isConfigured) {
      title = 'Wearable disconnected';
      subtitle = '${config.configuredDeviceName ?? 'MenoMate Wearable'} · Tap to open';
      icon = Icons.bluetooth_disabled_rounded;
      accent = colorScheme.secondary;
    } else {
      title = 'Connect your wearable';
      subtitle = 'Pair your MenoMate device';
      icon = Icons.bluetooth_rounded;
      accent = colorScheme.primary;
    }

    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.outline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push('/device'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: isConnecting
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: accent,
                        ),
                      )
                    : Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: hasError
                            ? colorScheme.error
                            : colorScheme.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
