import 'dart:typed_data';

/// 스트리밍용 IEEE CRC32. 펌웨어의 `crc32_ieee_update` 체인과 동일한 값을 낸다.
class Crc32 {
  static final Uint32List _table = _buildTable();

  int _crc = 0xFFFFFFFF;

  void update(List<int> bytes) {
    int crc = _crc;
    for (final int byte in bytes) {
      crc = _table[(crc ^ byte) & 0xFF] ^ (crc >> 8);
    }
    _crc = crc;
  }

  int get value => (_crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;

  static Uint32List _buildTable() {
    final Uint32List table = Uint32List(256);
    for (int i = 0; i < 256; i++) {
      int value = i;
      for (int bit = 0; bit < 8; bit++) {
        value = (value & 1) == 1 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1);
      }
      table[i] = value;
    }
    return table;
  }
}
