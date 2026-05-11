import 'dart:typed_data';

import 'package:image/image.dart' as img;

class FingerprintPngEncoder {
  static const int defaultWidth = 256;
  static const int defaultHeight = 360;

  static Uint8List encodePacked1bppToPng(
    Uint8List packed1bpp, {
    int width = defaultWidth,
    int height = defaultHeight,
  }) {
    final int expectedLength = packed1bppLength(
      width: width,
      height: height,
    );
    if (packed1bpp.length != expectedLength) {
      throw ArgumentError(
        'Invalid packed 1bpp length. expected=$expectedLength, actual=${packed1bpp.length}',
      );
    }

    final img.Image gray = img.Image(width: width, height: height);
    final int pixelCount = width * height;
    int pixelIndex = 0;

    for (final int byte in packed1bpp) {
      for (int shift = 7; shift >= 0 && pixelIndex < pixelCount; shift--) {
        final int bit = (byte >> shift) & 0x01;
        final int value = bit == 0 ? 0 : 255;
        final int x = pixelIndex % width;
        final int y = pixelIndex ~/ width;
        gray.setPixelRgba(x, y, value, value, value, 255);
        pixelIndex++;
      }
    }

    return Uint8List.fromList(img.encodePng(gray));
  }

  static int packed1bppLength({
    required int width,
    required int height,
  }) {
    return ((width * height) + 7) ~/ 8;
  }

  static bool isPng(Uint8List bytes) {
    if (bytes.length < 8) return false;
    return bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
  }
}
