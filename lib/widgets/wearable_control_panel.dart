import 'package:flutter/material.dart';

import '../models/wearable_state.dart';

class WearableControlPanel extends StatelessWidget {
  const WearableControlPanel({
    super.key,
    required this.isConnected,
    required this.status,
    this.isBusy = false,
    this.onMotorStart,
    this.onMotorStop,
  });

  final bool isConnected;
  final WearableDeviceStatus status;
  final bool isBusy;
  final void Function(MotorBenchPattern, int)? onMotorStart;
  final VoidCallback? onMotorStop;

  @override
  Widget build(BuildContext context) {
    final bench = status.motorBench;
    if (isConnected && bench?.connected == true) {
      return _MotorBenchControls(
        status: bench!,
        isBusy: isBusy,
        onStart: onMotorStart,
        onStop: onMotorStop,
      );
    }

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

class _MotorBenchControls extends StatefulWidget {
  const _MotorBenchControls({
    required this.status,
    required this.isBusy,
    required this.onStart,
    required this.onStop,
  });

  final MotorBenchStatus status;
  final bool isBusy;
  final void Function(MotorBenchPattern, int)? onStart;
  final VoidCallback? onStop;

  @override
  State<_MotorBenchControls> createState() => _MotorBenchControlsState();
}

class _MotorBenchControlsState extends State<_MotorBenchControls> {
  MotorBenchPattern _pattern = MotorBenchPattern.steady;
  int _level = 1;

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final active = status.pattern;
    final canStart = status.motorReady && active == null && !widget.isBusy;
    final temperature = status.estimatedTemperature;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Vibration bench test', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'Run the prototype off-body. Phone-controlled heat is locked.',
        ),
        const SizedBox(height: 12),
        Text(
          !status.motorReady
              ? 'Motor unavailable. Check the wearable over USB.'
              : active == null
              ? 'Motor off'
              : '${active.label} running · Level ${status.level}'
                    '${status.motorOutputOn ? '' : ' · Pause'}',
          style: theme.textTheme.bodyMedium,
        ),
        if (temperature != null)
          Text(
            'Estimated NTC temperature ${temperature.toStringAsFixed(1)} °C',
          ),
        if ((status.faultFlags & 2) != 0)
          const Text('NTC reading unavailable.'),
        if ((status.faultFlags & 4) != 0)
          const Text('Heater fault recorded. Check the USB log.'),
        const SizedBox(height: 12),
        Text('Pattern', style: theme.textTheme.labelLarge),
        Wrap(
          spacing: 8,
          children: [
            for (final pattern in MotorBenchPattern.values)
              ChoiceChip(
                label: Text(pattern.label),
                selected: _pattern == pattern,
                onSelected: canStart
                    ? (_) => setState(() => _pattern = pattern)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Intensity', style: theme.textTheme.labelLarge),
        Wrap(
          spacing: 8,
          children: [
            for (final level in [1, 2, 3])
              ChoiceChip(
                label: Text('Level $level'),
                selected: _level == level,
                onSelected: canStart
                    ? (_) => setState(() => _level = level)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: canStart && widget.onStart != null
                  ? () => widget.onStart!(_pattern, _level)
                  : null,
              child: const Text('Run for 5 seconds'),
            ),
            OutlinedButton(onPressed: widget.onStop, child: const Text('Stop')),
          ],
        ),
      ],
    );
  }
}
