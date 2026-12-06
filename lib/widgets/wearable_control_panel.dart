import 'package:flutter/material.dart';

import '../models/wearable_state.dart';

class WearableControlPanel extends StatelessWidget {
  const WearableControlPanel({
    super.key,
    required this.isConnected,
    required this.status,
  });

  final bool isConnected;
  final WearableDeviceStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasStatus = isConnected && status.rawJson != null;
    final statusMessage = !isConnected
        ? 'Reconnect to see live device status.'
        : !hasStatus
        ? 'Connected. Waiting for the wearable to report its status.'
        : status.isHeaterActive || status.isMotorActive
        ? 'The wearable reports active heat or vibration.'
        : 'The wearable reports no active heat or vibration.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Wearable controls', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, color: colors.onSecondaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Controls are locked while the prototype undergoes safety validation.',
                    style: TextStyle(color: colors.onSecondaryContainer),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(statusMessage, style: theme.textTheme.bodyMedium),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.power_settings_new),
          title: const Text('Power'),
          subtitle: hasStatus ? Text(status.isPowerOn ? 'On' : 'Off') : null,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.local_fire_department_outlined),
          title: const Text('Heat'),
          subtitle: hasStatus ? Text(status.heatLevel.label) : null,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.vibration),
          title: const Text('Vibration'),
          subtitle: hasStatus ? Text(status.motorMode.label) : null,
        ),
      ],
    );
  }
}
