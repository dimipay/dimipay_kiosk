import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dimipay_kiosk/app/services/fingerprint/scanner/fingerprint_frame_assembler.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_parser.dart';
import 'package:cryptography/cryptography.dart'
    show AesCtr, Mac, MacAlgorithm, SecretBox, SecretKey;
import 'package:fast_rsa/fast_rsa.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class NusClient {
  static final Guid serviceUuid = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid txNotifyUuid = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E');
  static final Guid rxWriteUuid = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E');
  static const String captureCommand = '1\n';
  static const String abortCommand = 'abort\n';
  static const int rsaKeyBits = 2048;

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
  String? _rsaPrivateKey;
  Uint8List? _aesSessionKey;
  _AesImageSession? _aesImageSession;
  Future<void> _cryptoLineQueue = Future<void>.value();
  Completer<void>? _rsaSetAckCompleter;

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
    await _initializeRsaSession();
  }

  Future<void> disconnect() async {
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    final Completer<void>? pendingAck = _rsaSetAckCompleter;
    if (pendingAck != null && !pendingAck.isCompleted) {
      pendingAck.completeError(StateError('Disconnected before RSA_SET ack'));
    }
    _rsaSetAckCompleter = null;

    final BluetoothDevice? d = _device;
    _device = null;
    _txNotifyCharacteristic = null;
    _rxWriteCharacteristic = null;
    _parser.clear();
    _frameAssembler.reset();
    _rsaPrivateKey = null;
    _aesSessionKey = null;
    _resetAesImageSession();

    if (d != null && d.isConnected) {
      await d.disconnect();
    }
  }

  Future<void> writeCommand(String command) async {
    await _writeCommandInternal(command, rememberAsLastCommand: true);
  }

  Future<void> _writeCommandInternal(
    String command, {
    required bool rememberAsLastCommand,
  }) async {
    final BluetoothCharacteristic? rx = _rxWriteCharacteristic;
    if (rx == null) {
      throw StateError('RX write characteristic is not initialized');
    }
    if (rememberAsLastCommand) {
      _lastCommand = command;
    }
    final Uint8List payload = Uint8List.fromList(utf8.encode(command));
    final int maxChunkBytes = _maxWriteChunkBytes(rx);

    if (payload.length <= maxChunkBytes) {
      await rx.write(payload, withoutResponse: false);
      return;
    }

    // Prefer long write first to preserve single logical command.
    try {
      await rx.write(
        payload,
        withoutResponse: false,
        allowLongWrite: true,
      );
      return;
    } catch (_) {
      // Fallback: split by MTU payload when long write is unavailable.
    }

    int offset = 0;
    while (offset < payload.length) {
      final int end = (offset + maxChunkBytes < payload.length)
          ? offset + maxChunkBytes
          : payload.length;
      await rx.write(payload.sublist(offset, end), withoutResponse: false);
      offset = end;
    }
  }

  int _maxWriteChunkBytes(BluetoothCharacteristic characteristic) {
    final int mtuPayload = characteristic.device.mtuNow - 3;
    if (mtuPayload < 20) {
      return 20;
    }
    if (mtuPayload > 512) {
      return 512;
    }
    return mtuPayload;
  }

  Future<void> requestFingerprintCapture() async {
    _clearCaptureRxState();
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
        if (_isCryptoProtocolLine(text)) {
          _enqueueCryptoLine(text);
          continue;
        }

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
        await _initializeRsaSession();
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

  bool _isCryptoProtocolLine(String text) {
    return text.startsWith('AES_KEY_RSA ') ||
        text.startsWith('RSA_SET_OK') ||
        text.startsWith('RSA_SET_FAIL') ||
        text.startsWith('FP_AES_IMAGE ') ||
        text.startsWith('FP_AES_IV') ||
        text.startsWith('FP_AES_BLOCK ') ||
        text == 'FP_AES_IMAGE_END';
  }

  void _enqueueCryptoLine(String line) {
    _cryptoLineQueue = _cryptoLineQueue
        .then((_) => _handleCryptoProtocolLine(line))
        .catchError((_) {
      _resetAesImageSession();
    });
  }

  Future<void> _handleCryptoProtocolLine(String line) async {
    if (line.startsWith('AES_KEY_RSA ')) {
      await _handleAesSessionKeyLine(line);
      return;
    }
    if (line.startsWith('RSA_SET_OK') || line.startsWith('RSA_SET_FAIL')) {
      _handleRsaSetAckLine(line);
      return;
    }
    if (line.startsWith('FP_AES_IMAGE ')) {
      _handleAesImageStart(line);
      return;
    }
    if (line.startsWith('FP_AES_IV')) {
      _handleAesImageIv(line);
      return;
    }
    if (line.startsWith('FP_AES_BLOCK ')) {
      _handleAesImageBlock(line);
      return;
    }
    if (line == 'FP_AES_IMAGE_END') {
      await _handleAesImageEnd();
    }
  }

  Future<void> _handleAesSessionKeyLine(String line) async {
    final String? privateKey = _rsaPrivateKey;
    if (privateKey == null) {
      return;
    }
    final String? wrappedHex = _extractHexPayload(line);
    if (wrappedHex == null) {
      return;
    }
    final Uint8List? wrappedBytes = _hexToBytes(wrappedHex);
    if (wrappedBytes == null || wrappedBytes.isEmpty) {
      return;
    }

    final Uint8List sessionKey =
        await RSA.decryptPKCS1v15Bytes(wrappedBytes, privateKey);
    if (sessionKey.length < 16) {
      return;
    }
    _aesSessionKey = Uint8List.fromList(sessionKey.sublist(0, 16));
  }

  void _handleAesImageStart(String line) {
    final int? width = _extractIntField(line, 'w');
    final int? height = _extractIntField(line, 'h');
    final int? format = _extractIntField(line, 'fmt');
    final int? plainLen = _extractIntField(line, 'plain_len');
    final int? ivLen = _extractIntField(line, 'iv_len');
    if (width == null ||
        height == null ||
        format == null ||
        plainLen == null ||
        ivLen == null ||
        width <= 0 ||
        height <= 0 ||
        plainLen <= 0 ||
        ivLen <= 0) {
      _resetAesImageSession();
      return;
    }

    _aesImageSession = _AesImageSession(
      width: width,
      height: height,
      format: format,
      plainLength: plainLen,
      ivLength: ivLen,
    );
  }

  void _handleAesImageIv(String line) {
    final _AesImageSession? session = _aesImageSession;
    if (session == null) {
      return;
    }

    final String? ivHex = _extractHexPayload(line);
    if (ivHex == null) {
      return;
    }
    final Uint8List? ivBytes = _hexToBytes(ivHex);
    if (ivBytes == null) {
      return;
    }
    session.setIv(ivBytes);
  }

  void _handleAesImageBlock(String line) {
    final _AesImageSession? session = _aesImageSession;
    if (session == null) {
      return;
    }

    final int? offset = _extractIntField(line, 'off');
    final int? encryptedLen = _extractIntField(line, 'enc');
    if (offset == null ||
        encryptedLen == null ||
        offset < 0 ||
        encryptedLen < 0) {
      return;
    }
    if (encryptedLen == 0) {
      return;
    }

    final String? blockHex = _extractHexPayload(line);
    if (blockHex == null) {
      return;
    }
    final Uint8List? cipherBytes = _hexToBytes(blockHex);
    if (cipherBytes == null || cipherBytes.length != encryptedLen) {
      return;
    }

    session.writeCipher(offset: offset, data: cipherBytes);
  }

  Future<void> _handleAesImageEnd() async {
    final _AesImageSession? session = _aesImageSession;
    final Uint8List? aesSessionKey = _aesSessionKey;
    if (session == null || aesSessionKey == null || !session.isComplete) {
      _resetAesImageSession();
      return;
    }

    final AesCtr algorithm =
        AesCtr.with128bits(macAlgorithm: MacAlgorithm.empty);
    final SecretBox secretBox = SecretBox(
      session.cipherBytes,
      nonce: session.iv!,
      mac: Mac.empty,
    );
    final List<int> clearBytes = await algorithm.decrypt(
      secretBox,
      secretKey: SecretKey(aesSessionKey),
    );
    if (clearBytes.length < session.plainLength) {
      _resetAesImageSession();
      return;
    }

    final Uint8List frameBytes =
        clearBytes is Uint8List ? clearBytes : Uint8List.fromList(clearBytes);
    _frameController.add(
      FingerprintFrame(
        format: session.format,
        width: session.width,
        height: session.height,
        totalLength: session.plainLength,
        bytes: frameBytes.length == session.plainLength
            ? frameBytes
            : Uint8List.fromList(frameBytes.sublist(0, session.plainLength)),
      ),
    );
    _resetAesImageSession();
  }

  void _resetAesImageSession() {
    _aesImageSession = null;
  }

  void _clearCaptureRxState() {
    _parser.clear();
    _frameAssembler.reset();
    _resetAesImageSession();
  }

  Future<void> _initializeRsaSession() async {
    _aesSessionKey = null;
    final KeyPair keyPair = await RSA.generate(rsaKeyBits);
    final String pkcs1PublicKey = await RSA.convertPublicKeyToPKCS1(
      keyPair.publicKey,
    );
    _rsaPrivateKey = keyPair.privateKey;

    final Uint8List derBytes = _pemToDer(pkcs1PublicKey);
    final String derHex = _bytesToHex(derBytes).toUpperCase();
    await _sendSetRsaAndAwaitAck(derHex);
    await _waitForAesSessionKey();
  }

  Future<void> _sendSetRsaAndAwaitAck(String derHex) async {
    final Completer<void>? previous = _rsaSetAckCompleter;
    if (previous != null && !previous.isCompleted) {
      previous.completeError(StateError('Overwritten RSA_SET request'));
    }

    final Completer<void> ackCompleter = Completer<void>();
    _rsaSetAckCompleter = ackCompleter;
    try {
      await _writeCommandInternal(
        'SET_RSA $derHex\n',
        rememberAsLastCommand: false,
      );
      await ackCompleter.future.timeout(const Duration(seconds: 3));
    } finally {
      if (identical(_rsaSetAckCompleter, ackCompleter)) {
        _rsaSetAckCompleter = null;
      }
    }
  }

  Future<void> _waitForAesSessionKey() async {
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 2));
    while (_aesSessionKey == null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (_aesSessionKey == null) {
      throw StateError('AES session key not received');
    }
  }

  void _handleRsaSetAckLine(String line) {
    final Completer<void>? ackCompleter = _rsaSetAckCompleter;
    if (ackCompleter == null || ackCompleter.isCompleted) {
      return;
    }

    if (line.startsWith('RSA_SET_OK')) {
      ackCompleter.complete();
      return;
    }
    if (line.startsWith('RSA_SET_FAIL')) {
      ackCompleter.completeError(StateError(line));
    }
  }

  int? _extractIntField(String line, String key) {
    final RegExp exp = RegExp('$key=([0-9]+)');
    final Match? match = exp.firstMatch(line);
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(1)!);
  }

  String? _extractHexPayload(String line) {
    final Match? keyMatch =
        RegExp(r'(?:hex|data|payload)=([0-9A-Fa-f]+)').firstMatch(line);
    if (keyMatch != null) {
      final String byKey = keyMatch.group(1)!;
      if (_isHexString(byKey)) {
        return byKey;
      }
    }

    final Match? tailMatch = RegExp(r'([0-9A-Fa-f]{2,})$').firstMatch(line);
    if (tailMatch != null) {
      final String tail = tailMatch.group(1)!;
      if (_isHexString(tail)) {
        return tail;
      }
    }
    return null;
  }

  bool _isHexString(String value) {
    return value.length.isEven && RegExp(r'^[0-9A-Fa-f]+$').hasMatch(value);
  }

  Uint8List? _hexToBytes(String hex) {
    if (!_isHexString(hex)) {
      return null;
    }
    final Uint8List out = Uint8List(hex.length ~/ 2);
    for (int i = 0; i < hex.length; i += 2) {
      final int? v = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (v == null) {
        return null;
      }
      out[i ~/ 2] = v;
    }
    return out;
  }

  Uint8List _pemToDer(String pem) {
    final String body = pem
        .split('\n')
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty && !line.startsWith('-----'))
        .join();
    return Uint8List.fromList(base64.decode(body));
  }

  String _bytesToHex(Uint8List bytes) {
    final StringBuffer sb = StringBuffer();
    for (final int b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }
}

class _AesImageSession {
  final int width;
  final int height;
  final int format;
  final int plainLength;
  final int ivLength;
  final Uint8List cipherBytes;
  final Uint8List _receivedMask;
  Uint8List? iv;
  int _receivedCount = 0;

  _AesImageSession({
    required this.width,
    required this.height,
    required this.format,
    required this.plainLength,
    required this.ivLength,
  })  : cipherBytes = Uint8List(plainLength),
        _receivedMask = Uint8List(plainLength);

  bool get isComplete => iv != null && _receivedCount == plainLength;

  void setIv(Uint8List ivBytes) {
    if (ivBytes.length != ivLength) {
      return;
    }
    iv = Uint8List.fromList(ivBytes);
  }

  void writeCipher({
    required int offset,
    required Uint8List data,
  }) {
    final int end = offset + data.length;
    if (offset < 0 || end > plainLength) {
      return;
    }

    cipherBytes.setRange(offset, end, data);
    for (int i = offset; i < end; i++) {
      if (_receivedMask[i] == 0) {
        _receivedMask[i] = 1;
        _receivedCount++;
      }
    }
  }
}
