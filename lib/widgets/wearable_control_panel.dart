import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/wearable_state.dart';

class WearableControlPanel extends StatelessWidget {
  const WearableControlPanel({
    super.key,
    required this.isConnected,
    required this.status,
    this.isBusy = false,
    this.onMotorStart,
    this.onMotorStop,
    this.onStopHeat,
    this.onStopVibration,
    this.onHeatStart,
    this.onCustomHeatStart,
    this.activeSessionStartedAt,
    this.clock,
  });

  final bool isConnected;
  final WearableDeviceStatus status;
  final bool isBusy;
  final void Function(MotorBenchPattern, int)? onMotorStart;
  final VoidCallback? onMotorStop;
  final VoidCallback? onStopHeat;
  final VoidCallback? onStopVibration;
  final ValueChanged<HeatBenchSelection>? onHeatStart;
  final ValueChanged<int>? onCustomHeatStart;
  final DateTime? activeSessionStartedAt;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final bench = status.motorBench;
    if (isConnected && bench != null && bench.connected) {
      if (kReleaseMode && bench.version < 4) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Update the wearable firmware to use the current controls.',
            ),
            if (bench.pattern != null || bench.heat?.selection != null)
              OutlinedButton(onPressed: onMotorStop, child: const Text('Stop')),
          ],
        );
      }
      return _MotorBenchControls(
        status: bench,
        isBusy: isBusy,
        onStart: onMotorStart,
        onStop: onMotorStop,
        onStopHeat: onStopHeat,
        onStopVibration: onStopVibration,
        onHeatStart: onHeatStart,
        onCustomHeatStart: onCustomHeatStart,
        activeSessionStartedAt: activeSessionStartedAt,
        clock: clock,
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
                    'Heat and vibration controls appear when the wearable is ready.',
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

class _ActiveSessionTimerBanner extends StatefulWidget {
  const _ActiveSessionTimerBanner({required this.startedAt, this.clock});

  final DateTime startedAt;
  final DateTime Function()? clock;

  @override
  State<_ActiveSessionTimerBanner> createState() =>
      _ActiveSessionTimerBannerState();
}

class _ActiveSessionTimerBannerState extends State<_ActiveSessionTimerBanner>
    with WidgetsBindingObserver {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = (widget.clock ?? DateTime.now)();
    final elapsed = now.difference(widget.startedAt);
    final totalSecs = elapsed.inSeconds < 0 ? 0 : elapsed.inSeconds;
    final mins = (totalSecs ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.timer_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Active session',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '$mins:$secs',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: scheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MotorBenchControls extends StatefulWidget {
  const _MotorBenchControls({
    required this.status,
    required this.isBusy,
    required this.onStart,
    required this.onStop,
    required this.onStopHeat,
    required this.onStopVibration,
    required this.onHeatStart,
    required this.onCustomHeatStart,
    this.activeSessionStartedAt,
    this.clock,
  });

  final MotorBenchStatus status;
  final bool isBusy;
  final void Function(MotorBenchPattern, int)? onStart;
  final VoidCallback? onStop;
  final VoidCallback? onStopHeat;
  final VoidCallback? onStopVibration;
  final ValueChanged<HeatBenchSelection>? onHeatStart;
  final ValueChanged<int>? onCustomHeatStart;
  final DateTime? activeSessionStartedAt;
  final DateTime Function()? clock;

  @override
  State<_MotorBenchControls> createState() => _MotorBenchControlsState();
}

class _MotorBenchControlsState extends State<_MotorBenchControls> {
  MotorBenchPattern _pattern = MotorBenchPattern.steady;
  int _level = 1;
  HeatBenchSelection _heatSelection = HeatBenchSelection.comparison;
  int _customTarget = 38;
  Future<bool>? _notificationsEnabled;

  Future<bool> _notificationStatus({bool request = false}) async {
    try {
      final permission = request
          ? await Permission.notification.request()
          : await Permission.notification.status;
      return permission.isGranted;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final wearable = status.version >= 4;
    final active = status.pattern;
    final heat = status.heat;
    final heatActive = heat?.selection != null;
    final idle = active == null && !heatActive && !widget.isBusy;
    final canStart =
        status.motorReady &&
        !widget.isBusy &&
        active == null &&
        (!heatActive ||
            (status.supportsConcurrentActuators &&
                heat!.selection != HeatBenchSelection.comparison));
    final temperature = status.estimatedTemperature;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.activeSessionStartedAt != null) ...[
          _ActiveSessionTimerBanner(
            startedAt: widget.activeSessionStartedAt!,
            clock: widget.clock,
          ),
          const SizedBox(height: 12),
        ],
        if (status.supportsIndividualStops && heatActive && active != null) ...[
          OutlinedButton(
            onPressed: widget.onStop,
            child: const Text('Stop both'),
          ),
          const SizedBox(height: 12),
        ],
        if (wearable &&
            idle &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android)
          FutureBuilder<bool>(
            future: _notificationsEnabled ??= _notificationStatus(),
            builder: (context, snapshot) => snapshot.data == false
                ? TextButton(
                    onPressed: () => setState(() {
                      _notificationsEnabled = _notificationStatus(
                        request: true,
                      );
                    }),
                    child: const Text(
                      'Allow notifications for screen-off sessions',
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        if (wearable && heat != null) ...[
          _heatControls(
            heat,
            !widget.isBusy &&
                !heatActive &&
                (active == null || status.supportsConcurrentActuators),
            temperature != null,
            status.faultFlags,
            theme,
          ),
          if (!status.supportsIndividualStops && !idle)
            OutlinedButton(
              onPressed: widget.onStop,
              child: Text(heatActive && active != null ? 'Stop both' : 'Stop'),
            ),
          const Divider(height: 28),
        ],
        Text(
          wearable ? 'Vibration' : 'Vibration bench test',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (!wearable)
          Text(
            heat == null
                ? 'Run the prototype off-body. Phone-controlled heat is locked.'
                : 'Run the prototype off-body with the verified bench setup.',
          ),
        const SizedBox(height: 12),
        Text(
          !status.motorReady
              ? (status.version >= 5 && (status.faultFlags & 1) == 0
                    ? 'Complete Bluetooth pairing to enable vibration.'
                    : 'Vibration is unavailable. Check the wearable and reconnect.')
              : active == null
              ? (wearable ? 'Choose a pattern and intensity' : 'Motor off')
              : '${active.label} running · Level ${status.level}'
                    '${wearable || status.motorOutputOn ? '' : ' · Pause'}',
          style: theme.textTheme.bodyMedium,
        ),
        if (!wearable && temperature != null)
          Text(
            '${heat?.calibrated == true ? 'Calibrated' : 'Estimated'} '
            'NTC temperature ${temperature.toStringAsFixed(1)} °C',
          ),
        if (!wearable && (status.faultFlags & 2) != 0)
          const Text('NTC reading unavailable.'),
        if (!wearable && (status.faultFlags & 4) != 0)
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
        if (status.supportsIndividualStops && active != null)
          FilledButton.tonal(
            onPressed: widget.onStopVibration,
            child: const Text('Stop vibration'),
          )
        else
          FilledButton(
            onPressed: canStart && widget.onStart != null
                ? () => widget.onStart!(_pattern, _level)
                : null,
            child: Text(wearable ? 'Start vibration' : 'Run for 5 seconds'),
          ),
        if (!wearable && heat != null) ...[
          const SizedBox(height: 12),
          _heatControls(
            heat,
            idle,
            temperature != null,
            status.faultFlags,
            theme,
          ),
        ],
        if (!wearable)
          OutlinedButton(onPressed: widget.onStop, child: const Text('Stop')),
      ],
    );
  }

  Widget _heatControls(
    HeatBenchStatus heat,
    bool idle,
    bool sensorValid,
    int faults,
    ThemeData theme,
  ) {
    final wearable = widget.status.version >= 4;
    final canStart =
        idle &&
        (!wearable || heat.calibrated) &&
        sensorValid &&
        heat.cutoffVerified &&
        heat.armed &&
        (faults & 4) == 0 &&
        widget.onHeatStart != null;
    final choices = heat.calibrated
        ? HeatBenchSelection.values
              .where(
                (choice) =>
                    (!wearable || choice != HeatBenchSelection.comparison) &&
                    (choice != HeatBenchSelection.custom ||
                        widget.status.version >= 3),
              )
              .toList()
        : [HeatBenchSelection.comparison];
    final selection = choices.contains(_heatSelection)
        ? _heatSelection
        : wearable
        ? HeatBenchSelection.low
        : HeatBenchSelection.comparison;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          wearable ? 'Heat' : 'Heater bench test',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (wearable && heat.selection != null)
          Text('Heat active · Target ${heat.target} °C')
        else if (wearable && (faults & 6) != 0)
          const Text('Heat unavailable after a sensor or heater fault.')
        else if (wearable && !heat.calibrated)
          const Text('Heat requires temperature sensor calibration.')
        else if (heat.selection != null)
          Text(
            'Target ${heat.target} °C · ${heat.outputOn ? 'Heater on' : 'Heater resting'}',
          )
        else if (!heat.cutoffVerified)
          const Text('Heat locked until the independent cutoff is verified.')
        else if (!heat.armed)
          Text(
            widget.status.version >= 5
                ? 'Complete Bluetooth pairing to enable heat.'
                : wearable
                ? 'Hold BOOT on the connected wearable to enable heat.'
                : 'Heat is locked for this connection. Send q over USB to arm a heat bench session.',
          )
        else if (!heat.calibrated)
          const Text(
            'Only the 37 °C thermometer comparison is available until calibration is verified.',
          ),
        if (heat.armed && (!wearable || heat.calibrated)) ...[
          const SizedBox(height: 8),
          if (wearable && sensorValid)
            Text(
              'Pad sensor ${widget.status.estimatedTemperature!.toStringAsFixed(1)} °C',
            )
          else if (!wearable)
            const Text(
              'Keep MenoMate in the foreground and watch the contact thermometer.',
            ),
          Wrap(
            spacing: 8,
            children: [
              for (final choice in choices)
                ChoiceChip(
                  label: Text(choice.labelForVersion(widget.status.version)),
                  selected: choice == selection,
                  onSelected: canStart
                      ? (_) => setState(() => _heatSelection = choice)
                      : null,
                ),
            ],
          ),
          if (selection == HeatBenchSelection.custom) ...[
            Text(
              'Custom target $_customTarget °C',
              style: theme.textTheme.labelLarge,
            ),
            Slider(
              value: _customTarget.toDouble(),
              min: MotorBenchStatus.minCustomHeat.toDouble(),
              max: MotorBenchStatus.maxCustomHeat.toDouble(),
              divisions:
                  MotorBenchStatus.maxCustomHeat -
                  MotorBenchStatus.minCustomHeat,
              label: '$_customTarget °C',
              onChanged: canStart
                  ? (value) => setState(() => _customTarget = value.round())
                  : null,
            ),
          ],
          if (widget.status.supportsIndividualStops && heat.selection != null)
            FilledButton.tonal(
              onPressed: widget.onStopHeat,
              child: const Text('Stop heat'),
            )
          else
            FilledButton(
              onPressed: !canStart
                  ? null
                  : selection == HeatBenchSelection.custom
                  ? widget.onCustomHeatStart == null
                        ? null
                        : () => widget.onCustomHeatStart!(_customTarget)
                  : () => widget.onHeatStart!(selection),
              child: Text(wearable ? 'Start heat' : 'Start heat test'),
            ),
        ],
      ],
    );
  }
}
