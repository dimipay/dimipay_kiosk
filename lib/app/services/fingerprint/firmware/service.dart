import 'dart:async';

import 'package:dimipay_kiosk/app/core/utils/ios_console_logger.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/checkout/session.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/firmware/dfu_uploader.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/firmware/repository.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/connection_service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/nus_client.dart';
import 'package:get/get.dart';

/// 한 번의 시도 결과. 그대로 서버 보고 payload 가 된다.
class _AttemptOutcome {
  final FpFirmwareUpdateReportStatus status;
  final String reason;

  const _AttemptOutcome(this.status, this.reason);

  bool get isSuccess => status == FpFirmwareUpdateReportStatus.success;
}

enum FingerprintFirmwareUpdateState {
  idle,
  checking,

  /// presigned URL에서 이미지를 받는 중.
  downloading,

  /// BLE로 이미지를 밀어넣는 중.
  transferring,

  /// 센서 재부팅을 기다리며 재연결/버전 확인 중.
  verifying,

  failed,
}

/// 벽시계 기준 매 30초(:00, :30)마다 센서 펌웨어 버전을 조회해 백엔드 활성
/// 버전과 다르면 presigned URL을 받아 그대로 DFU 한다.
///
/// 한 버전당 최대 [maxAttempts]번 시도하고, 그래도 센서가 새 버전으로 올라오지
/// 않으면 그 버전은 포기한다. 백엔드가 다른 버전을 활성화하면 다시 시도한다.
class FingerprintFirmwareUpdateService extends GetxService {
  static const String _logTag = 'FP_FIRMWARE';
  static const Duration checkInterval = Duration(seconds: 30);

  /// 첫 시도 + 재시도 1회.
  static const int maxAttempts = 2;

  /// COMPLETE 이후 MCUboot swap + 재부팅 + 재광고까지 기다리는 상한.
  static const Duration verifyTimeout = Duration(seconds: 120);

  final FingerprintFirmwareRepository repository;
  final FingerprintDfuUploader uploader;

  final Rx<FingerprintFirmwareUpdateState> state =
      FingerprintFirmwareUpdateState.idle.obs;
  final RxnString sensorVersion = RxnString();
  final RxnString activeVersion = RxnString();

  /// 전송 진행률 0.0 ~ 1.0.
  final RxDouble progress = 0.0.obs;
  final RxInt sentBytes = 0.obs;
  final RxInt totalBytes = 0.obs;

  /// 현재 시도 회차(1부터). 업데이트 중이 아니면 0.
  final RxInt attempt = 0.obs;

  /// 시도했지만 실패해 포기한 버전들.
  final RxSet<String> abandonedVersions = <String>{}.obs;

  Timer? _timer;
  bool _running = false;
  bool _closing = false;

  FingerprintFirmwareUpdateService({
    FingerprintFirmwareRepository? repository,
    FingerprintDfuUploader? uploader,
  })  : repository = repository ?? FingerprintFirmwareRepository(),
        uploader = uploader ?? FingerprintDfuUploader();

  bool get isUpdating =>
      state.value == FingerprintFirmwareUpdateState.downloading ||
      state.value == FingerprintFirmwareUpdateState.transferring ||
      state.value == FingerprintFirmwareUpdateState.verifying;

  Future<FingerprintFirmwareUpdateService> init() async {
    start();
    return this;
  }

  void start() {
    if (_closing || _timer != null) {
      return;
    }
    IosConsoleLogger.info(_logTag, 'firmware check scheduled every 30s');
    _scheduleNextTick();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void onClose() {
    _closing = true;
    stop();
    super.onClose();
  }

  /// 다음 30초 경계(:00 / :30)까지만 기다린다. 주기 타이머와 달리 체크가
  /// 오래 걸려도 실행 시각이 밀리지 않는다.
  void _scheduleNextTick() {
    final DateTime now = DateTime.now();
    final int periodMs = checkInterval.inMilliseconds;
    final int elapsedMs = (now.second * 1000 + now.millisecond) % periodMs;

    _timer = Timer(Duration(milliseconds: periodMs - elapsedMs), () {
      _timer = null;
      unawaited(_tick());
      if (!_closing) {
        _scheduleNextTick();
      }
    });
  }

  Future<void> _tick() async {
    // DFU 한 번은 30초를 훌쩍 넘길 수 있다. 그동안 도착하는 tick은 버린다.
    if (_running || _closing) {
      return;
    }
    _running = true;
    try {
      await checkAndUpdate();
    } catch (error, stackTrace) {
      state.value = FingerprintFirmwareUpdateState.failed;
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'firmware check failed',
      );
    } finally {
      _running = false;
    }
  }

  /// 한 번의 체크. 예외는 호출자가 처리한다.
  Future<void> checkAndUpdate() async {
    final CheckoutSession session = Get.find<CheckoutSession>();
    if (session.isOpen) {
      return;
    }

    final FingerprintScannerConnectionService connection =
        Get.find<FingerprintScannerConnectionService>();
    final NusClient? client = connection.client;
    if (!connection.isConnected || client == null) {
      return;
    }

    state.value = FingerprintFirmwareUpdateState.checking;

    final String current = await client.requestFirmwareVersion();
    sensorVersion.value = current;

    final String? target = await repository.getActiveVersion();
    activeVersion.value = target;

    if (target == null || target == current) {
      state.value = FingerprintFirmwareUpdateState.idle;
      return;
    }
    if (abandonedVersions.contains(target)) {
      state.value = FingerprintFirmwareUpdateState.idle;
      return;
    }

    IosConsoleLogger.info(
      _logTag,
      'firmware mismatch sensor=$current active=$target; starting DFU',
    );
    await _runUpdate(connection: connection, target: target);
  }

  Future<void> _runUpdate({
    required FingerprintScannerConnectionService connection,
    required String target,
  }) async {
    // DFU 한 번은 30초를 훌쩍 넘긴다. 그동안 체크 타이머는 아예 멈춰두고
    // 업데이트가 끝난 뒤 다음 30초 경계부터 다시 건다.
    stop();

    final String previousRoute = Get.currentRoute;
    _resetProgress();
    state.value = FingerprintFirmwareUpdateState.downloading;
    attempt.value = 1;

    if (previousRoute != Routes.FIRMWARE_UPDATE) {
      Get.offAllNamed(Routes.FIRMWARE_UPDATE);
    }

    try {
      for (int tryCount = 1; tryCount <= maxAttempts; tryCount++) {
        attempt.value = tryCount;
        final _AttemptOutcome outcome = await _attemptUpdate(
          connection: connection,
          target: target,
        );
        await _report(
          version: target,
          outcome: outcome,
          tryCount: tryCount,
        );

        if (outcome.isSuccess) {
          state.value = FingerprintFirmwareUpdateState.idle;
          IosConsoleLogger.info(
            _logTag,
            'firmware updated to $target (attempt $tryCount)',
          );
          return;
        }
      }

      // 두 번 다 새 버전으로 올라오지 못했다. 매 30초마다 같은 실패를
      // 반복하지 않도록 이 버전은 포기한다.
      abandonedVersions.add(target);
      state.value = FingerprintFirmwareUpdateState.failed;
      IosConsoleLogger.warn(
        _logTag,
        'firmware $target abandoned after $maxAttempts attempts',
      );
    } finally {
      attempt.value = 0;
      Get.offAllNamed(Routes.ONBOARDING);
      start();
    }
  }

  /// 시도 결과를 서버에 남긴다. 보고 실패가 업데이트 흐름을 막지는 않는다.
  Future<void> _report({
    required String version,
    required _AttemptOutcome outcome,
    required int tryCount,
  }) async {
    try {
      await repository.reportUpdateResult(
        version: version,
        status: outcome.status,
        reason: '[$tryCount/$maxAttempts] ${outcome.reason}',
      );
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'update report failed for $version',
      );
    }
  }

  /// 한 번의 DFU 시도. 업로드부터 재부팅 후 버전 확인까지 성공해야 성공이다.
  Future<_AttemptOutcome> _attemptUpdate({
    required FingerprintScannerConnectionService connection,
    required String target,
  }) async {
    String? savedDeviceId;

    try {
      final NusClient? client = await _waitForClient(connection);
      if (client == null) {
        IosConsoleLogger.warn(_logTag, 'attempt aborted: sensor not connected');
        return const _AttemptOutcome(
          FpFirmwareUpdateReportStatus.failed,
          '센서에 연결하지 못했습니다.',
        );
      }

      // DFU 로 settings 가 날아가는 경우를 대비해 현재 device ID 를 들고 간다.
      savedDeviceId = await _readDeviceId(client);

      state.value = FingerprintFirmwareUpdateState.downloading;
      _resetProgress();
      final String downloadUrl = await repository.getDownloadUrl(target);

      await uploader.upload(
        client: client,
        downloadUrl: downloadUrl,
        onProgress: (int sent, int total) {
          state.value = FingerprintFirmwareUpdateState.transferring;
          sentBytes.value = sent;
          totalBytes.value = total;
          progress.value = total == 0 ? 0.0 : sent / total;
        },
      );
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'DFU transfer failed for $target',
      );
      return _AttemptOutcome(
        FpFirmwareUpdateReportStatus.failed,
        '전송 실패: $error',
      );
    }

    final _AttemptOutcome outcome =
        await _verify(connection: connection, target: target);
    if (outcome.isSuccess && savedDeviceId != null) {
      await _restoreDeviceId(connection: connection, deviceId: savedDeviceId);
    }
    return outcome;
  }

  Future<String?> _readDeviceId(NusClient client) async {
    try {
      return await client.requestBleName();
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'device ID 조회 실패; DFU 후 복원하지 않는다',
      );
      return null;
    }
  }

  /// DFU 후 device ID 가 기본값으로 돌아갔으면 원래 값으로 되돌린다.
  /// 실패해도 업데이트 자체는 성공으로 둔다.
  Future<void> _restoreDeviceId({
    required FingerprintScannerConnectionService connection,
    required String deviceId,
  }) async {
    try {
      final NusClient? client = await _waitForClient(
        connection,
        timeout: const Duration(seconds: 30),
      );
      if (client == null) {
        IosConsoleLogger.warn(
          _logTag,
          'device ID 복원 실패: 센서에 연결하지 못했다',
        );
        return;
      }

      final String current = await client.requestBleName();
      if (current == deviceId) {
        return;
      }

      final String saved = await client.setBleName(deviceId);
      IosConsoleLogger.info(
        _logTag,
        'device ID 복원 $current -> $saved',
      );

      // 광고 이름은 재부팅해야 새 device ID 로 바뀐다. 응답을 받은 시점에
      // settings 저장은 이미 끝났으므로 바로 리셋해도 안전하다.
      // 재연결은 연결 서비스가 맡는다.
      await client.requestReset();
    } catch (error, stackTrace) {
      IosConsoleLogger.error(
        _logTag,
        error,
        stackTrace,
        message: 'device ID 복원 실패 deviceId=$deviceId',
      );
    }
  }

  /// 센서는 COMPLETE 직후 재부팅한다. 다시 붙어서 버전을 물어보고 새 이미지로
  /// 올라왔는지 확인한다.
  Future<_AttemptOutcome> _verify({
    required FingerprintScannerConnectionService connection,
    required String target,
  }) async {
    state.value = FingerprintFirmwareUpdateState.verifying;
    progress.value = 1.0;

    final DateTime deadline = DateTime.now().add(verifyTimeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 2));

      final NusClient? client = await _waitForClient(
        connection,
        timeout: const Duration(seconds: 10),
      );
      if (client == null) {
        continue;
      }

      try {
        final String version = await client.requestFirmwareVersion();
        sensorVersion.value = version;
        if (version == target) {
          return const _AttemptOutcome(
            FpFirmwareUpdateReportStatus.success,
            '업데이트 완료',
          );
        }
        // 부팅은 했는데 이전 버전이다. MCUboot가 이미지를 거절했다는 뜻이라
        // 더 기다려도 바뀌지 않는다.
        IosConsoleLogger.warn(
          _logTag,
          'sensor booted with $version, expected $target',
        );
        return _AttemptOutcome(
          FpFirmwareUpdateReportStatus.mcubootRejection,
          '센서가 $version 으로 부팅했습니다.',
        );
      } catch (_) {
        // 아직 swap/부팅 중이다. 남은 시간 동안 다시 시도한다.
      }
    }

    IosConsoleLogger.warn(_logTag, 'verify timeout for $target');
    return _AttemptOutcome(
      FpFirmwareUpdateReportStatus.failed,
      '재부팅 후 ${verifyTimeout.inSeconds}초 안에 버전을 확인하지 못했습니다.',
    );
  }

  Future<NusClient?> _waitForClient(
    FingerprintScannerConnectionService connection, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final DateTime deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final NusClient? client = connection.client;
      if (connection.isConnected && client != null) {
        return client;
      }
      try {
        await connection.ensureConnected();
      } catch (_) {
        // 재연결은 연결 서비스의 타이머도 함께 시도한다.
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return null;
  }

  void _resetProgress() {
    progress.value = 0.0;
    sentBytes.value = 0;
    totalBytes.value = 0;
  }
}
