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

  BluetoothDevice? get device => _device;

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
