import 'dart:typed_data';

import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';

class FingerprintFrame {
  final int format;
  final int width;
  final int height;
  final int totalLength;
  final Uint8List bytes;

  const FingerprintFrame({
    required this.format,
    required this.width,
    required this.height,
    required this.totalLength,
    required this.bytes,
  });
}

class FingerprintFrameAssembler {
  int? _format;
  int? _width;
  int? _height;
  int? _totalLength;
  Uint8List? _imageBytes;

  void reset() {
    _format = null;
    _width = null;
    _height = null;
    _totalLength = null;
    _imageBytes = null;
  }

  FingerprintFrame? consume(NusInMessage message) {
    if (message is NusImageStartMessage) {
      _format = message.format;
      _width = message.width;
      _height = message.height;
      _totalLength = message.totalLength;
      _imageBytes = Uint8List(message.totalLength);
      return null;
    }

    if (message is NusImageChunkMessage) {
      final Uint8List? target = _imageBytes;
      if (target == null) return null;

      final int start = message.offset;
      final int end = start + message.bytes.length;
      if (start < 0 || end > target.length) return null;
      target.setRange(start, end, message.bytes);
      return null;
    }

    if (message is NusImageEndMessage) {
      if (_format == null ||
          _width == null ||
          _height == null ||
          _totalLength == null ||
          _imageBytes == null) {
        reset();
        return null;
      }

      final FingerprintFrame frame = FingerprintFrame(
        format: _format!,
        width: _width!,
        height: _height!,
        totalLength: _totalLength!,
        bytes: _imageBytes!,
      );
      reset();
      return frame;
    }

    return null;
  }
}

class FingerprintImageDecoder {
  static Uint8List decodePacked4bppToGray8(FingerprintFrame frame) {
    if (frame.format != 2) {
      throw ArgumentError('Unsupported fingerprint format: ${frame.format}');
    }

    final int pixelCount = frame.width * frame.height;
    final Uint8List gray = Uint8List(pixelCount);

    int pixelIndex = 0;
    for (final int b in frame.bytes) {
      if (pixelIndex < pixelCount) {
        final int highNibble = (b >> 4) & 0x0F;
        gray[pixelIndex++] = highNibble * 17;
      }
      if (pixelIndex < pixelCount) {
        final int lowNibble = b & 0x0F;
        gray[pixelIndex++] = lowNibble * 17;
      }
      if (pixelIndex >= pixelCount) break;
    }

    return gray;
  }
}
