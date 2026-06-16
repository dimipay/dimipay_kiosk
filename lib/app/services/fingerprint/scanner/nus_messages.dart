import 'dart:typed_data';

abstract final class NusCommandCode {
  static const int fingerprintRequest = 0x00;
  static const int fingerprintAbort = 0x01;
  static const int reset = 0x02;
}

abstract final class NusPacketType {
  static const int state = 0x00;
  static const int imageHeader = 0x01;
  static const int imageData = 0x02;
  static const int imageEnd = 0x03;
  static const int error = 0x04;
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
}

abstract final class NusProtocol {
  static const int commandLength = 2;
  static const int packetHeaderLength = 3;
  static const int eof = 0x0A;

  static Uint8List command(int commandCode) =>
      Uint8List.fromList(<int>[commandCode, eof]);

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
