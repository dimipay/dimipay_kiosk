import 'package:dimipay_kiosk/app/services/fingerprint/firmware/service.dart';
import 'package:get/get.dart';

/// 표시 문자열만 만든다. Rx 는 페이지의 단일 Obx 가 직접 읽고 값으로 넘긴다.
/// 게터 안에서 조건부로 Rx 를 읽으면 상태에 따라 구독이 안 걸릴 수 있다.
class FirmwareUpdatePageController extends GetxController {
  final FingerprintFirmwareUpdateService firmware =
      Get.find<FingerprintFirmwareUpdateService>();

  String titleOf(FingerprintFirmwareUpdateState state) {
    switch (state) {
      case FingerprintFirmwareUpdateState.verifying:
        return '센서 재시작 중...';
      case FingerprintFirmwareUpdateState.failed:
        return '펌웨어 업데이트 실패';
      case FingerprintFirmwareUpdateState.idle:
      case FingerprintFirmwareUpdateState.checking:
      case FingerprintFirmwareUpdateState.downloading:
      case FingerprintFirmwareUpdateState.transferring:
        return '펌웨어 업데이트 중...';
    }
  }

  String descriptionOf(FingerprintFirmwareUpdateState state) {
    switch (state) {
      case FingerprintFirmwareUpdateState.downloading:
        return '펌웨어를 내려받고 있습니다.';
      case FingerprintFirmwareUpdateState.transferring:
        return '지문 센서로 전송하고 있습니다.';
      case FingerprintFirmwareUpdateState.verifying:
        return '센서에 다시 연결해 버전을 확인하고 있습니다.';
      case FingerprintFirmwareUpdateState.failed:
        return '잠시 후 다시 시도합니다.';
      case FingerprintFirmwareUpdateState.idle:
      case FingerprintFirmwareUpdateState.checking:
        return '전원을 끄지 마세요.';
    }
  }

  /// 전송 중에만 진행률을 알 수 있다. 그 외에는 indeterminate.
  double? progressValueOf(
    FingerprintFirmwareUpdateState state,
    double progress,
  ) {
    if (state != FingerprintFirmwareUpdateState.transferring) {
      return null;
    }
    return progress.clamp(0.0, 1.0).toDouble();
  }

  String progressLabelOf(
    FingerprintFirmwareUpdateState state,
    double progress,
    int sentBytes,
    int totalBytes,
  ) {
    if (state != FingerprintFirmwareUpdateState.transferring) {
      return '';
    }
    final int percent = (progress.clamp(0.0, 1.0) * 100).round();
    final int sentKb = (sentBytes / 1024).round();
    final int totalKb = (totalBytes / 1024).round();
    return '$percent%  ($sentKb KB / $totalKb KB)';
  }

  String attemptLabelOf(int attempt) {
    if (attempt <= 1) {
      return '';
    }
    return '재시도 $attempt/${FingerprintFirmwareUpdateService.maxAttempts}';
  }

  String versionLabelOf(String? version) =>
      version == null ? '' : '버전 $version';
}
