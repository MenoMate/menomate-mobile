import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Connection state of the wearable device over BLE.
enum BleConnectionStatus {
  disconnected,
  scanning,
  connecting,
  connected,
  disconnecting;

  String get displayName {
    switch (this) {
      case BleConnectionStatus.disconnected:
        return 'Disconnected';
      case BleConnectionStatus.scanning:
        return 'Scanning...';
      case BleConnectionStatus.connecting:
        return 'Connecting...';
      case BleConnectionStatus.connected:
        return 'Connected';
      case BleConnectionStatus.disconnecting:
        return 'Disconnecting...';
    }
  }
}

/// Time-proportioned heat levels for the heating film relay.
///
/// NOTE: This is time-proportioning relay switching, NOT temperature regulation.
/// Do NOT display or describe these as temperatures in degrees Celsius.
enum WearableHeatLevel {
  off(0, 'OFF', '0%'),
  low(1, 'LOW', '20%'),
  medium(2, 'MEDIUM', '35%'),
  high(3, 'HIGH', '50%');

  final int level;
  final String label;
  final String dutyCycle;

  const WearableHeatLevel(this.level, this.label, this.dutyCycle);

  static WearableHeatLevel fromInt(int? val) {
    switch (val) {
      case 1:
        return WearableHeatLevel.low;
      case 2:
        return WearableHeatLevel.medium;
      case 3:
        return WearableHeatLevel.high;
      default:
        return WearableHeatLevel.off;
    }
  }
}

/// Relay-safe vibration motor modes.
///
/// Rapid pulse/tap mode (400ms) is explicitly omitted to protect
/// mechanical relay electrical ratings.
enum WearableMotorMode {
  off('off', 'OFF'),
  steady('steady', 'STEADY'),
  wave('wave', 'WAVE');

  final String wireValue;
  final String label;

  const WearableMotorMode(this.wireValue, this.label);

  static WearableMotorMode fromWire(String? value) {
    switch (value?.toLowerCase()) {
      case 'steady':
      case 'smooth':
        return WearableMotorMode.steady;
      case 'wave':
        return WearableMotorMode.wave;
      default:
        return WearableMotorMode.off;
    }
  }
}

enum MotorBenchPattern {
  steady(1, 'Steady'),
  wave(2, 'Wave'),
  pulse(3, 'Pulse'),
  grain(4, 'Grain');

  const MotorBenchPattern(this.wireValue, this.label);
  final int wireValue;
  final String label;
}

enum HeatBenchSelection {
  low(1, 35, '35 °C'),
  medium(2, 37, '37 °C'),
  high(3, 39, '39 °C'),
  comparison(4, 37, '37 °C comparison'),
  custom(5, 38, 'Custom');

  const HeatBenchSelection(this.wireValue, this.target, this.label);
  final int wireValue;
  final int target;
  final String label;

  int? presetTargetForVersion(int version) {
    if (version < 3) return null;
    return switch (this) {
      low => 36,
      medium => 38,
      high => 41,
      comparison || custom => null,
    };
  }

  String labelForVersion(int version) {
    final preset = presetTargetForVersion(version);
    if (preset == null) return label;
    final name = switch (this) {
      low => 'Low',
      medium => 'Mid',
      high => 'High',
      _ => throw StateError('Only normal heat can have a preset target.'),
    };
    return '$name · $preset °C';
  }
}

class HeatBenchStatus {
  const HeatBenchStatus({
    required this.cutoffVerified,
    required this.calibrated,
    required this.armed,
    required this.outputOn,
    required this.selection,
    required this.target,
  });

  final bool cutoffVerified;
  final bool calibrated;
  final bool armed;
  final bool outputOn;
  final HeatBenchSelection? selection;
  final int? target;
}

/// Versioned DRV8833 bench protocol. Each packet fits a 23-byte MTU.
class MotorBenchStatus {
  static const _magic = [0x4d, 0x4d];
  static const stopCommand = [..._magic, 1, 0];
  static const heatKeepalive = [..._magic, 2, 3];
  static const minCustomHeat = 35;
  static const maxCustomHeat = 42;

  static List<int> stopForVersion(int version) => [..._magic, version, 0];

  static List<int> stopHeatForVersion(int version) => [..._magic, version, 5];

  static List<int> stopVibrationForVersion(int version) => [
    ..._magic,
    version,
    6,
  ];

  static List<int> startCommand(
    MotorBenchPattern pattern,
    int level, {
    int version = 1,
  }) {
    if (level < 1 || level > 3) throw RangeError.range(level, 1, 3);
    return [..._magic, version, 1, pattern.wireValue, level];
  }

  static List<int> startHeatCommand(
    HeatBenchSelection selection, {
    int version = 2,
  }) {
    if (selection == HeatBenchSelection.custom) {
      throw ArgumentError('A custom target needs an explicit temperature.');
    }
    final preset = selection.presetTargetForVersion(version);
    if (preset != null) return startCustomHeatCommand(preset, version: version);
    return [..._magic, version, 2, selection.wireValue];
  }

  static List<int> startCustomHeatCommand(int target, {int version = 3}) {
    if (target < minCustomHeat || target > maxCustomHeat) {
      throw RangeError.range(target, minCustomHeat, maxCustomHeat);
    }
    return [..._magic, version, 4, target];
  }

  static List<int> heatKeepaliveForVersion(int version) => [
    ..._magic,
    version,
    3,
  ];

  final int version;
  final bool connected;
  final bool motorReady;
  final bool motorOutputOn;
  final MotorBenchPattern? pattern;
  final int level;
  final int duty;
  final double? estimatedTemperature;
  final int faultFlags;
  final HeatBenchStatus? heat;

  bool get supportsConcurrentActuators => version >= 6;
  bool get supportsIndividualStops => version >= 7;

  const MotorBenchStatus({
    this.version = 1,
    required this.connected,
    required this.motorReady,
    required this.motorOutputOn,
    required this.pattern,
    required this.level,
    required this.duty,
    required this.estimatedTemperature,
    required this.faultFlags,
    this.heat,
  });

  static MotorBenchStatus? decode(List<int> bytes) {
    if (bytes.length < 3 || bytes[0] != _magic[0] || bytes[1] != _magic[1]) {
      return null;
    }
    final version = bytes[2];
    if (!((version == 1 && bytes.length == 10) ||
            (version >= 2 && version <= 7 && bytes.length == 13)) ||
        bytes[4] < 0 ||
        bytes[4] > MotorBenchPattern.values.length ||
        bytes[5] < 1 ||
        bytes[5] > 3) {
      return null;
    }
    final flags = bytes[3];
    final temperature = (bytes[7] | (bytes[8] << 8)).toSigned(16);
    HeatBenchStatus? heat;
    if (version >= 2) {
      final heatFlags = bytes[10];
      final selection = bytes[11];
      final maxSelection = version == 2 ? 4 : HeatBenchSelection.values.length;
      if (selection < 0 || selection > maxSelection) {
        return null;
      }
      heat = HeatBenchStatus(
        cutoffVerified: (heatFlags & 1) != 0,
        calibrated: (heatFlags & 2) != 0,
        armed: (heatFlags & 4) != 0,
        outputOn: (heatFlags & 8) != 0,
        selection: selection == 0
            ? null
            : HeatBenchSelection.values[selection - 1],
        target: selection == 0 ? null : bytes[12],
      );
    }
    return MotorBenchStatus(
      version: version,
      connected: (flags & 1) != 0,
      motorReady: (flags & 2) != 0,
      motorOutputOn: (flags & 4) != 0,
      pattern: bytes[4] == 0 ? null : MotorBenchPattern.values[bytes[4] - 1],
      level: bytes[5],
      duty: bytes[6],
      estimatedTemperature: (flags & 8) == 0 ? null : temperature / 100,
      faultFlags: bytes[9],
      heat: heat,
    );
  }
}

/// Snapshot of the ESP32 wearable hardware status as reported by the device.
///
/// The ESP32 is the source of truth for the physical actuator state.
class WearableDeviceStatus {
  final bool isConnected;
  final bool isPowerOn;
  final WearableHeatLevel heatLevel;
  final WearableMotorMode motorMode;
  final bool isHeaterActive;
  final bool isMotorActive;
  final String? rawJson;
  final MotorBenchStatus? motorBench;

  const WearableDeviceStatus({
    this.isConnected = false,
    this.isPowerOn = false,
    this.heatLevel = WearableHeatLevel.off,
    this.motorMode = WearableMotorMode.off,
    this.isHeaterActive = false,
    this.isMotorActive = false,
    this.rawJson,
    this.motorBench,
  });

  factory WearableDeviceStatus.fromMotorBench(MotorBenchStatus status) {
    return WearableDeviceStatus(
      isConnected: status.connected,
      isPowerOn: status.pattern != null || status.heat?.selection != null,
      isHeaterActive: status.heat?.outputOn ?? false,
      isMotorActive: status.motorOutputOn,
      motorBench: status,
    );
  }

  factory WearableDeviceStatus.fromJson(Map<String, dynamic> json) {
    return WearableDeviceStatus(
      isConnected: json['connected'] == true,
      isPowerOn: json['on'] == true,
      heatLevel: WearableHeatLevel.fromInt(json['heat'] as int?),
      motorMode: WearableMotorMode.fromWire(json['motor'] as String?),
      isHeaterActive: json['heater_active'] == true || json['hon'] == true,
      isMotorActive: json['motor_active'] == true,
      rawJson: json.toString(),
    );
  }

  WearableDeviceStatus copyWith({
    bool? isConnected,
    bool? isPowerOn,
    WearableHeatLevel? heatLevel,
    WearableMotorMode? motorMode,
    bool? isHeaterActive,
    bool? isMotorActive,
    String? rawJson,
  }) {
    return WearableDeviceStatus(
      isConnected: isConnected ?? this.isConnected,
      isPowerOn: isPowerOn ?? this.isPowerOn,
      heatLevel: heatLevel ?? this.heatLevel,
      motorMode: motorMode ?? this.motorMode,
      isHeaterActive: isHeaterActive ?? this.isHeaterActive,
      isMotorActive: isMotorActive ?? this.isMotorActive,
      rawJson: rawJson ?? this.rawJson,
      motorBench: motorBench,
    );
  }

  @override
  String toString() {
    return 'WearableDeviceStatus(connected: $isConnected, on: $isPowerOn, heat: ${heatLevel.label}, motor: ${motorMode.label}, heatRelay: $isHeaterActive, motorRelay: $isMotorActive)';
  }
}

/// Discovered BLE peripheral during active scanning.
class DiscoveredWearable {
  final BluetoothDevice device;
  final String name;
  final int rssi;

  const DiscoveredWearable({
    required this.device,
    required this.name,
    required this.rssi,
  });
}
