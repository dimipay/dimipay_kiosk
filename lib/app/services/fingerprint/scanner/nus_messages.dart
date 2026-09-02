import 'dart:typed_data';

abstract final class NusCommandCode {
  static const int fingerprintRequest = 0x00;
  static const int fingerprintAbort = 0x01;
  static const int reset = 0x02;
  static const int stateReset = 0x03;
  static const int secureRequest = 0x04;
  static const int fingerprintRequestDetail = 0x05;
  static const int update = 0x06;
  static const int bleNameGet = 0x07;
  static const int bleNameSet = 0x08;
  static const int versionGet = 0x09;
}

abstract final class NusPacketType {
  static const int state = 0x00;
  static const int imageHeader = 0x01;
  static const int imageData = 0x02;
  static const int imageEnd = 0x03;
  static const int error = 0x04;
  static const int updateStatus = 0x05;
  static const int bleDeviceId = 0x06;
  static const int version = 0x07;
}

abstract final class NusUpdateStatus {
  static const int ready = 0x00;
  static const int progress = 0x01;
  static const int complete = 0x02;
}

abstract final class NusStateType {
  static const int fingerInterrupt = 0x00;
  static const int bleParamUpdate = 0x01;
}

abstract final class NusErrorCode {
  static const int busy = 0x00;
  static const int invalidPacket = 0x01;
  static const int invalidCommand = 0x02;
  static const int internal = 0x03;
  static const int debug = 0x04;
  static const int lowSecureLevel = 0x05;
  static const int captureAborted = 0x06;
  static const int sensorTimeout = 0x07;
  static const int sensorIo = 0x08;
  static const int updateChecksum = 0x09;
}

/// DFU frames go to the same RX characteristic as the 2-byte control
/// commands, but they are variable length and start with [magic].
///
///   start: 55 01 <image size:u32 LE> <crc32:u32 LE>
///   data : 55 02 <offset:u32 LE> <length:u16 LE> <payload>
///   end  : 55 03
abstract final class NusUpdateFrame {
  static const int magic = 0x55;
  static const int typeStart = 0x01;
  static const int typeData = 0x02;
  static const int typeEnd = 0x03;

  static const int startFrameLength = 10;
  static const int dataFrameHeaderLength = 8;
  static const int endFrameLength = 2;

  static Uint8List start({required int imageSize, required int crc32}) {
    final Uint8List frame = Uint8List(startFrameLength);
    frame[0] = magic;
    frame[1] = typeStart;
    _writeLe32(frame, 2, imageSize);
    _writeLe32(frame, 6, crc32);
    return frame;
  }

  static Uint8List data({required int offset, required Uint8List chunk}) {
    final Uint8List frame = Uint8List(dataFrameHeaderLength + chunk.length);
    frame[0] = magic;
    frame[1] = typeData;
    _writeLe32(frame, 2, offset);
    frame[6] = chunk.length & 0xFF;
    frame[7] = (chunk.length >> 8) & 0xFF;
    frame.setRange(dataFrameHeaderLength, frame.length, chunk);
    return frame;
  }

  static Uint8List end() => Uint8List.fromList(<int>[magic, typeEnd]);

  static void _writeLe32(Uint8List buffer, int index, int value) {
    buffer[index] = value & 0xFF;
    buffer[index + 1] = (value >> 8) & 0xFF;
    buffer[index + 2] = (value >> 16) & 0xFF;
    buffer[index + 3] = (value >> 24) & 0xFF;
  }
}

abstract final class NusProtocol {
  static const int commandLength = 2;
  static const int packetHeaderLength = 3;
  static const int eof = 0x0A;
  static const int maxDeviceIdLength = 16;

  static Uint8List command(int commandCode) =>
      Uint8List.fromList(<int>[commandCode, eof]);

  /// `BT_COMMAND_BLE_NAME_SET` 처럼 2바이트 명령 뒤에 본문이 붙는 형태.
  static Uint8List commandWithPayload(int commandCode, List<int> payload) {
    return Uint8List.fromList(<int>[commandCode, eof, ...payload]);
  }

  /// 펌웨어가 받는 device ID 는 1..16 바이트의 출력 가능한 ASCII 다.
  static bool isValidDeviceId(String deviceId) {
    if (deviceId.isEmpty || deviceId.length > maxDeviceIdLength) {
      return false;
    }
    return deviceId.codeUnits.every((int unit) => unit >= 0x20 && unit <= 0x7E);
  }

  static int imageByteLength({
    required int width,
    required int height,
    required int bpp,
  }) {
    return ((width * height * bpp) + 7) ~/ 8;
  }
}

sealed class NusInMessage {
  const NusInMessage();
}

sealed class NusStateMessage extends NusInMessage {
  const NusStateMessage();
}

final class NusFingerTouchStateMessage extends NusStateMessage {
  final bool isFingerOn;

  const NusFingerTouchStateMessage({required this.isFingerOn});
}

final class NusBleParamUpdateMessage extends NusStateMessage {
  const NusBleParamUpdateMessage();
}

sealed class NusImageMessage extends NusInMessage {
  const NusImageMessage();
}

final class NusImageHeaderMessage extends NusImageMessage {
  final int width;
  final int height;
  final int bpp;

  const NusImageHeaderMessage({
    required this.width,
    required this.height,
    required this.bpp,
  });

  int get expectedLength => NusProtocol.imageByteLength(
        width: width,
        height: height,
        bpp: bpp,
      );
}

final class NusImageDataMessage extends NusImageMessage {
  final Uint8List bytes;

  const NusImageDataMessage({required this.bytes});
}

final class NusImageEndMessage extends NusImageMessage {
  const NusImageEndMessage();
}

final class NusErrorMessage extends NusInMessage {
  final int code;

  const NusErrorMessage({required this.code});

  bool get isBusy => code == NusErrorCode.busy;
}

final class NusUpdateStatusMessage extends NusInMessage {
  final int status;
  final int offset;

  const NusUpdateStatusMessage({required this.status, required this.offset});

  bool get isReady => status == NusUpdateStatus.ready;
  bool get isProgress => status == NusUpdateStatus.progress;
  bool get isComplete => status == NusUpdateStatus.complete;

  @override
  String toString() => 'NusUpdateStatusMessage(status: $status, offset: $offset)';
}

final class NusVersionMessage extends NusInMessage {
  final String version;

  const NusVersionMessage({required this.version});

  @override
  String toString() => 'NusVersionMessage(version: $version)';
}

final class NusDeviceIdMessage extends NusInMessage {
  final String deviceId;

  const NusDeviceIdMessage({required this.deviceId});

  @override
  String toString() => 'NusDeviceIdMessage(deviceId: $deviceId)';
}
