import 'dart:async';

import 'package:dimipay_kiosk/app/core/utils/ios_console_logger.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/fingerprint_frame_assembler.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class NusClient {
  static const String _logTag = 'FP_NUS';
  static final Guid serviceUuid = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid txNotifyUuid = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid rxWriteUuid = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E');

  final NusParser _parser;
  final FingerprintFrameAssembler _frameAssembler;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _txNotifyCharacteristic;
  BluetoothCharacteristic? _rxWriteCharacteristic;
  StreamSubscription<List<int>>? _notifySubscription;

  final StreamController<Uint8List> _rawDataController =
      StreamController<Uint8List>.broadcast();
  final StreamController<NusInMessage> _messageController =
      StreamController<NusInMessage>.broadcast();
  final StreamController<NusStateMessage> _stateController =
      StreamController<NusStateMessage>.broadcast();
  final StreamController<NusErrorMessage> _errorController =
      StreamController<NusErrorMessage>.broadcast();
  final StreamController<FingerprintFrame> _frameController =
      StreamController<FingerprintFrame>.broadcast();

  bool _isClosed = false;
  bool _autoBondOnConnect;
  bool? _isFingerOn;

  NusClient({
    NusParser? parser,
    FingerprintFrameAssembler? frameAssembler,
    bool autoBondOnConnect = true,
  })  : _parser = parser ?? NusParser(),
        _frameAssembler = frameAssembler ?? FingerprintFrameAssembler(),
        _autoBondOnConnect = autoBondOnConnect;

  Stream<Uint8List> get rawDataStream => _rawDataController.stream;
  Stream<NusInMessage> get messageStream => _messageController.stream;
  Stream<NusStateMessage> get stateStream => _stateController.stream;
  Stream<NusErrorMessage> get errorStream => _errorController.stream;
  Stream<FingerprintFrame> get frameStream => _frameController.stream;

  Stream<NusUpdateStatusMessage> get updateStatusStream =>
      _messageController.stream
          .where((NusInMessage message) => message is NusUpdateStatusMessage)
          .cast<NusUpdateStatusMessage>();

  BluetoothDevice? get device => _device;

  /// Largest ATT payload a single write can carry. The 3-byte ATT header is
  /// not part of the value, so it is subtracted from the negotiated MTU.
  int get maxWriteLength {
    final int mtu = _device?.mtuNow ?? 23;
    final int payload = mtu - 3;
    return payload < 20 ? 20 : payload;
  }

  bool get isConnected => _device?.isConnected == true;

  bool? get isFingerOn => _isFingerOn;

  set autoBondOnConnect(bool value) {
    _autoBondOnConnect = value;
  }

  Future<BluetoothDevice> scanAndConnect({
    String? remoteId,
    String? advertisedName,
    Duration scanTimeout = const Duration(seconds: 10),
    Duration connectTimeout = const Duration(seconds: 15),
  }) async {
    if (remoteId == null && advertisedName == null) {
      throw ArgumentError('Either remoteId or advertisedName must be provided');
    }

    final Completer<BluetoothDevice> completer = Completer<BluetoothDevice>();
    final StreamSubscription<List<ScanResult>> sub =
        FlutterBluePlus.scanResults.listen((List<ScanResult> results) {
      for (final ScanResult result in results) {
        final bool idMatched =
            remoteId != null && result.device.remoteId.str == remoteId;
        final bool nameMatched = advertisedName != null &&
            result.advertisementData.advName == advertisedName;
        if ((idMatched || nameMatched) && !completer.isCompleted) {
          completer.complete(result.device);
          break;
        }
      }
    });

    try {
      await FlutterBluePlus.startScan(
        withServices: <Guid>[serviceUuid],
        timeout: scanTimeout,
      );
      final BluetoothDevice found = await completer.future.timeout(scanTimeout);
      await connect(found, connectTimeout: connectTimeout);
      return found;
    } finally {
      await sub.cancel();
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan();
      }
    }
  }

  Future<void> connect(
    BluetoothDevice device, {
    Duration connectTimeout = const Duration(seconds: 15),
  }) async {
    IosConsoleLogger.info(
      _logTag,
      'connect start remoteId=${device.remoteId.str} timeout=${connectTimeout.inSeconds}s',
    );

    try {
      if (_device != null && _device!.remoteId != device.remoteId) {
        await disconnect();
      }
      _device = device;

      if (device.isDisconnected) {
        await device.connect(
          license: License.free,
          timeout: connectTimeout,
        );
      }

      await _createBondIfSupported(device);
      await _discoverNusCharacteristics();
      await _enableNotifications();

      IosConsoleLogger.info(
        _logTag,
        'connect success remoteId=${device.remoteId.str}',
      );
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'connect failed remoteId=${device.remoteId.str}',
      );
      rethrow;
    }
  }

  Future<void> disconnect() async {
    IosConsoleLogger.info(_logTag, 'disconnect start');

    await _notifySubscription?.cancel();
    _notifySubscription = null;

    final BluetoothDevice? device = _device;
    _device = null;
    _txNotifyCharacteristic = null;
    _rxWriteCharacteristic = null;
    _parser.clear();
    _frameAssembler.reset();

    if (device != null && device.isConnected) {
      await device.disconnect();
    }

    IosConsoleLogger.info(_logTag, 'disconnect end');
  }

  Future<void> requestFingerprintCapture() async {
    IosConsoleLogger.info(_logTag, 'requestFingerprintCapture');
    await _writeCommand(NusCommandCode.fingerprintRequest);
  }

  Future<void> requestFingerprintAbort() async {
    IosConsoleLogger.info(_logTag, 'requestFingerprintAbort');
    _frameAssembler.reset();
    await _writeCommand(NusCommandCode.fingerprintAbort);
  }

  Future<void> requestReset() async {
    IosConsoleLogger.info(_logTag, 'requestReset');
    _frameAssembler.reset();
    await _writeCommand(NusCommandCode.reset);
  }

  /// Asks the sensor for the firmware version it is running (`09 0A`) and
  /// waits for the matching `BT_PACKET_VERSION` notification.
  Future<String> requestFirmwareVersion({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final Future<String> version = _messageController.stream
        .where((NusInMessage message) => message is NusVersionMessage)
        .cast<NusVersionMessage>()
        .map((NusVersionMessage message) => message.version)
        .first
        .timeout(timeout);

    await _writeCommand(NusCommandCode.versionGet);
    final String value = await version;
    IosConsoleLogger.info(_logTag, 'requestFirmwareVersion version=$value');
    return value;
  }

  /// settings 에 저장된 BLE device ID 를 조회한다 (`07 0A`).
  Future<String> requestBleName({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final Future<String> deviceId = _nextDeviceId(timeout);
    await _writeCommand(NusCommandCode.bleNameGet);
    final String value = await deviceId;
    IosConsoleLogger.info(_logTag, 'requestBleName deviceId=$value');
    return value;
  }

  /// BLE device ID 를 settings 에 저장하고 광고 이름을 바꾼다
  /// (`08 0A <ascii>`). 센서가 저장된 값을 그대로 돌려준다.
  Future<String> setBleName(
    String deviceId, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!NusProtocol.isValidDeviceId(deviceId)) {
      throw ArgumentError.value(
        deviceId,
        'deviceId',
        'device ID 는 1~${NusProtocol.maxDeviceIdLength} 바이트의 출력 가능한 ASCII 여야 합니다',
      );
    }

    final Future<String> saved = _nextDeviceId(timeout);
    await _writeBytes(
      NusProtocol.commandWithPayload(
        NusCommandCode.bleNameSet,
        deviceId.codeUnits,
      ),
    );
    final String value = await saved;
    IosConsoleLogger.info(_logTag, 'setBleName deviceId=$value');
    return value;
  }

  Future<String> _nextDeviceId(Duration timeout) {
    return _messageController.stream
        .where((NusInMessage message) => message is NusDeviceIdMessage)
        .cast<NusDeviceIdMessage>()
        .map((NusDeviceIdMessage message) => message.deviceId)
        .first
        .timeout(timeout);
  }

  /// Puts the sensor into DFU mode (`06 0A`). The image itself is then sent
  /// with [writeUpdateFrame].
  Future<void> requestUpdateMode() async {
    IosConsoleLogger.info(_logTag, 'requestUpdateMode');
    await _writeCommand(NusCommandCode.update);
  }

  Future<void> writeUpdateFrame(Uint8List frame) => _writeBytes(frame);

  Future<void> _writeBytes(Uint8List payload) async {
    final BluetoothCharacteristic? rx = _rxWriteCharacteristic;
    if (rx == null) {
      throw StateError('RX write characteristic is not initialized');
    }

    await rx.write(payload, withoutResponse: false);
  }

  Future<void> pairIfNeeded() async {
    final BluetoothDevice? device = _device;
    if (device == null) {
      IosConsoleLogger.warn(
          _logTag, 'pairIfNeeded failed: no connected device');
      throw StateError('No connected device');
    }

    if (!_supportsExplicitBonding) {
      return;
    }

    await device.createBond();
  }

  Future<void> qkeIfNeeded() {
    return pairIfNeeded();
  }

  Future<void> close() async {
    if (_isClosed) {
      return;
    }
    _isClosed = true;

    IosConsoleLogger.info(_logTag, 'close start');
    await disconnect();
    await _rawDataController.close();
    await _messageController.close();
    await _stateController.close();
    await _errorController.close();
    await _frameController.close();
    IosConsoleLogger.info(_logTag, 'close end');
  }

  Future<void> _writeCommand(int commandCode) async {
    final BluetoothCharacteristic? rx = _rxWriteCharacteristic;
    if (rx == null) {
      IosConsoleLogger.warn(
        _logTag,
        'writeCommand failed: RX write characteristic not initialized',
      );
      throw StateError('RX write characteristic is not initialized');
    }

    final Uint8List payload = NusProtocol.command(commandCode);
    try {
      await rx.write(payload, withoutResponse: false);
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'writeCommand failed code=$commandCode',
      );
      rethrow;
    }
  }

  Future<void> _discoverNusCharacteristics() async {
    final BluetoothDevice? device = _device;
    if (device == null) {
      IosConsoleLogger.warn(
        _logTag,
        '_discoverNusCharacteristics failed: no connected device',
      );
      throw StateError('No connected device');
    }

    try {
      final List<BluetoothService> services = await device.discoverServices();
      final BluetoothService service = services.firstWhere(
        (BluetoothService service) => service.uuid == serviceUuid,
        orElse: () => throw StateError('NUS service not found'),
      );

      _txNotifyCharacteristic = service.characteristics.firstWhere(
        (BluetoothCharacteristic characteristic) =>
            characteristic.uuid == txNotifyUuid,
        orElse: () => throw StateError('TX notify characteristic not found'),
      );
      _rxWriteCharacteristic = service.characteristics.firstWhere(
        (BluetoothCharacteristic characteristic) =>
            characteristic.uuid == rxWriteUuid,
        orElse: () => throw StateError('RX write characteristic not found'),
      );
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message:
            '_discoverNusCharacteristics failed remoteId=${device.remoteId.str}',
      );
      rethrow;
    }
  }

  Future<void> _enableNotifications() async {
    final BluetoothCharacteristic? tx = _txNotifyCharacteristic;
    if (tx == null) {
      IosConsoleLogger.warn(
        _logTag,
        '_enableNotifications failed: TX notify characteristic not initialized',
      );
      throw StateError('TX notify characteristic is not initialized');
    }

    try {
      await tx.setNotifyValue(true);
      await _notifySubscription?.cancel();
      _notifySubscription = tx.onValueReceived.listen(
        (List<int> value) => _onNotify(Uint8List.fromList(value)),
        onError: (Object error, StackTrace stackTrace) {
          IosConsoleLogger.error(
            _logTag,
            error,
            stackTrace,
            message: 'notify stream error',
          );
        },
      );
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: '_enableNotifications failed',
      );
      rethrow;
    }
  }

  void _onNotify(Uint8List chunk) {
    _rawDataController.add(chunk);

    final List<NusInMessage> messages = _parser.feed(chunk);
    for (final NusInMessage message in messages) {
      _messageController.add(message);

      if (message case final NusStateMessage stateMessage) {
        if (stateMessage case final NusFingerTouchStateMessage touchState) {
          _isFingerOn = touchState.isFingerOn;
        }
        _stateController.add(stateMessage);
      }
      if (message case final NusErrorMessage errorMessage) {
        _errorController.add(errorMessage);
      }

      final FingerprintFrame? frame = _frameAssembler.consume(message);
      if (frame != null) {
        _frameController.add(frame);
      }
    }
  }

  Future<void> _createBondIfSupported(BluetoothDevice device) async {
    if (!_autoBondOnConnect || !_supportsExplicitBonding) {
      return;
    }

    try {
      await device.createBond();
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'createBond failed; continuing without explicit bonding',
      );
    }
  }

  bool get _supportsExplicitBonding =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}
