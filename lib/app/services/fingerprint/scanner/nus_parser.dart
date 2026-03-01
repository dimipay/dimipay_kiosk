import 'dart:typed_data';

import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';

class NusParser {
  static const List<int> _magic = [0x46, 0x50, 0x49, 0x31]; // "FPI1"

  final List<int> _buffer = <int>[];

  List<NusInMessage> feed(Uint8List chunk) {
    _buffer.addAll(chunk);
    final List<NusInMessage> out = <NusInMessage>[];

    while (true) {
      if (_looksLikeImageFrame()) {
        if (_buffer.length < 5) break;

        final int type = _u8(4);
        if (type == 0x01) {
          if (_buffer.length < 14) break;
          final int format = _u8(5);
          final int width = _le16(6);
          final int height = _le16(8);
          final int total = _le32(10);
          _drop(14);
          out.add(NusImageStartMessage(
            format: format,
            width: width,
            height: height,
            totalLength: total,
          ));
          continue;
        }

        if (type == 0x02) {
          if (_buffer.length < 8) break;
          final int offset = _le16(5);
          final int length = _u8(7);
          if (_buffer.length < 8 + length) break;

          final Uint8List payload =
              Uint8List.fromList(_buffer.sublist(8, 8 + length));
          _drop(8 + length);
          out.add(NusImageChunkMessage(offset: offset, bytes: payload));
          continue;
        }

        if (type == 0x03) {
          if (_buffer.length < 5) break;
          _drop(5);
          out.add(const NusImageEndMessage());
          continue;
        }

        // unknown image type: resync
        _buffer.removeAt(0);
        continue;
      }

      final int newLineIndex = _buffer.indexOf(0x0A); // '\n'
      if (newLineIndex < 0) break;

      final Uint8List lineBytes = Uint8List.fromList(
        _buffer.sublist(0, newLineIndex),
      );
      _drop(newLineIndex + 1);
      out.add(
        NusLineMessage(
          String.fromCharCodes(lineBytes).trimRight(),
        ),
      );
    }

    return out;
  }

  void clear() {
    _buffer.clear();
  }

  bool _looksLikeImageFrame() {
    if (_buffer.length < 4) return false;
    return _buffer[0] == _magic[0] &&
        _buffer[1] == _magic[1] &&
        _buffer[2] == _magic[2] &&
        _buffer[3] == _magic[3];
  }

  int _u8(int index) => _buffer[index] & 0xFF;

  int _le16(int index) => _u8(index) | (_u8(index + 1) << 8);

  int _le32(int index) =>
      _u8(index) |
      (_u8(index + 1) << 8) |
      (_u8(index + 2) << 16) |
      (_u8(index + 3) << 24);

  void _drop(int count) {
    _buffer.removeRange(0, count);
  }
}
