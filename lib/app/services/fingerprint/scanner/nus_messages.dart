import 'dart:typed_data';

sealed class NusInMessage {
  const NusInMessage();
}

final class NusLineMessage extends NusInMessage {
  final String text;

  const NusLineMessage(this.text);
}

final class NusImageStartMessage extends NusInMessage {
  final int format;
  final int width;
  final int height;
  final int totalLength;

  const NusImageStartMessage({
    required this.format,
    required this.width,
    required this.height,
    required this.totalLength,
  });
}

final class NusImageChunkMessage extends NusInMessage {
  final int offset;
  final Uint8List bytes;

  const NusImageChunkMessage({
    required this.offset,
    required this.bytes,
  });
}

final class NusImageEndMessage extends NusInMessage {
  const NusImageEndMessage();
}
