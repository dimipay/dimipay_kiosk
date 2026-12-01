import 'dart:typed_data';

import 'package:image/image.dart' as img;

class FingerprintPngEncoder {
  static const int defaultWidth = 256;
  static const int defaultHeight = 360;
  static const int defaultBpp = 8;

  static Uint8List encodeToPng(
    Uint8List bytes, {
    int width = defaultWidth,
    int height = defaultHeight,
    int bpp = defaultBpp,
  }) {
    if (bpp == 8) {
      return encodeGrayscale8bppToPng(bytes, width: width, height: height);
    }
    return encodePackedGrayscaleToPng(
      bytes,
      width: width,
      height: height,
      bpp: bpp,
    );
  }

  static Uint8List encodePacked1bppToPng(
    Uint8List packed1bpp, {
    int width = defaultWidth,
    int height = defaultHeight,
  }) {
    return encodePackedGrayscaleToPng(
      packed1bpp,
      width: width,
      height: height,
      bpp: 1,
    );
  }

  static Uint8List encodePackedGrayscaleToPng(
    Uint8List packedBytes, {
    int width = defaultWidth,
    int height = defaultHeight,
    required int bpp,
  }) {
    if (bpp <= 0 || bpp > 7) {
      throw ArgumentError('Unsupported packed grayscale bpp: $bpp');
    }

    final int expectedLength = imageByteLength(
      width: width,
      height: height,
      bpp: bpp,
    );
    if (packedBytes.length != expectedLength) {
      throw ArgumentError(
        'Invalid packed ${bpp}bpp length. expected=$expectedLength, actual=${packedBytes.length}',
      );
    }

    final img.Image gray = img.Image(width: width, height: height);
    final int pixelCount = width * height;
    final int maxValue = (1 << bpp) - 1;
    int pixelIndex = 0;
    int bitOffset = 0;

    while (pixelIndex < pixelCount) {
      int sample = 0;
      for (int bit = 0; bit < bpp; bit++) {
        final int absoluteBit = bitOffset + bit;
        final int byte = packedBytes[absoluteBit ~/ 8] & 0xFF;
        final int shift = 7 - (absoluteBit % 8);
        sample = (sample << 1) | ((byte >> shift) & 0x01);
      }

      final int value = (sample * 255 / maxValue).round();
      final int x = pixelIndex % width;
      final int y = pixelIndex ~/ width;
      gray.setPixelRgba(x, y, value, value, value, 255);

      bitOffset += bpp;
      pixelIndex++;
    }

    return Uint8List.fromList(img.encodePng(gray));
  }

  static Uint8List encodeGrayscale8bppToPng(
    Uint8List grayscale8bpp, {
    int width = defaultWidth,
    int height = defaultHeight,
  }) {
    final int expectedLength = imageByteLength(
      width: width,
      height: height,
      bpp: 8,
    );
    if (grayscale8bpp.length != expectedLength) {
      throw ArgumentError(
        'Invalid 8bpp grayscale length. expected=$expectedLength, actual=${grayscale8bpp.length}',
      );
    }

    final img.Image gray = img.Image(width: width, height: height);
    for (int pixelIndex = 0; pixelIndex < grayscale8bpp.length; pixelIndex++) {
      final int value = grayscale8bpp[pixelIndex] & 0xFF;
      final int x = pixelIndex % width;
      final int y = pixelIndex ~/ width;
      gray.setPixelRgba(x, y, value, value, value, 255);
    }

    return Uint8List.fromList(img.encodePng(gray));
  }

  static int imageByteLength({
    required int width,
    required int height,
    required int bpp,
  }) {
    return ((width * height * bpp) + 7) ~/ 8;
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
