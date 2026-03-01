import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dimipay_kiosk/app/services/fingerprint/scanner/fingerprint_frame_assembler.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_parser.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class NusClient {
  static final Guid serviceUuid = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid txNotifyUuid = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid rxWriteUuid = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E');
  static const String captureCommand = '1\n';
  static const String abortCommand = 'abort\n';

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
  final StreamController<String> _lineController =
      StreamController<String>.broadcast();
  final StreamController<FingerprintFrame> _frameController =
      StreamController<FingerprintFrame>.broadcast();

  String? _lastCommand;
  bool _isClosed = false;
  bool _autoBondOnSecurityRequired;
  bool _securityRecoveryInProgress = false;
  DateTime? _lastSecurityRecoveryAt;

  NusClient({
    NusParser? parser,
    FingerprintFrameAssembler? frameAssembler,
    bool autoBondOnSecurityRequired = true,
  })  : _parser = parser ?? NusParser(),
        _frameAssembler = frameAssembler ?? FingerprintFrameAssembler(),
        _autoBondOnSecurityRequired = autoBondOnSecurityRequired;

  Stream<Uint8List> get rawDataStream => _rawDataController.stream;
  Stream<NusInMessage> get messageStream => _messageController.stream;
  Stream<String> get lineStream => _lineController.stream;
  Stream<FingerprintFrame> get frameStream => _frameController.stream;

  BluetoothDevice? get device => _device;

  bool get isConnected => _device?.isConnected == true;

  set autoBondOnSecurityRequired(bool value) {
    _autoBondOnSecurityRequired = value;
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

    BluetoothDevice? found;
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
      found = await completer.future.timeout(scanTimeout);
    } finally {
      await sub.cancel();
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan();
      }
    }

    await connect(found, connectTimeout: connectTimeout);
    return found;
  }

  Future<void> connect(
    BluetoothDevice device, {
    Duration connectTimeout = const Duration(seconds: 15),
  }) async {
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

    await _discoverNusCharacteristics();
    await _enableNotifications();
  }

  Future<void> disconnect() async {
    await _notifySubscription?.cancel();
    _notifySubscription = null;

    final BluetoothDevice? d = _device;
    _device = null;
    _txNotifyCharacteristic = null;
    _rxWriteCharacteristic = null;
    _parser.clear();
    _frameAssembler.reset();

    if (d != null && d.isConnected) {
      await d.disconnect();
    }
  }

  Future<void> writeCommand(String command) async {
    final BluetoothCharacteristic? rx = _rxWriteCharacteristic;
    if (rx == null) {
      throw StateError('RX write characteristic is not initialized');
    }
    _lastCommand = command;
    await rx.write(utf8.encode(command), withoutResponse: false);
  }

  Future<void> requestFingerprintCapture() async {
    await writeCommand(captureCommand);
  }

  Future<void> requestFingerprintAbort() async {
    await writeCommand(abortCommand);
  }

  Future<void> qkeIfNeeded() async {
    final BluetoothDevice? d = _device;
    if (d == null) {
      throw StateError('No connected device');
    }

    try {
      await d.createBond();
    } on FlutterBluePlusException {
      // iOS / unsupported platforms throw android-only errors.
      rethrow;
    }
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await disconnect();
    await _rawDataController.close();
    await _messageController.close();
    await _lineController.close();
    await _frameController.close();
  }

  Future<void> _discoverNusCharacteristics() async {
    final BluetoothDevice? d = _device;
    if (d == null) {
      throw StateError('No connected device');
    }

    final List<BluetoothService> services = await d.discoverServices();
    final BluetoothService service = services.firstWhere(
      (BluetoothService s) => s.uuid == serviceUuid,
      orElse: () => throw StateError('NUS service not found'),
    );

    _txNotifyCharacteristic = service.characteristics.firstWhere(
      (BluetoothCharacteristic c) => c.uuid == txNotifyUuid,
      orElse: () => throw StateError('TX notify characteristic not found'),
    );
    _rxWriteCharacteristic = service.characteristics.firstWhere(
      (BluetoothCharacteristic c) => c.uuid == rxWriteUuid,
      orElse: () => throw StateError('RX write characteristic not found'),
    );
  }

  Future<void> _enableNotifications() async {
    final BluetoothCharacteristic? tx = _txNotifyCharacteristic;
    if (tx == null) {
      throw StateError('TX notify characteristic is not initialized');
    }

    await tx.setNotifyValue(true);
    await _notifySubscription?.cancel();
    _notifySubscription = tx.onValueReceived.listen((List<int> value) {
      _onNotify(Uint8List.fromList(value));
    });
  }

  void _onNotify(Uint8List chunk) {
    _rawDataController.add(chunk);
    final List<NusInMessage> messages = _parser.feed(chunk);

    for (final NusInMessage message in messages) {
      _messageController.add(message);

      if (message case NusLineMessage(:final text)) {
        _lineController.add(text);

        if (text == 'FP_SEC_REQUIRED' && _autoBondOnSecurityRequired) {
          unawaited(_handleSecurityRequired());
        }
      }

      final FingerprintFrame? frame = _frameAssembler.consume(message);
      if (frame != null) {
        _frameController.add(frame);
      }
    }
  }

  Future<void> _handleSecurityRequired() async {
    if (_securityRecoveryInProgress) {
      return;
    }
    final DateTime now = DateTime.now();
    if (_lastSecurityRecoveryAt != null &&
        now.difference(_lastSecurityRecoveryAt!) < const Duration(seconds: 2)) {
      return;
    }
    _securityRecoveryInProgress = true;
    _lastSecurityRecoveryAt = now;

    final BluetoothDevice? d = _device;
    if (d == null) {
      _securityRecoveryInProgress = false;
      return;
    }

    try {
      if (_autoBondOnSecurityRequired) {
        await d.createBond();
      }
    } catch (_) {
      // iOS does not support createBond() explicitly; continue recovery flow.
    }

    try {
      await Future<void>.delayed(const Duration(milliseconds: 300));

      if (d.isDisconnected) {
        await d.connect(license: License.free);
      }
      if (d.isConnected) {
        await _discoverNusCharacteristics();
        await _enableNotifications();
      }

      final String? lastCommand = _lastCommand;
      if (lastCommand == null || d.isDisconnected) {
        return;
      }

      try {
        await writeCommand(lastCommand);
      } catch (_) {
        if (d.isDisconnected) {
          await d.connect(license: License.free);
          await _discoverNusCharacteristics();
          await _enableNotifications();
          await writeCommand(lastCommand);
        }
      }
    } catch (_) {
      // Recovery is best-effort. Next FP_SEC_REQUIRED will retry.
    } finally {
      _securityRecoveryInProgress = false;
    }
  }
}
