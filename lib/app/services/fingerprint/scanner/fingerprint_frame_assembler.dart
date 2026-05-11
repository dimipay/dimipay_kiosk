import 'dart:typed_data';

import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';

class FingerprintFrame {
  final int width;
  final int height;
  final Uint8List bytes;

  const FingerprintFrame({
    required this.width,
    required this.height,
    required this.bytes,
  });

  int get totalLength => bytes.length;
}

class FingerprintFrameAssembler {
  int? _width;
  int? _height;
  int? _expectedLength;
  int _receivedLength = 0;
  BytesBuilder? _bytesBuilder;

  void reset() {
    _width = null;
    _height = null;
    _expectedLength = null;
    _receivedLength = 0;
    _bytesBuilder = null;
  }

  FingerprintFrame? consume(NusInMessage message) {
    switch (message) {
      case NusImageHeaderMessage(:final width, :final height):
        _startFrame(width: width, height: height);
        return null;
      case NusImageDataMessage(:final bytes):
        _appendChunk(bytes);
        return null;
      case NusImageEndMessage():
        return _finishFrame();
      default:
        return null;
    }
  }

  void _startFrame({
    required int width,
    required int height,
  }) {
    reset();
    if (width <= 0 || height <= 0) {
      return;
    }

    _width = width;
    _height = height;
    _expectedLength = NusProtocol.packed1bppLength(
      width: width,
      height: height,
    );
    _bytesBuilder = BytesBuilder(copy: false);
  }

  void _appendChunk(Uint8List bytes) {
    final int? expectedLength = _expectedLength;
    final BytesBuilder? bytesBuilder = _bytesBuilder;
    if (expectedLength == null || bytesBuilder == null) {
      return;
    }

    final int nextLength = _receivedLength + bytes.length;
    if (nextLength > expectedLength) {
      reset();
      return;
    }

    bytesBuilder.add(bytes);
    _receivedLength = nextLength;
  }

  FingerprintFrame? _finishFrame() {
    final int? width = _width;
    final int? height = _height;
    final int? expectedLength = _expectedLength;
    final BytesBuilder? bytesBuilder = _bytesBuilder;

    if (width == null ||
        height == null ||
        expectedLength == null ||
        bytesBuilder == null ||
        _receivedLength != expectedLength) {
      reset();
      return null;
    }

    final FingerprintFrame frame = FingerprintFrame(
      width: width,
      height: height,
      bytes: bytesBuilder.takeBytes(),
    );
    reset();
    return frame;
  }
}
