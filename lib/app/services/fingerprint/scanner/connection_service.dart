import 'dart:async';

import 'package:dimipay_kiosk/app/core/utils/ios_console_logger.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_client.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';

enum FingerprintScannerConnectionStatus {
  disconnected,
  connecting,
  connected,
}

class FingerprintScannerDiscoveredDevice {
  final BluetoothDevice device;
  final String remoteId;
  final String name;

  FingerprintScannerDiscoveredDevice({
    required this.device,
    required this.remoteId,
    required this.name,
  });
}

class FingerprintScannerConnectionService extends GetxService {
  static const String sensorNamePrefix = 'FP_SENSOR';
  static const String _logTag = 'FP_CONN';
  static const Duration _connectAttemptCooldown = Duration(seconds: 2);
  static final Map<String, DateTime> _recentConnectAttempts =
      <String, DateTime>{};
  static const String _storageRemoteIdKey = 'fingerprintScannerRemoteId';
  static const String _storageNameKey = 'fingerprintScannerName';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  final Rx<FingerprintScannerConnectionStatus> connectionStatus =
      FingerprintScannerConnectionStatus.disconnected.obs;
  final RxnString connectedRemoteId = RxnString();
  final RxnString connectedName = RxnString();
  final RxnString preferredRemoteId = RxnString();
  final RxnString preferredName = RxnString();

  NusClient? _client;
  BluetoothDevice? _device;
  StreamSubscription<BluetoothConnectionState>? _connectionStateSub;
  Timer? _reconnectTimer;
  bool _connecting = false;
  bool _closing = false;

  NusClient? get client => _client;
  bool get hasPreferredDevice =>
      (preferredRemoteId.value ?? '').trim().isNotEmpty ||
      (preferredName.value ?? '').trim().isNotEmpty;
  bool get isConnected =>
      connectionStatus.value == FingerprintScannerConnectionStatus.connected;

  String get indicatorText {
    switch (connectionStatus.value) {
      case FingerprintScannerConnectionStatus.connecting:
        return '지문 센서 연결 중...';
      case FingerprintScannerConnectionStatus.connected:
        return '지문 센서 연결됨';
      case FingerprintScannerConnectionStatus.disconnected:
        return '지문 센서 연결 안됨';
    }
  }

  Future<FingerprintScannerConnectionService> init() async {
    preferredRemoteId.value = await _storage.read(key: _storageRemoteIdKey);
    preferredName.value = await _storage.read(key: _storageNameKey);
    IosConsoleLogger.info(
      _logTag,
      'init preferredRemoteId=${preferredRemoteId.value} preferredName=${preferredName.value}',
    );

    if (hasPreferredDevice) {
      _scheduleReconnect();
      unawaited(connectToPreferred());
    }
    return this;
  }

  Future<bool> ensureConnected() async {
    if (isConnected && _client != null) {
      return true;
    }
    if (!hasPreferredDevice) {
      IosConsoleLogger.warn(_logTag, 'ensureConnected failed: no preferred device');
      return false;
    }
    return connectToPreferred();
  }

  Future<List<FingerprintScannerDiscoveredDevice>> scanSensors({
    Duration timeout = const Duration(seconds: 6),
    void Function(List<FingerprintScannerDiscoveredDevice> devices)?
        onDevicesUpdated,
  }) async {
    final bool hadReconnectTimer = _reconnectTimer != null;
    _stopReconnect();
    IosConsoleLogger.info(_logTag, 'scanSensors start timeout=${timeout.inSeconds}s');
    try {
      BluetoothAdapterState adapterState = await _ensureAdapterReady();
      if (adapterState != BluetoothAdapterState.on) {
        IosConsoleLogger.warn(
          _logTag,
          'scanSensors adapter not ready state=$adapterState',
        );
        throw StateError(_adapterStateToError(adapterState));
      }

      final Map<String, FingerprintScannerDiscoveredDevice> foundById =
          <String, FingerprintScannerDiscoveredDevice>{};
      Object? scanError;

      final StreamSubscription<List<ScanResult>> sub =
          FlutterBluePlus.onScanResults.listen((List<ScanResult> results) {
        for (final ScanResult result in results) {
          final String advName = result.advertisementData.advName.trim();
          final String platformName = result.device.platformName.trim();
          final String name = advName.isNotEmpty ? advName : platformName;
          if (!name.toUpperCase().startsWith(sensorNamePrefix)) {
            continue;
          }
          final String remoteId = result.device.remoteId.str;
          final FingerprintScannerDiscoveredDevice discovered =
              FingerprintScannerDiscoveredDevice(
            device: result.device,
            remoteId: remoteId,
            name: name,
          );
          final FingerprintScannerDiscoveredDevice? previous =
              foundById[remoteId];
          final bool changed =
              previous == null || previous.name != discovered.name;
          foundById[remoteId] = discovered;
          if (changed) {
            onDevicesUpdated?.call(_sortedDiscoveredDevices(foundById));
          }
        }
      }, onError: (Object error, StackTrace stackTrace) {
        IosConsoleLogger.error(
          _logTag,
          error,
          stackTrace,
          message: 'scanSensors onScanResults stream error',
        );
        scanError ??= error;
      });

      try {
        if (FlutterBluePlus.isScanningNow) {
          await FlutterBluePlus.stopScan();
        }
        await FlutterBluePlus.startScan(
          timeout: timeout,
          androidUsesFineLocation: true,
        );
        final DateTime deadline =
            DateTime.now().add(timeout + const Duration(seconds: 3));
        while (FlutterBluePlus.isScanningNow &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (FlutterBluePlus.isScanningNow) {
          await FlutterBluePlus.stopScan();
        }
      } finally {
        await sub.cancel();
        if (FlutterBluePlus.isScanningNow) {
          await FlutterBluePlus.stopScan();
        }
      }
      if (scanError != null) {
        IosConsoleLogger.warn(_logTag, 'scanSensors failed: stream error=$scanError');
        throw scanError!;
      }
      final List<FingerprintScannerDiscoveredDevice> discovered =
          _sortedDiscoveredDevices(foundById);
      IosConsoleLogger.info(
        _logTag,
        'scanSensors done found=${discovered.length}',
      );
      return discovered;
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'scanSensors failed',
      );
      rethrow;
    } finally {
      if (hadReconnectTimer && !isConnected) {
        _scheduleReconnect();
      }
    }
  }

  List<FingerprintScannerDiscoveredDevice> _sortedDiscoveredDevices(
    Map<String, FingerprintScannerDiscoveredDevice> foundById,
  ) {
    return foundById.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<BluetoothAdapterState> _ensureAdapterReady() async {
    BluetoothAdapterState state = await _currentAdapterState();
    if (state == BluetoothAdapterState.on) {
      return state;
    }

    if (state == BluetoothAdapterState.off && GetPlatform.isAndroid) {
      try {
        await FlutterBluePlus.turnOn(timeout: 10);
      } catch (error, stackTrace) {
        IosConsoleLogger.error(
          _logTag,
          error,
          stackTrace,
          message: 'turnOn failed on Android path',
        );
      }
      state = await _currentAdapterState();
    }

    if (state == BluetoothAdapterState.unknown ||
        state == BluetoothAdapterState.turningOn) {
      try {
        state = await FlutterBluePlus.adapterState
            .where((BluetoothAdapterState s) =>
                s != BluetoothAdapterState.unknown &&
                s != BluetoothAdapterState.turningOn)
            .first
            .timeout(const Duration(seconds: 8));
      } catch (error, stackTrace) {
        IosConsoleLogger.error(
          _logTag,
          error,
          stackTrace,
          message: 'adapterState stream wait failed',
        );
        state = await _currentAdapterState();
      }
    }

    return state;
  }

  Future<BluetoothAdapterState> _currentAdapterState() async {
    try {
      return await FlutterBluePlus.adapterState.first
          .timeout(const Duration(seconds: 2));
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: '_currentAdapterState timeout/failure; using adapterStateNow',
      );
      return FlutterBluePlus.adapterStateNow;
    }
  }

  String _adapterStateToError(BluetoothAdapterState state) {
    switch (state) {
      case BluetoothAdapterState.unauthorized:
        return 'BLUETOOTH_UNAUTHORIZED';
      case BluetoothAdapterState.unavailable:
        return 'BLUETOOTH_UNAVAILABLE';
      case BluetoothAdapterState.off:
      case BluetoothAdapterState.turningOff:
        return 'BLUETOOTH_OFF';
      case BluetoothAdapterState.turningOn:
      case BluetoothAdapterState.unknown:
        return 'BLUETOOTH_NOT_READY';
      case BluetoothAdapterState.on:
        return 'BLUETOOTH_NOT_READY';
    }
  }

  Future<bool> connectToDiscoveredDevice(
    FingerprintScannerDiscoveredDevice discovered,
  ) async {
    _stopReconnect();

    final bool idle = await _waitForIdle(timeout: const Duration(seconds: 20));
    if (!idle) {
      IosConsoleLogger.warn(
        _logTag,
        'connectToDiscoveredDevice timeout waiting previous connect (remoteId=${discovered.remoteId})',
      );
      return false;
    }

    if (isConnected && _device?.remoteId == discovered.device.remoteId) {
      await _savePreferredDevice(
        remoteId: discovered.remoteId,
        name: discovered.name,
      );
      return true;
    }

    return _connectDevice(
      discovered.device,
      deviceName: discovered.name,
      rememberSelection: true,
    );
  }

  Future<bool> connectToPreferred() async {
    final String? remoteId = _normalized(preferredRemoteId.value);
    final String? nameHint = _normalized(preferredName.value);
    if (remoteId == null && nameHint == null) {
      return false;
    }

    if (remoteId != null) {
      final bool directConnected = await _connectDevice(
        BluetoothDevice.fromId(remoteId),
        deviceName: nameHint,
        rememberSelection: false,
      );
      if (directConnected) {
        return true;
      }
    }

    FingerprintScannerDiscoveredDevice? discovered;
    try {
      final List<FingerprintScannerDiscoveredDevice> devices =
          await scanSensors(timeout: const Duration(seconds: 5));
      discovered = _findPreferredDiscoveredDevice(
        devices: devices,
        remoteId: remoteId,
        nameHint: nameHint,
      );
    } catch (_) {
      IosConsoleLogger.warn(
        _logTag,
        'connectToPreferred scan failed remoteId=$remoteId nameHint=$nameHint',
      );
      discovered = null;
    }

    if (discovered == null) {
      IosConsoleLogger.warn(
        _logTag,
        'connectToPreferred no matching device remoteId=$remoteId nameHint=$nameHint',
      );
      connectionStatus.value = FingerprintScannerConnectionStatus.disconnected;
      _scheduleReconnect();
      return false;
    }

    return _connectDevice(
      discovered.device,
      deviceName: discovered.name,
      rememberSelection: remoteId == null ||
          discovered.remoteId != remoteId ||
          nameHint == null ||
          discovered.name != nameHint,
    );
  }

  Future<void> clearPreferredDevice() async {
    preferredRemoteId.value = null;
    preferredName.value = null;
    await _storage.delete(key: _storageRemoteIdKey);
    await _storage.delete(key: _storageNameKey);
    _stopReconnect();
  }

  @override
  void onClose() {
    _closing = true;
    _stopReconnect();
    unawaited(_teardownCurrentClient());
    super.onClose();
  }

  Future<bool> _connectDevice(
    BluetoothDevice device, {
    required bool rememberSelection,
    String? deviceName,
  }) async {
    final String remoteId = device.remoteId.str;
    if (_connecting || _closing) {
      IosConsoleLogger.warn(
        _logTag,
        '_connectDevice skipped connecting=$_connecting closing=$_closing remoteId=$remoteId',
      );
      return false;
    }
    if (_isDuplicateConnectAttempt(remoteId)) {
      IosConsoleLogger.warn(
        _logTag,
        '_connectDevice throttled duplicate connect attempt remoteId=$remoteId',
      );
      return false;
    }

    _connecting = true;
    connectionStatus.value = FingerprintScannerConnectionStatus.connecting;
    _stopReconnect();
    IosConsoleLogger.info(
      _logTag,
      '_connectDevice start remoteId=$remoteId name=$deviceName rememberSelection=$rememberSelection',
    );

    await _teardownCurrentClient();

    final NusClient newClient = NusClient();
    try {
      await newClient.connect(device);

      _client = newClient;
      _device = device;
      connectedRemoteId.value = remoteId;
      connectedName.value =
          _resolveDeviceName(device, fallbackName: deviceName);
      connectionStatus.value = FingerprintScannerConnectionStatus.connected;

      await _bindConnectionState(device);

      if (rememberSelection) {
        await _savePreferredDevice(
          remoteId: remoteId,
          name: connectedName.value,
        );
      }
      IosConsoleLogger.info(
        _logTag,
        '_connectDevice success remoteId=$remoteId',
      );
      return true;
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'Failed to connect device $remoteId',
      );
      await newClient.close();
      _setDisconnectedState();
      _scheduleReconnect();
      return false;
    } finally {
      _connecting = false;
    }
  }

  String _resolveDeviceName(BluetoothDevice device, {String? fallbackName}) {
    final String advName = device.advName.trim();
    if (advName.isNotEmpty) {
      return advName;
    }
    final String platformName = device.platformName.trim();
    if (platformName.isNotEmpty) {
      return platformName;
    }
    if (fallbackName != null && fallbackName.trim().isNotEmpty) {
      return fallbackName.trim();
    }
    return device.remoteId.str;
  }

  Future<void> _bindConnectionState(BluetoothDevice device) async {
    await _connectionStateSub?.cancel();
    _connectionStateSub = device.connectionState.listen((state) {
      if (_device?.remoteId != device.remoteId) {
        return;
      }
      if (state == BluetoothConnectionState.connected) {
        connectionStatus.value = FingerprintScannerConnectionStatus.connected;
        return;
      }
      if (state == BluetoothConnectionState.disconnected) {
        IosConsoleLogger.warn(
          _logTag,
          'device disconnected remoteId=${device.remoteId.str}',
        );
        _setDisconnectedState();
        _scheduleReconnect();
      }
    }, onError: (Object error, StackTrace stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'connectionState stream error remoteId=${device.remoteId.str}',
      );
    });
  }

  Future<void> _teardownCurrentClient() async {
    await _connectionStateSub?.cancel();
    _connectionStateSub = null;

    final NusClient? old = _client;
    _client = null;
    _device = null;

    if (old != null) {
      try {
        await old.close();
      } catch (error, stackTrace) {
        IosConsoleLogger.error(
          _logTag,
          error,
          stackTrace,
          message: '_teardownCurrentClient old client close failed',
        );
      }
    }
  }

  void _setDisconnectedState() {
    connectionStatus.value = FingerprintScannerConnectionStatus.disconnected;
    connectedRemoteId.value = null;
    connectedName.value = null;
  }

  Future<void> _savePreferredDevice({
    required String remoteId,
    String? name,
  }) async {
    preferredRemoteId.value = remoteId;
    preferredName.value = name;
    await _storage.write(key: _storageRemoteIdKey, value: remoteId);
    await _storage.write(key: _storageNameKey, value: name ?? '');
  }

  String? _normalized(String? value) {
    final String trimmed = (value ?? '').trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  FingerprintScannerDiscoveredDevice? _findPreferredDiscoveredDevice({
    required List<FingerprintScannerDiscoveredDevice> devices,
    String? remoteId,
    String? nameHint,
  }) {
    if (remoteId != null) {
      for (final device in devices) {
        if (device.remoteId == remoteId) {
          return device;
        }
      }
    }
    if (nameHint != null) {
      for (final device in devices) {
        if (device.name == nameHint) {
          return device;
        }
      }
      for (final device in devices) {
        if (device.name.toUpperCase() == nameHint.toUpperCase()) {
          return device;
        }
      }
    }
    return null;
  }

  void _scheduleReconnect() {
    if (_closing || !hasPreferredDevice || _reconnectTimer != null) {
      return;
    }
    IosConsoleLogger.info(_logTag, 'schedule reconnect timer every 5s');
    _reconnectTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_closing || _connecting || isConnected) {
        return;
      }
      unawaited(connectToPreferred());
    });
  }

  void _stopReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<bool> _waitForIdle({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final DateTime deadline = DateTime.now().add(timeout);
    while (_connecting && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return !_connecting;
  }

  bool _isDuplicateConnectAttempt(String remoteId) {
    final DateTime now = DateTime.now();
    _recentConnectAttempts.removeWhere(
      (_, DateTime ts) => now.difference(ts) > _connectAttemptCooldown,
    );
    final DateTime? last = _recentConnectAttempts[remoteId];
    if (last != null && now.difference(last) <= _connectAttemptCooldown) {
      return true;
    }
    _recentConnectAttempts[remoteId] = now;
    return false;
  }
}
