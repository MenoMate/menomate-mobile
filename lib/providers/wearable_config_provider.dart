import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class WearableConfigState {
  final String? configuredDeviceId;
  final String? configuredDeviceName;

  /// Hardware prototype is undergoing thermal/safety redesign.
  /// Actuator controls remain gated until verified hardware safety is ready.
  final bool hardwareSafetyValidated;

  const WearableConfigState({
    this.configuredDeviceId,
    this.configuredDeviceName,
    this.hardwareSafetyValidated = false,
  });

  bool get isConfigured =>
      configuredDeviceId != null && configuredDeviceId!.isNotEmpty;

  WearableConfigState copyWith({
    String? configuredDeviceId,
    String? configuredDeviceName,
    bool clearDevice = false,
    bool? hardwareSafetyValidated,
  }) {
    return WearableConfigState(
      configuredDeviceId:
          clearDevice ? null : (configuredDeviceId ?? this.configuredDeviceId),
      configuredDeviceName: clearDevice
          ? null
          : (configuredDeviceName ?? this.configuredDeviceName),
      hardwareSafetyValidated:
          hardwareSafetyValidated ?? this.hardwareSafetyValidated,
    );
  }
}

class WearableConfigNotifier extends Notifier<WearableConfigState> {
  static const _kDeviceId = 'wearable_configured_id';
  static const _kDeviceName = 'wearable_configured_name';

  bool _loaded = false;

  @override
  WearableConfigState build() {
    if (!_loaded) {
      _loaded = true;
      Future.microtask(_load);
    }
    return const WearableConfigState();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(_kDeviceId);
      final name = prefs.getString(_kDeviceName);
      if (id != null && id.isNotEmpty) {
        state = state.copyWith(
          configuredDeviceId: id,
          configuredDeviceName: name ?? 'MenoMate Wearable',
        );
      }
    } catch (_) {
      // Non-fatal; user can pair from Device screen.
    }
  }

  Future<void> setConfiguredDevice({
    required String id,
    required String name,
  }) async {
    state = state.copyWith(
      configuredDeviceId: id,
      configuredDeviceName: name,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDeviceId, id);
      await prefs.setString(_kDeviceName, name);
    } catch (_) {}
  }

  Future<void> clearConfiguredDevice() async {
    state = state.copyWith(clearDevice: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kDeviceId);
      await prefs.remove(_kDeviceName);
    } catch (_) {}
  }
}

final wearableConfigProvider =
    NotifierProvider<WearableConfigNotifier, WearableConfigState>(
      WearableConfigNotifier.new,
    );
