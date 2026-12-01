import 'dart:async';
import 'dart:typed_data';

import 'package:dimipay_kiosk/app/core/utils/ios_console_logger.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/firmware/crc32.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_client.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_messages.dart';
import 'package:dio/dio.dart';

class FingerprintDfuException implements Exception {
  final String message;

  const FingerprintDfuException(this.message);

  @override
  String toString() => 'FingerprintDfuException: $message';
}

/// presigned URL의 signed image를 메모리로 받아 그대로 BLE로 밀어넣는다.
///
/// DFU start 프레임이 전체 이미지 크기와 CRC32를 먼저 요구하므로 이미지를
/// 한 번에 받아둔다. slot 크기가 616KB라 이미지도 그 아래이며, 디스크에는
/// 아무것도 남기지 않는다.
class FingerprintDfuUploader {
  static const String _logTag = 'FP_DFU';

  /// slot1 크기(616KB)를 넘는 응답은 펌웨어가 어차피 거절한다.
  static const int maxImageBytes = 616 * 1024;

  final Dio _dio;

  FingerprintDfuUploader({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 60),
              ),
            );

  Future<void> upload({
    required NusClient client,
    required String downloadUrl,
    void Function(int sent, int total)? onProgress,
    Duration statusTimeout = const Duration(seconds: 15),
    Duration completeTimeout = const Duration(seconds: 60),
  }) async {
    final Uint8List image = await _download(downloadUrl);
    if (image.isEmpty) {
      throw const FingerprintDfuException('펌웨어 이미지가 비어 있습니다.');
    }

    final Crc32 crc = Crc32()..update(image);
    final int checksum = crc.value;
    IosConsoleLogger.info(
      _logTag,
      'image downloaded size=${image.length} crc32=0x${checksum.toRadixString(16)}',
    );

    NusErrorMessage? sensorError;
    final StreamSubscription<NusErrorMessage> errorSub =
        client.errorStream.listen((NusErrorMessage error) {
      sensorError = error;
    });

    void throwIfSensorFailed() {
      final NusErrorMessage? error = sensorError;
      if (error != null) {
        throw FingerprintDfuException('센서가 오류를 반환했습니다. code=${error.code}');
      }
    }

    try {
      Future<NusUpdateStatusMessage> ready = _waitForStatus(
        client: client,
        matches: (NusUpdateStatusMessage message) => message.isReady,
        timeout: statusTimeout,
      );
      await client.requestUpdateMode();
      await ready;

      ready = _waitForStatus(
        client: client,
        matches: (NusUpdateStatusMessage message) => message.isReady,
        timeout: statusTimeout,
      );
      await client.writeUpdateFrame(
        NusUpdateFrame.start(imageSize: image.length, crc32: checksum),
      );
      await ready;
      throwIfSensorFailed();

      final int chunkSize = _chunkSize(client);
      for (int offset = 0; offset < image.length; offset += chunkSize) {
        throwIfSensorFailed();
        final int end = (offset + chunkSize < image.length)
            ? offset + chunkSize
            : image.length;
        await client.writeUpdateFrame(
          NusUpdateFrame.data(
            offset: offset,
            chunk: Uint8List.sublistView(image, offset, end),
          ),
        );
        onProgress?.call(end, image.length);
      }

      // 전송 자체가 30초를 넘길 수 있으므로 COMPLETE 대기는 마지막 프레임
      // 직전에 건다. 브로드캐스트 스트림이라 구독은 write 이전에 걸리고,
      // COMPLETE 는 end 프레임 이후에만 오므로 놓칠 일이 없다.
      final Future<NusUpdateStatusMessage> completed = _waitForStatus(
        client: client,
        matches: (NusUpdateStatusMessage message) => message.isComplete,
        timeout: completeTimeout,
      );
      await client.writeUpdateFrame(NusUpdateFrame.end());
      await completed;
      IosConsoleLogger.info(_logTag, 'dfu complete size=${image.length}');
    } finally {
      await errorSub.cancel();
    }
  }

  /// data 프레임 헤더를 뺀, 한 번의 write로 보낼 수 있는 payload 크기.
  int _chunkSize(NusClient client) {
    final int payload =
        client.maxWriteLength - NusUpdateFrame.dataFrameHeaderLength;
    return payload < 16 ? 16 : payload;
  }

  Future<NusUpdateStatusMessage> _waitForStatus({
    required NusClient client,
    required bool Function(NusUpdateStatusMessage message) matches,
    required Duration timeout,
  }) {
    return client.updateStatusStream.firstWhere(matches).timeout(
          timeout,
          onTimeout: () => throw const FingerprintDfuException(
            'DFU 상태 응답을 기다리다 timeout 되었습니다.',
          ),
        );
  }

  Future<Uint8List> _download(String downloadUrl) async {
    final Response<List<int>> response = await _dio.get<List<int>>(
      downloadUrl,
      options: Options(responseType: ResponseType.bytes),
    );

    final List<int>? body = response.data;
    if (body == null) {
      throw const FingerprintDfuException('펌웨어 응답 본문이 비어 있습니다.');
    }
    if (body.length > maxImageBytes) {
      throw FingerprintDfuException(
        '펌웨어 이미지가 slot 크기를 넘습니다. size=${body.length}',
      );
    }

    return body is Uint8List ? body : Uint8List.fromList(body);
  }
}
