import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/provider/api_interface.dart';
import 'package:dimipay_kiosk/app/provider/model/response.dart';
import 'package:dio/dio.dart';
import 'package:get/get.dart';

/// 백엔드 `FpFirmwareUpdateStatusEnum` 과 1:1.
enum FpFirmwareUpdateReportStatus {
  success('SUCCESS'),

  /// 다운로드/전송/재연결 실패.
  failed('FAILED'),

  /// 센서는 다시 켜졌지만 이전 버전이다. MCUboot 가 이미지를 거절했다.
  mcubootRejection('MCUBOOT_REJECTION');

  const FpFirmwareUpdateReportStatus(this.wire);

  final String wire;
}

class FingerprintFirmwareRepository {
  final SecureApiProvider secureApi;

  FingerprintFirmwareRepository({SecureApiProvider? secureApi})
      : secureApi = secureApi ?? Get.find<SecureApiProvider>();

  /// 백엔드가 활성으로 지정한 펌웨어 버전. 등록된 펌웨어가 없으면 null.
  Future<String?> getActiveVersion() async {
    const String url = '/kiosk/fingerprint/firmware';

    try {
      final DPHttpResponse response = await secureApi.get(url);
      final String? version = response.data?['version'] as String?;
      final String trimmed = (version ?? '').trim();
      return trimmed.isEmpty ? null : trimmed;
    } on DioException catch (e) {
      throw UnknownException(message: e.response?.data['message']);
    }
  }

  /// 해당 버전 signed image의 presigned download URL.
  Future<String> getDownloadUrl(String version) async {
    final String url = '/kiosk/fingerprint/firmware/$version';

    try {
      final DPHttpResponse response = await secureApi.get(url);
      final String downloadUrl = (response.data?['url'] as String?) ?? '';
      if (downloadUrl.isEmpty) {
        throw UnknownException(message: '펌웨어 다운로드 URL을 받지 못했습니다.');
      }
      return downloadUrl;
    } on DioException catch (e) {
      throw UnknownException(message: e.response?.data['message']);
    }
  }

  /// 시도 결과를 서버에 남긴다.
  Future<void> reportUpdateResult({
    required String version,
    required FpFirmwareUpdateReportStatus status,
    required String reason,
  }) async {
    final String url = '/kiosk/fingerprint/firmware/$version/report';

    try {
      await secureApi.dio.post<dynamic>(
        url,
        data: <String, dynamic>{
          'status': status.wire,
          'reason': reason,
        },
      );
    } on DioException catch (e) {
      throw UnknownException(message: e.response?.data['message']);
    }
  }
}
