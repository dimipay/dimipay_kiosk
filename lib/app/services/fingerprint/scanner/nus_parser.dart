import 'dart:typed_data';

import 'package:dimipay_kiosk/app/core/utils/ios_console_logger.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';

class NusParser {
  final List<int> _buffer = <int>[];

  List<NusInMessage> feed(Uint8List chunk) {
    _buffer.addAll(chunk);
    final List<NusInMessage> out = <NusInMessage>[];

    while (_buffer.length >= NusProtocol.packetHeaderLength) {
      final int packetType = _u8(0);
      final int payloadLength = _le16(1);
      final int packetLength = NusProtocol.packetHeaderLength + payloadLength;

      if (_buffer.length < packetLength) {
        break;
      }

      final Uint8List payload = Uint8List.fromList(
        _buffer.sublist(NusProtocol.packetHeaderLength, packetLength),
      );
      _drop(packetLength);

      final NusInMessage? message = _parsePacket(
        packetType: packetType,
        payload: payload,
      );
      IosConsoleLogger.info(
        "parse",
        '$message',
      );
      if (message != null) {
        out.add(message);
      }
    }

    return out;
  }

  void clear() {
    _buffer.clear();
  }

  NusInMessage? _parsePacket({
    required int packetType,
    required Uint8List payload,
  }) {
    switch (packetType) {
      case NusPacketType.state:
        return _parseState(payload);
      case NusPacketType.imageHeader:
        return _parseImageHeader(payload);
      case NusPacketType.imageData:
        return NusImageDataMessage(bytes: payload);
      case NusPacketType.imageEnd:
        return payload.isEmpty ? const NusImageEndMessage() : null;
      case NusPacketType.error:
        return payload.length == 1
            ? NusErrorMessage(code: payload[0] & 0xFF)
            : null;
      case NusPacketType.updateStatus:
        return _parseUpdateStatus(payload);
      case NusPacketType.bleDeviceId:
        return NusDeviceIdMessage(deviceId: _parseAscii(payload));
      case NusPacketType.version:
        return NusVersionMessage(version: _parseAscii(payload));
      default:
        return null;
    }
  }

  NusInMessage? _parseState(Uint8List payload) {
    if (payload.isEmpty) {
      return null;
    }

    final int stateType = payload[0] & 0xFF;
    switch (stateType) {
      case NusStateType.fingerInterrupt:
        if (payload.length != 2) {
          return null;
        }
        return NusFingerTouchStateMessage(
          // The sensor's finger interrupt state is active-low.
          isFingerOn: payload[1] == 0,
        );
      case NusStateType.bleParamUpdate:
        return payload.length == 1 ? const NusBleParamUpdateMessage() : null;
      default:
        return null;
    }
  }

  NusInMessage? _parseUpdateStatus(Uint8List payload) {
    if (payload.length != 5) {
      return null;
    }

    return NusUpdateStatusMessage(
      status: payload[0] & 0xFF,
      offset: (payload[1] & 0xFF) |
          ((payload[2] & 0xFF) << 8) |
          ((payload[3] & 0xFF) << 16) |
          ((payload[4] & 0xFF) << 24),
    );
  }

  String _parseAscii(Uint8List payload) {
    final int end = payload.indexOf(0x00);
    final Uint8List bytes = end < 0 ? payload : payload.sublist(0, end);
    return String.fromCharCodes(bytes).trim();
  }

  NusInMessage? _parseImageHeader(Uint8List payload) {
    if (payload.length != 4) {
      return null;
    }

    return NusImageHeaderMessage(
      width: _le16FromPayload(payload, 0),
      height: _le16FromPayload(payload, 2),
      bpp: 1
    );
  }

  int _u8(int index) => _buffer[index] & 0xFF;

  int _le16(int index) => _u8(index) | (_u8(index + 1) << 8);

  int _le16FromPayload(Uint8List payload, int index) {
    return (payload[index] & 0xFF) | ((payload[index + 1] & 0xFF) << 8);
  }

  void _drop(int count) {
    _buffer.removeRange(0, count);
  }
}
