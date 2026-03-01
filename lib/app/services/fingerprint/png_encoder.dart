import 'dart:typed_data';

import 'package:image/image.dart' as img;

class FingerprintPngEncoder {
  static const int defaultWidth = 160;
  static const int defaultHeight = 160;

  static Uint8List encodePacked4bppToPng(
    Uint8List packed4bpp, {
    int width = defaultWidth,
    int height = defaultHeight,
  }) {
    final int expectedLength = (width * height) ~/ 2;
    if (packed4bpp.length != expectedLength) {
      throw ArgumentError(
        'Invalid packed 4bpp length. expected=$expectedLength, actual=${packed4bpp.length}',
      );
    }

    final img.Image gray = img.Image(width: width, height: height);
    int pixelIndex = 0;
    final int pixelCount = width * height;

    for (final int b in packed4bpp) {
      if (pixelIndex < pixelCount) {
        final int highNibble = (b >> 4) & 0x0F;
        final int v = highNibble * 17;
        final int x = pixelIndex % width;
        final int y = pixelIndex ~/ width;
        gray.setPixelRgba(x, y, v, v, v, 255);
        pixelIndex++;
      }
      if (pixelIndex < pixelCount) {
        final int lowNibble = b & 0x0F;
        final int v = lowNibble * 17;
        final int x = pixelIndex % width;
        final int y = pixelIndex ~/ width;
        gray.setPixelRgba(x, y, v, v, v, 255);
        pixelIndex++;
      }
      if (pixelIndex >= pixelCount) break;
    }

    return Uint8List.fromList(img.encodePng(gray));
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
