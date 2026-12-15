import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/therapy.dart';
import '../models/wearable_state.dart';

// ---------- Riverpod Providers ----------

final bleServiceProvider = Provider<BleService>((ref) {
  final service = BleService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// Live connection status stream provider.
final bleConnectionStatusProvider = StreamProvider<BleConnectionStatus>((ref) {
  final service = ref.watch(bleServiceProvider);
  return service.connectionStatusStream;
});

/// Convenience provider returning true when a wearable device is connected.
/// Maintained for seamless integration with existing tabs (e.g. Care/Assistant).
final bleConnectedProvider = Provider<bool>((ref) {
  final service = ref.watch(bleServiceProvider);
  final status = ref.watch(bleConnectionStatusProvider).value;
  return (status ?? service.connectionStatus) == BleConnectionStatus.connected;
});

/// Authoritative actuator and hardware state reported by the ESP32.
final wearableStatusProvider = StreamProvider<WearableDeviceStatus>((ref) {
  final service = ref.watch(bleServiceProvider);
  return service.deviceStatusStream;
});

/// List of discovered wearables found during an active scan.
final discoveredWearablesProvider = StreamProvider<List<DiscoveredWearable>>((
  ref,
) {
  final service = ref.watch(bleServiceProvider);
  return service.discoveredDevicesStream;
});

/// True when a command transmission or GATT operation is currently in-flight.
final bleIsBusyProvider = StreamProvider<bool>((ref) {
  final service = ref.watch(bleServiceProvider);
  return service.isBusyStream;
});

/// Holds the last error message, if any.
final wearableSessionReviewProvider =
    StreamProvider<List<WearableSessionRecord>>((ref) {
      return ref.watch(bleServiceProvider).sessionReviewStream;
    });

final activeWearableSessionStartProvider = StreamProvider<DateTime?>((ref) {
  return ref.watch(bleServiceProvider).activeSessionStartStream;
});

final bleErrorProvider = StreamProvider<String?>((ref) {
  final service = ref.watch(bleServiceProvider);
  return service.errorStream;
});

// ---------- BleService Implementation ----------

class _ActiveSessionState {
  _ActiveSessionState({required this.startedAt, required this.latestStatus});

  final DateTime startedAt;
  MotorBenchStatus latestStatus;
  int? heatTargetC;
  MotorBenchPattern? vibrationPattern;
  int? vibrationLevel;

  void record(MotorBenchStatus status) {
    latestStatus = status;
    final heat = status.heat;
    if (heat?.selection != null &&
        heat?.selection != HeatBenchSelection.comparison &&
        heat?.target != null) {
      heatTargetC = heat!.target;
    }
    if (status.pattern != null) {
      vibrationPattern = status.pattern;
      vibrationLevel = status.level;
    }
  }
}

class BleService {
  final DateTime Function() _clock;
  final _sessionReviews = <WearableSessionRecord>[];
  final _sessionReviewUpdates =
      StreamController<List<WearableSessionRecord>>.broadcast();
  final _activeSessionStartUpdates = StreamController<DateTime?>.broadcast();
  _ActiveSessionState? _activeSession;

  DateTime? get activeSessionStartedAt => _activeSession?.startedAt;

  Stream<DateTime?> get activeSessionStartStream async* {
    yield _activeSession?.startedAt;
    yield* _activeSessionStartUpdates.stream;
  }

  Stream<List<WearableSessionRecord>> get sessionReviewStream async* {
    yield List.unmodifiable(_sessionReviews);
    yield* _sessionReviewUpdates.stream;
  }

  void dismissSessionReview(WearableSessionRecord session) {
    _sessionReviews.remove(session);
    _sessionReviewUpdates.add(List.unmodifiable(_sessionReviews));
  }

  void _finishSessionReview({required bool interrupted}) {
    final active = _activeSession;
    if (active == null) return;
    _activeSession = null;
    _activeSessionStartUpdates.add(null);
    final now = _clock();
    _sessionReviews.insert(
      0,
      WearableSessionRecord(
        startedAt: active.startedAt,
        endedAt: now.isBefore(active.startedAt) ? active.startedAt : now,
        status: active.latestStatus,
        interrupted: interrupted,
        heatTargetC: active.heatTargetC,
        vibrationPattern: active.vibrationPattern,
        vibrationLevel: active.vibrationLevel,
      ),
    );
    _sessionReviewUpdates.add(List.unmodifiable(_sessionReviews));
  }

  // --- Custom GATT UUIDs ---
  static const String serviceUuid = '00000001-e099-4d24-a5e9-1152a2818987';
  static const String commandCharUuid = '00000002-e099-4d24-a5e9-1152a2818987';
  static const String statusCharUuid = '00000003-e099-4d24-a5e9-1152a2818987';
  static const String defaultDeviceName = 'MenoMate-Wearable';

  bool get isWeb => kIsWeb;

  BleConnectionStatus _connectionStatus = BleConnectionStatus.disconnected;
  BleConnectionStatus get connectionStatus => _connectionStatus;
  final _connectionStatusController =
      StreamController<BleConnectionStatus>.broadcast();
  Stream<BleConnectionStatus> get connectionStatusStream async* {
    yield _connectionStatus;
    yield* _connectionStatusController.stream;
  }

  bool get isConnected => _connectionStatus == BleConnectionStatus.connected;

  WearableDeviceStatus _deviceStatus = const WearableDeviceStatus();
  WearableDeviceStatus get deviceStatus => _deviceStatus;
  final _deviceStatusController =
      StreamController<WearableDeviceStatus>.broadcast();
  Stream<WearableDeviceStatus> get deviceStatusStream async* {
    yield _deviceStatus;
    yield* _deviceStatusController.stream;
  }

  List<DiscoveredWearable> _discoveredDevices = [];
  List<DiscoveredWearable> get discoveredDevices =>
      List.unmodifiable(_discoveredDevices);
  final _discoveredDevicesController =
      StreamController<List<DiscoveredWearable>>.broadcast();
  Stream<List<DiscoveredWearable>> get discoveredDevicesStream async* {
    yield _discoveredDevices;
    yield* _discoveredDevicesController.stream;
  }

  bool _isBusy = false;
  bool get isBusy => _isBusy;
  final _isBusyController = StreamController<bool>.broadcast();
  Stream<bool> get isBusyStream async* {
    yield _isBusy;
    yield* _isBusyController.stream;
  }

  String? _errorMessage;
  String? get errorMessage => _errorMessage;
  final _errorController = StreamController<String?>.broadcast();
  Stream<String?> get errorStream async* {
    yield _errorMessage;
    yield* _errorController.stream;
  }

  BluetoothDevice? _connectedDevice;
  BluetoothDevice? get connectedDevice => _connectedDevice;

  BluetoothCharacteristic? _cmdCharacteristic;
  BluetoothCharacteristic? _statusCharacteristic;
  bool _heatKeepaliveInFlight = false;
  Timer? _heatHeartbeat;
  AppLifecycleListener? _heatLifecycle;
  static const _sessionChannel = MethodChannel('menomate/wearable_session');
  String? _backgroundSessionToken;
  int _sessionEpoch = 0;

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<bool>? _isScanningSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  StreamSubscription<List<int>>? _statusSubscription;
  StreamSubscription<BluetoothAdapterState>? _adapterSubscription;

  BleService({DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _initSubscriptions();
  }

  void _initSubscriptions() {
    if (kIsWeb) return;

    _isScanningSubscription = FlutterBluePlus.isScanning.listen((isScanning) {
      if (!isScanning && _connectionStatus == BleConnectionStatus.scanning) {
        _setConnectionStatus(BleConnectionStatus.disconnected);
      }
    });

    _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
      final List<DiscoveredWearable> matched = [];
      for (final r in results) {
        final advName = r.advertisementData.advName;
        final devName = r.device.platformName;
        final name = advName.isNotEmpty ? advName : devName;

        // Match our known device name or advertised service UUID
        final bool matchesName =
            name.contains('MenoMate') || name.contains('HeatPad');
        final bool matchesService = r.advertisementData.serviceUuids.any(
          (u) => u.toString().toLowerCase() == serviceUuid.toLowerCase(),
        );

        if (matchesName || matchesService) {
          final displayName = name.isNotEmpty ? name : 'MenoMate Device';
          matched.add(
            DiscoveredWearable(
              device: r.device,
              name: displayName,
              rssi: r.rssi,
            ),
          );
        }
      }

      _discoveredDevices = matched;
      _discoveredDevicesController.add(matched);
    });
  }

  void _setConnectionStatus(BleConnectionStatus status) {
    if (status != BleConnectionStatus.connected) _cancelHeatHeartbeat();
    _connectionStatus = status;
    _connectionStatusController.add(status);
  }

  void _setDeviceStatus(WearableDeviceStatus status) {
    _deviceStatus = status;
    _deviceStatusController.add(status);
  }

  void _setIsBusy(bool busy) {
    _isBusy = busy;
    _isBusyController.add(busy);
  }

  void _setError(String msg) {
    _errorMessage = msg;
    _errorController.add(msg);
  }

  void _clearError() {
    _errorMessage = null;
    _errorController.add(null);
  }

  String _friendlyBleError(
    Object error, {
    String fallback = 'Bluetooth operation failed. Please try again.',
  }) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('bluetooth must be turned on') ||
        msg.contains('adapter is off')) {
      return 'Bluetooth is turned off. Turn on Bluetooth to continue.';
    }
    if (msg.contains('fbp-code: 6') ||
        msg.contains('device is not connected')) {
      return 'Wearable disconnected. Tap Connect Device to reconnect.';
    }
    if (msg.contains('timed out') || msg.contains('fbp-code: 1')) {
      return 'Wearable did not respond in time. Please try again.';
    }
    if (msg.contains('permission')) {
      return 'Bluetooth permission is required to scan and connect.';
    }
    return fallback;
  }

  /// Request runtime Bluetooth permissions on Android.
  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;

    if (defaultTargetPlatform == TargetPlatform.android) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();

      final scanGranted =
          statuses[Permission.bluetoothScan]?.isGranted ?? false;
      final connectGranted =
          statuses[Permission.bluetoothConnect]?.isGranted ?? false;
      final locationGranted = statuses[Permission.location]?.isGranted ?? false;

      return (scanGranted && connectGranted) || locationGranted;
    }
    return true;
  }

  void _ensureAdapterSubscription() {
    if (kIsWeb || _adapterSubscription != null) return;
    _adapterSubscription = FlutterBluePlus.adapterState.listen((adapterState) {
      if (adapterState != BluetoothAdapterState.on &&
          _connectionStatus != BleConnectionStatus.disconnected) {
        _setError('Bluetooth is turned off. Turn on Bluetooth to connect.');
        _handleDisconnected();
      }
    }, onError: (_) {});
  }

  /// Start scanning for MenoMate wearable devices.
  Future<void> startScan({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (kIsWeb) {
      _setError('BLE is not supported on Web');
      return;
    }

    _ensureAdapterSubscription();
    try {
      final hasPerm = await requestPermissions();
      if (!hasPerm) {
        _setError('Bluetooth permissions not granted');
        return;
      }

      var adapterState = await FlutterBluePlus.adapterState.first;
      if (adapterState != BluetoothAdapterState.on) {
        if (defaultTargetPlatform == TargetPlatform.android) {
          try {
            await FlutterBluePlus.turnOn();
            adapterState = await FlutterBluePlus.adapterState
                .firstWhere((s) => s == BluetoothAdapterState.on)
                .timeout(const Duration(seconds: 4));
          } catch (_) {
            adapterState = await FlutterBluePlus.adapterState.first;
          }
        }
        if (adapterState != BluetoothAdapterState.on) {
          _setError('Bluetooth is turned off. Turn on Bluetooth to scan.');
          _setConnectionStatus(BleConnectionStatus.disconnected);
          return;
        }
      }

      _clearError();
      _discoveredDevices = [];
      _discoveredDevicesController.add([]);
      _setConnectionStatus(BleConnectionStatus.scanning);

      await FlutterBluePlus.startScan(
        withServices: [Guid(serviceUuid)],
        timeout: timeout,
      );
    } catch (e) {
      try {
        final adapterState = await FlutterBluePlus.adapterState.first;
        if (adapterState != BluetoothAdapterState.on) {
          _setError('Bluetooth is turned off. Turn on Bluetooth to scan.');
          _setConnectionStatus(BleConnectionStatus.disconnected);
          return;
        }
        await FlutterBluePlus.startScan(timeout: timeout);
      } catch (innerError) {
        _setError(
          _friendlyBleError(
            innerError,
            fallback: 'Unable to scan for devices. Please try again.',
          ),
        );
        _setConnectionStatus(BleConnectionStatus.disconnected);
      }
    }
  }

  /// Stop active scan.
  void stopScan() {
    if (kIsWeb) return;
    FlutterBluePlus.stopScan();
    if (_connectionStatus == BleConnectionStatus.scanning) {
      _setConnectionStatus(BleConnectionStatus.disconnected);
    }
  }

  /// Connect to a selected BLE peripheral.
  Future<void> connect(BluetoothDevice device) async {
    if (kIsWeb) return;
    if (_isBusy || isConnected) return;

    _ensureAdapterSubscription();
    try {
      stopScan();
      _clearError();
      _setConnectionStatus(BleConnectionStatus.connecting);
      _setIsBusy(true);

      _connectedDevice = device;

      await _connectionSubscription?.cancel();
      _connectionSubscription = device.connectionState.listen((state) {
        if (_connectedDevice == device &&
            _connectionStatus == BleConnectionStatus.connected &&
            state == BluetoothConnectionState.disconnected) {
          _handleDisconnected();
        }
      });

      // In flutter_blue_plus 2.3.12, license parameter is required
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        autoConnect: false,
      );

      final services = await device.discoverServices();
      BluetoothService? targetService;
      for (final s in services) {
        if (s.uuid.toString().toLowerCase() == serviceUuid.toLowerCase()) {
          targetService = s;
          break;
        }
      }

      if (targetService == null) {
        throw Exception(
          'MenoMate GATT service ($serviceUuid) not found on device.',
        );
      }

      _cmdCharacteristic = null;
      _statusCharacteristic = null;

      for (final c in targetService.characteristics) {
        final uuidStr = c.uuid.toString().toLowerCase();
        if (uuidStr == commandCharUuid.toLowerCase()) {
          _cmdCharacteristic = c;
        } else if (uuidStr == statusCharUuid.toLowerCase()) {
          _statusCharacteristic = c;
        }
      }

      if (_cmdCharacteristic == null || _statusCharacteristic == null) {
        throw Exception('Required command or status characteristic missing.');
      }

      await _statusSubscription?.cancel();
      final statusCharacteristic = _statusCharacteristic!;
      _statusSubscription = statusCharacteristic.onValueReceived.listen((
        bytes,
      ) {
        if (_connectedDevice == device) _handleStatusBytes(bytes);
      });
      await statusCharacteristic.setNotifyValue(true);

      // Read initial device status (source of truth on connect)
      final initialBytes = await statusCharacteristic.read();
      if (_connectedDevice != device || !device.isConnected) {
        throw StateError('Wearable disconnected during setup.');
      }
      _handleStatusBytes(initialBytes);

      _setConnectionStatus(BleConnectionStatus.connected);
      _setIsBusy(false);
      debugPrint(
        '[BLE] Successfully connected and subscribed to MenoMate wearable.',
      );
    } catch (e) {
      debugPrint('[BLE] Connection error: $e');
      _setError(
        _friendlyBleError(
          e,
          fallback: 'Could not connect to wearable. Make sure it is powered on and nearby.',
        ),
      );
      try {
        await device.disconnect();
      } catch (_) {}
      _handleDisconnected();
    }
  }

  /// Disconnect cleanly from the wearable.
  Future<void> connectSaved(String deviceId) async {
    if (await requestPermissions()) {
      await connect(BluetoothDevice.fromId(deviceId));
    }
  }

  Future<bool> forgetSaved(String deviceId) async {
    await disconnect();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      final device = BluetoothDevice.fromId(deviceId);
      if (await device.bondState.first == BluetoothBondState.bonded) {
        await device.removeBond();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> disconnect() async {
    if (kIsWeb || _connectedDevice == null) {
      _handleDisconnected();
      return;
    }

    try {
      _setConnectionStatus(BleConnectionStatus.disconnecting);
      _setIsBusy(true);

      try {
        await allOff();
      } catch (_) {}

      await _connectedDevice?.disconnect();
    } catch (e) {
      debugPrint('[BLE] Error during disconnect: $e');
    } finally {
      _handleDisconnected();
    }
  }

  void _handleDisconnected() {
    _finishSessionReview(interrupted: true);
    _statusSubscription?.cancel();
    _statusSubscription = null;
    _connectionSubscription?.cancel();
    _connectionSubscription = null;

    _cmdCharacteristic = null;
    _statusCharacteristic = null;
    _connectedDevice = null;

    _setConnectionStatus(BleConnectionStatus.disconnected);
    _setDeviceStatus(const WearableDeviceStatus(isConnected: false));
    _setIsBusy(false);
    debugPrint('[BLE] Device disconnected. Local status cleared.');
  }

  @visibleForTesting
  void handleStatusBytesForTest(List<int> bytes) => _handleStatusBytes(bytes);

  void _handleStatusBytes(List<int> bytes) {
    if (bytes.isEmpty) return;
    final motorBench = MotorBenchStatus.decode(bytes);
    if (motorBench != null) {
      if (motorBench.version >= 4) {
        if (motorBench.connected &&
            _activeWearableSession(motorBench) &&
            motorBench.heat?.selection != HeatBenchSelection.comparison) {
          if (_activeSession == null) {
            final tracker = _ActiveSessionState(
              startedAt: _clock(),
              latestStatus: motorBench,
            )..record(motorBench);
            _activeSession = tracker;
            _activeSessionStartUpdates.add(tracker.startedAt);
          } else {
            _activeSession!.record(motorBench);
          }
        } else {
          _finishSessionReview(
            interrupted: !motorBench.connected || motorBench.faultFlags != 0,
          );
        }
      }
      _setDeviceStatus(WearableDeviceStatus.fromMotorBench(motorBench));
      return;
    }
    try {
      final jsonString = utf8.decode(bytes);
      final dynamic decoded = jsonDecode(jsonString);
      if (decoded is Map<String, dynamic>) {
        _setDeviceStatus(WearableDeviceStatus.fromJson(decoded));
        debugPrint('[BLE STATUS RX] $_deviceStatus');
      }
    } catch (e) {
      debugPrint('[BLE] Failed to parse status payload: $e');
    }
  }

  // ---------- Actuator Commands ----------

  /// Master power command: {"cmd":"set_power","on":true|false}
  Future<void> setPower(bool on) async {
    await _sendCommand({'cmd': 'set_power', 'on': on});
  }

  /// Set heater time-proportioning level: {"cmd":"set_heat","level":0..3}
  ///
  /// Mechanical relay percentage: 0=OFF, 1=LOW (20%), 2=MED (35%), 3=HIGH (50%).
  Future<void> setHeatLevel(WearableHeatLevel level) async {
    await _sendCommand({'cmd': 'set_heat', 'level': level.level});
  }

  /// Set vibration motor mode: {"cmd":"set_motor","mode":"off"|"steady"|"wave"}
  Future<void> setMotorMode(WearableMotorMode mode) async {
    await _sendCommand({'cmd': 'set_motor', 'mode': mode.wireValue});
  }

  /// Emergency / Master ALL OFF command: {"cmd":"all_off"}
  Future<void> allOff() async {
    _cancelHeatHeartbeat();
    final motorBench = _deviceStatus.motorBench;
    await _writeCommand(
      motorBench != null
          ? MotorBenchStatus.stopForVersion(motorBench.version)
          : utf8.encode(jsonEncode({'cmd': 'all_off'})),
      allowDisconnecting: true,
      requireResponse: motorBench != null,
    );
  }

  Future<void> stopWearableHeat() async {
    final bench = _deviceStatus.motorBench;
    if (bench != null &&
        bench.supportsIndividualStops &&
        bench.connected &&
        bench.heat?.selection != null) {
      await _writeCommand(
        MotorBenchStatus.stopHeatForVersion(bench.version),
        requireResponse: true,
      );
    }
  }

  Future<void> stopWearableVibration() async {
    final bench = _deviceStatus.motorBench;
    if (bench != null &&
        bench.supportsIndividualStops &&
        bench.connected &&
        bench.pattern != null) {
      await _writeCommand(
        MotorBenchStatus.stopVibrationForVersion(bench.version),
        requireResponse: true,
      );
    }
  }

  Future<void> startMotorBench(MotorBenchPattern pattern, int level) async {
    final bench = _deviceStatus.motorBench;
    if (bench == null ||
        !bench.connected ||
        !bench.motorReady ||
        bench.pattern != null ||
        (bench.heat?.selection != null &&
            (!bench.supportsConcurrentActuators ||
                bench.heat?.selection == HeatBenchSelection.comparison))) {
      _setError(
        'Vibration is unavailable. Check the connection and stop any active session.',
      );
      return;
    }
    final command = MotorBenchStatus.startCommand(
      pattern,
      level,
      version: bench.version,
    );
    if (bench.version >= 4) {
      await _startWearableSession(command, 'Vibration · ${pattern.label}');
    } else {
      await _writeCommand(command, requireResponse: true);
    }
  }

  Future<void> startHeatBench(HeatBenchSelection selection) =>
      _startHeatBench(selection);

  Future<void> startCustomHeatBench(int target) =>
      _startHeatBench(HeatBenchSelection.custom, customTarget: target);

  Future<void> _startHeatBench(
    HeatBenchSelection selection, {
    int? customTarget,
  }) async {
    final bench = _deviceStatus.motorBench;
    final heat = bench?.heat;
    if (bench == null ||
        !bench.connected ||
        bench.estimatedTemperature == null ||
        (bench.pattern != null &&
            (!bench.supportsConcurrentActuators ||
                selection == HeatBenchSelection.comparison)) ||
        (bench.faultFlags & 4) != 0 ||
        heat == null ||
        !heat.armed ||
        !heat.cutoffVerified ||
        heat.selection != null ||
        (!heat.calibrated && selection != HeatBenchSelection.comparison)) {
      _setError(
        'Heating is unavailable. Check the wearable connection and temperature sensor.',
      );
      return;
    }
    if (selection == HeatBenchSelection.custom &&
        (bench.version < 3 ||
            customTarget == null ||
            customTarget < MotorBenchStatus.minCustomHeat ||
            customTarget > MotorBenchStatus.maxCustomHeat)) {
      _setError(
        'Custom heat requires the current firmware and a target between 35 and 42 °C.',
      );
      return;
    }
    final command = selection == HeatBenchSelection.custom
        ? MotorBenchStatus.startCustomHeatCommand(
            customTarget!,
            version: bench.version,
          )
        : MotorBenchStatus.startHeatCommand(selection, version: bench.version);
    final target =
        customTarget ??
        selection.presetTargetForVersion(bench.version) ??
        selection.target;
    await _startWearableSession(
      command,
      selection == HeatBenchSelection.comparison ? null : 'Heat · $target °C',
    );
  }

  Future<void> _startWearableSession(List<int> command, String? label) async {
    if (_isBusy) return;
    final bench = deviceStatus.motorBench;
    if (bench?.supportsConcurrentActuators == true &&
        _activeWearableSession(bench)) {
      if (_heatHeartbeat?.isActive != true) {
        _setError('Stop the current session before starting another output.');
        return;
      }
      await _writeCommand(command, requireResponse: true);
      return;
    }
    _cancelHeatHeartbeat();
    final epoch = _sessionEpoch;
    _setIsBusy(true);
    try {
      final token = label == null
          ? null
          : await _prepareBackgroundSession(
              bench?.supportsConcurrentActuators == true
                  ? 'Heat or vibration session active'
                  : label,
            );
      if (epoch != _sessionEpoch ||
          !isConnected ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        if (token != null) await _stopBackgroundSession(token);
        return;
      }
      if (label != null &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          (deviceStatus.motorBench?.version ?? 0) >= 4 &&
          token == null) {
        _setError(
          'Could not start screen-off control. Allow MenoMate notifications and try again.',
        );
        return;
      }
      beginHeatHeartbeat(backgroundToken: token);
      await _writeCommand(command, requireResponse: true);
    } catch (_) {
      _cancelHeatHeartbeat();
      rethrow;
    } finally {
      if (isConnected) _setIsBusy(false);
    }
  }

  Future<String?> _prepareBackgroundSession(String label) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    String? token;
    try {
      token = await _sessionChannel.invokeMethod<String>('start', label);
      if (token == null) return null;
      for (var i = 0; i < 15; i++) {
        if (await _backgroundSessionActive(token) == true) return token;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } on PlatformException {
      // Keep the foreground-only fallback if Android cannot start the service.
    } on MissingPluginException {
      return null;
    }
    if (token != null) await _stopBackgroundSession(token);
    return null;
  }

  Future<bool?> _backgroundSessionActive(String token) async {
    try {
      return await _sessionChannel
          .invokeMethod<bool>('active', token)
          .timeout(const Duration(milliseconds: 250));
    } catch (_) {
      return null;
    }
  }

  Future<void> _stopBackgroundSession(String token) async {
    try {
      await _sessionChannel.invokeMethod<void>('stop', token);
    } catch (_) {
      // Firmware still expires the lease when the app stops renewing it.
    }
  }

  bool _activeWearableSession(MotorBenchStatus? bench) =>
      bench?.heat?.selection != null ||
      (bench != null && bench.version >= 4 && bench.pattern != null);

  @protected
  void beginHeatHeartbeat({String? backgroundToken}) {
    _cancelHeatHeartbeat();
    final binding = WidgetsBinding.instance;
    if (binding.lifecycleState != AppLifecycleState.resumed) return;
    _backgroundSessionToken = backgroundToken;
    _heatLifecycle = AppLifecycleListener(
      binding: binding,
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed &&
            _backgroundSessionToken == null) {
          _cancelHeatHeartbeat();
        }
      },
    );
    var seenActiveSession = false;
    var missedServiceCheck = false;
    _heatHeartbeat = Timer.periodic(const Duration(milliseconds: 500), (
      timer,
    ) async {
      if (backgroundToken != null) {
        final serviceActive = await _backgroundSessionActive(backgroundToken);
        if (!timer.isActive) return;
        if (serviceActive == false ||
            (serviceActive == null && missedServiceCheck)) {
          try {
            await allOff();
          } catch (_) {
            // allOff cancelled renewals before trying to send Stop.
          }
          return;
        }
        missedServiceCheck = serviceActive == null;
      }
      if (!timer.isActive) return;
      final status = deviceStatus;
      if (!status.isConnected) {
        _cancelHeatHeartbeat();
      } else if (_activeWearableSession(status.motorBench)) {
        seenActiveSession = true;
        unawaited(keepHeatBenchAlive());
      } else if (seenActiveSession || timer.tick >= 3) {
        _cancelHeatHeartbeat();
      }
    });
  }

  void _cancelHeatHeartbeat() {
    _sessionEpoch++;
    _heatHeartbeat?.cancel();
    _heatHeartbeat = null;
    _heatLifecycle?.dispose();
    _heatLifecycle = null;
    final token = _backgroundSessionToken;
    _backgroundSessionToken = null;
    if (token != null) unawaited(_stopBackgroundSession(token));
  }

  Future<void> keepHeatBenchAlive() async {
    final characteristic = _cmdCharacteristic;
    final bench = _deviceStatus.motorBench;
    if (!isConnected ||
        characteristic == null ||
        bench == null ||
        !_activeWearableSession(bench) ||
        _heatKeepaliveInFlight) {
      return;
    }
    _heatKeepaliveInFlight = true;
    try {
      await characteristic.write(
        MotorBenchStatus.heatKeepaliveForVersion(bench.version),
        withoutResponse: false,
        timeout: 1,
      );
    } catch (e) {
      debugPrint('[BLE] Heat keepalive missed: $e');
    } finally {
      _heatKeepaliveInFlight = false;
    }
  }

  /// Keep legacy therapy commands away from the bench-only firmware.
  Future<void> _sendCommand(Map<String, dynamic> commandMap) async {
    if (_deviceStatus.motorBench != null) {
      _setError('Use the Device screen to control your wearable.');
      return;
    }
    await _writeCommand(utf8.encode(jsonEncode(commandMap)));
  }

  Future<void> _writeCommand(
    List<int> bytes, {
    bool allowDisconnecting = false,
    bool requireResponse = false,
  }) async {
    final characteristic = _cmdCharacteristic;
    final canWrite =
        isConnected ||
        (allowDisconnecting &&
            _connectionStatus == BleConnectionStatus.disconnecting);
    if (!canWrite || characteristic == null) {
      _setError('Wearable device is not connected.');
      return;
    }

    try {
      _setIsBusy(true);
      _clearError();

      final useWithoutResponse =
          !requireResponse && characteristic.properties.writeWithoutResponse;

      await characteristic.write(bytes, withoutResponse: useWithoutResponse);
    } catch (e) {
      debugPrint('[BLE CMD ERROR] $e');
      final msg = e.toString().toLowerCase();
      final isDisconnectedErr =
          msg.contains('fbp-code: 6') ||
          msg.contains('device is not connected');
      _setError(
        _friendlyBleError(e, fallback: 'Command failed. Please try again.'),
      );
      if (isDisconnectedErr) {
        _handleDisconnected();
      }
      rethrow;
    } finally {
      if (isConnected) {
        _setIsBusy(false);
      }
    }
  }

  /// Compatibility wrapper for existing therapy recommendation callers (e.g. Care assistant).
  ///
  /// Maps bounded deterministic therapy recommendations to physical relay settings.
  Future<void> sendTherapyCommand({
    required double targetTemperature,
    required String vibrationMode,
    required int vibrationIntensity,
  }) async {
    if (_deviceStatus.motorBench != null) {
      _setError('Open Device to adjust heat and vibration.');
      return;
    }
    if (!isConnected) {
      _setError('Wearable not connected.');
      return;
    }

    WearableHeatLevel heatLevel;
    if (targetTemperature <= 36.0) {
      heatLevel = WearableHeatLevel.off;
    } else if (targetTemperature <= 38.0) {
      heatLevel = WearableHeatLevel.low;
    } else if (targetTemperature <= 40.0) {
      heatLevel = WearableHeatLevel.medium;
    } else {
      heatLevel = WearableHeatLevel.high;
    }

    WearableMotorMode motorMode;
    if (vibrationMode.toLowerCase() == 'wave') {
      motorMode = WearableMotorMode.wave;
    } else if (vibrationIntensity > 0 ||
        vibrationMode.toLowerCase() == 'steady') {
      motorMode = WearableMotorMode.steady;
    } else {
      motorMode = WearableMotorMode.off;
    }

    await setPower(true);
    if (heatLevel != WearableHeatLevel.off) {
      await setHeatLevel(heatLevel);
    }
    if (motorMode != WearableMotorMode.off) {
      await setMotorMode(motorMode);
    }
  }

  void dispose() {
    _cancelHeatHeartbeat();
    _adapterSubscription?.cancel();
    _scanSubscription?.cancel();
    _isScanningSubscription?.cancel();
    _connectionSubscription?.cancel();
    _statusSubscription?.cancel();

    _activeSessionStartUpdates.close();
    _sessionReviewUpdates.close();
    _connectionStatusController.close();
    _deviceStatusController.close();
    _discoveredDevicesController.close();
    _isBusyController.close();
    _errorController.close();
  }
}
