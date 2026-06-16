import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/controller.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/scanner.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/progress_state.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:dimipay_kiosk/app/services/timer/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'dart:async';
import 'dart:math';

import 'package:dimipay_kiosk/app/routes/routes.dart';

class PaymentPageController extends GetxController {
  TimerService timerService = Get.find<TimerService>();
  FingerprintService fingerprintService = Get.find<FingerprintService>();
  FingerprintScannerConnectionService scannerConnectionService =
      Get.find<FingerprintScannerConnectionService>();

  final progress = 1.0.obs;
  final remainingTime = 30.obs;
  final fingerprintProgressState = FingerprintProgressState.idle.obs;
  Timer? progressTimer;
  Timer? secondTimer;

  String transactionId = '';
  List<ProductItem> productItems = <ProductItem>[];
  String dpToken = '';

  NusClient? _scannerClient;
  StreamSubscription<FingerprintFrame>? _frameSub;
  StreamSubscription<NusInMessage>? _messageSub;
  bool _scannerReady = false;
  bool _isFingerOn = false;
  bool _captureRequestedForCurrentTouch = false;
  bool _fingerOnAtEntry = false;
  bool _fingerprintLookupInProgress = false;
  bool _flowCompleted = false;
  bool _qrInProgress = false;
  Timer? _fingerprintFlowRetryTimer;
  Timer? _captureRetryTimer;
  Timer? _fingerOffDebounceTimer;
  bool _isCountdownPaused = false;

  @override
  void onInit() {
    timerService.stopTimer();
    super.onInit();
    final args = Get.arguments;
    if (args != null && args is Map<String, dynamic>) {
      transactionId = args['transactionId'] ?? '';
      productItems = args['productItems'];
      _fingerOnAtEntry = args['fingerOnAtEntry'] == true;
      _isFingerOn = _fingerOnAtEntry;
    }
    startTimers();
    unawaited(_startFingerprintFlow());
  }

  Future<void> payQR() async {
    if (_flowCompleted || _qrInProgress) {
      return;
    }
    _qrInProgress = true;
    _flowCompleted = true;
    _stopTimers();
    await _disposeScanner(sendAbort: true);

    Get.offAndToNamed(Routes.PAYMENT_PENDING, arguments: {
      'type': PaymentType.qr,
      'transactionId': transactionId,
      'productItems': productItems,
      'dpToken': dpToken,
    });
  }

  void setDPToken({required String barcode}) {
    dpToken = barcode;
    unawaited(payQR());
  }

  String get fingerprintTitle {
    switch (fingerprintProgressState.value) {
      case FingerprintProgressState.capturingImage:
        return '센서에서 지문 이미지를 가져오는 중입니다...';
      case FingerprintProgressState.matchingOnServer:
        return '서버에서 지문을 확인하는 중입니다...';
      case FingerprintProgressState.idle:
        return '디미페이 앱의 결제 QR이나 지문을 스캔해주세요.';
    }
  }

  String get fingerprintSubtitle {
    switch (fingerprintProgressState.value) {
      case FingerprintProgressState.capturingImage:
        return '센서에서 손가락을 떼지 말아주세요.';
      case FingerprintProgressState.matchingOnServer:
        return '잠시만 기다려주세요.';
      case FingerprintProgressState.idle:
        return '상품 스캔 창에서 결제 QR를 바로 스캔하면\n빠르게 결제를 완료할 수 있습니다.';
    }
  }

  void startTimers() {
    progressTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (_isCountdownPaused) {
        return;
      }
      if (progress.value > 0) {
        progress.value = max(0, progress.value - 1 / 300);
      } else {
        timer.cancel();
        Get.back();
      }
    });

    secondTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_isCountdownPaused) {
        return;
      }
      timerService.stopTimer();
      if (remainingTime.value > 0) {
        remainingTime.value--;
      } else {
        timer.cancel();
        progressTimer?.cancel();
        Get.back();
      }
    });
  }

  Future<void> _startFingerprintFlow() async {
    if (_flowCompleted || transactionId.isEmpty) {
      return;
    }

    final bool connected = await scannerConnectionService.ensureConnected();
    if (!connected) {
      _scannerReady = false;
      _scheduleFingerprintFlowRetry();
      return;
    }

    final NusClient? client = scannerConnectionService.client;
    if (client == null) {
      _scannerReady = false;
      _scheduleFingerprintFlowRetry();
      return;
    }

    _fingerprintFlowRetryTimer?.cancel();
    _scannerClient = client;
    _isFingerOn =
        _isFingerOn || _fingerOnAtEntry || scannerConnectionService.isFingerOn;

    await _messageSub?.cancel();
    _messageSub = client.messageStream.listen((NusInMessage message) {
      if (_flowCompleted) return;

      switch (message) {
        case final NusFingerTouchStateMessage stateMessage:
          unawaited(_handleFingerTouchChanged(stateMessage.isFingerOn));
          return;
        case final NusErrorMessage errorMessage:
          unawaited(_handleScannerError(errorMessage));
          return;
        default:
          return;
      }
    });

    await _frameSub?.cancel();
    _frameSub = client.frameStream.listen((FingerprintFrame frame) {
      unawaited(_handleFingerprintFrame(frame));
    });

    _scannerReady = true;
    if (_isFingerOn) {
      await _requestCaptureBestEffort();
    }
  }

  Future<void> _handleFingerprintFrame(FingerprintFrame frame) async {
    if (_flowCompleted ||
        _fingerprintLookupInProgress ||
        transactionId.isEmpty) {
      return;
    }

    _fingerprintLookupInProgress = true;
    _captureRequestedForCurrentTouch = false;
    _fingerOnAtEntry = false;
    _showFingerprintMatchingUi();
    try {
      final data = await fingerprintService.getUserWithFingerprint(
        image: frame.bytes,
        transactionId: transactionId,
        width: frame.width,
        height: frame.height,
        bpp: frame.bpp,
      );

      if (_flowCompleted) return;
      if (data.paymentOtp == null || data.paymentOtp!.isEmpty) {
        throw Exception('Fingerprint OTP is empty');
      }
      if (data.methods.isEmpty) {
        throw Exception('No fingerprint payment methods');
      }

      _flowCompleted = true;
      _stopTimers();
      await _abortScannerBestEffort();
      await _disposeScanner(sendAbort: false);

      final String paymentMethodId =
          data.mainPaymentMethodId?.isNotEmpty == true
              ? data.mainPaymentMethodId!
              : data.methods.first.id;

      Get.offNamed(
        Routes.PAYMENT_SELECT,
        arguments: {
          'type': PaymentType.fingerprint,
          'transactionId': transactionId,
          'productItems': productItems,
          'otp': data.paymentOtp,
          'paymentMethodId': paymentMethodId,
          'paymentMethods': data.methods,
          'fallbackRoute': Routes.PAYMENT,
          'fallbackArguments': {
            'transactionId': transactionId,
            'productItems': productItems,
            'fingerOnAtEntry': false,
          },
        },
      );
    } on NoMatchedFingerprintUserException catch (e) {
      if (_flowCompleted) {
        return;
      }
      _clearFingerprintProgressUi();
      DPAlertModal.open(
        e.message.isNotEmpty ? e.message : '일치하는 지문 사용자를 찾지 못했습니다.',
      );
    } on NoTransactionIdFoundException catch (e) {
      debugPrint('[FP][PAYMENT] transactionId error: ${e.message}');
      _clearFingerprintProgressUi();
      _scheduleFingerprintFlowRetry();
    } on UnknownException catch (e) {
      debugPrint('[FP][PAYMENT] unknown fingerprint error: ${e.message}');
      _clearFingerprintProgressUi();
      _scheduleFingerprintFlowRetry();
    } catch (e) {
      debugPrint('[FP][PAYMENT] unexpected fingerprint error: $e');
      _clearFingerprintProgressUi();
      _scheduleFingerprintFlowRetry();
    } finally {
      _fingerprintLookupInProgress = false;
    }
  }

  Future<void> _handleScannerError(NusErrorMessage message) async {
    if (_flowCompleted) {
      return;
    }

    if (!_fingerprintLookupInProgress) {
      _captureRequestedForCurrentTouch = false;
    }
    if (message.isBusy) {
      if (!_fingerprintLookupInProgress) {
        _showFingerprintCapturingUi();
      }
      _scheduleCaptureRetry();
      return;
    }

    _scannerReady = false;
    if (!_fingerprintLookupInProgress) {
      if (_isFingerOn) {
        _showFingerprintCapturingUi();
      } else {
        _clearFingerprintProgressUi();
      }
    }
    _scheduleFingerprintFlowRetry();
  }

  Future<void> _handleFingerTouchChanged(bool isFingerOn) async {
    _isFingerOn = isFingerOn;

    if (isFingerOn) {
      _fingerOnAtEntry = false;
      _fingerOffDebounceTimer?.cancel();
      if (!_fingerprintLookupInProgress) {
        _showFingerprintCapturingUi();
      }
      await _requestCaptureBestEffort();
      return;
    }

    _fingerOnAtEntry = false;
    if (_captureRequestedForCurrentTouch) {
      return;
    }
    _fingerOffDebounceTimer?.cancel();
    _fingerOffDebounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (!_isFingerOn && !_fingerprintLookupInProgress) {
        _clearFingerprintProgressUi();
      }
    });
  }

  Future<void> _requestCaptureBestEffort() async {
    if (_flowCompleted ||
        !_scannerReady ||
        !(_isFingerOn || _fingerOnAtEntry) ||
        _captureRequestedForCurrentTouch) {
      return;
    }
    try {
      _captureRetryTimer?.cancel();
      await _scannerClient?.requestFingerprintCapture();
      _captureRequestedForCurrentTouch = true;
      _showFingerprintCapturingUi();
    } catch (_) {
      _captureRequestedForCurrentTouch = false;
      if (_isFingerOn) {
        _showFingerprintCapturingUi();
      } else {
        _clearFingerprintProgressUi();
      }
      _scannerReady = false;
      _scheduleFingerprintFlowRetry();
    }
  }

  Future<void> _abortScannerBestEffort() async {
    if (!_scannerReady) return;
    try {
      await _scannerClient?.requestFingerprintAbort();
    } catch (_) {
      // ignore
    }
  }

  Future<void> _disposeScanner({bool sendAbort = false}) async {
    _clearFingerprintProgressUi();
    _fingerOffDebounceTimer?.cancel();
    _fingerOffDebounceTimer = null;
    _captureRetryTimer?.cancel();
    _captureRetryTimer = null;
    _fingerprintFlowRetryTimer?.cancel();
    _fingerprintFlowRetryTimer = null;
    _isFingerOn = false;
    _fingerOnAtEntry = false;
    _captureRequestedForCurrentTouch = false;
    if (sendAbort) {
      await _abortScannerBestEffort();
    }
    await _frameSub?.cancel();
    _frameSub = null;
    await _messageSub?.cancel();
    _messageSub = null;
    _scannerClient = null;
    _scannerReady = false;
  }

  void _scheduleFingerprintFlowRetry() {
    if (_flowCompleted) return;
    if (_fingerprintFlowRetryTimer?.isActive == true) {
      return;
    }
    _fingerprintFlowRetryTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_startFingerprintFlow());
    });
  }

  void _scheduleCaptureRetry() {
    if (_flowCompleted ||
        !_scannerReady ||
        !(_isFingerOn ||
            _fingerOnAtEntry ||
            _captureRequestedForCurrentTouch)) {
      return;
    }
    if (_captureRetryTimer?.isActive == true) {
      return;
    }
    _captureRetryTimer = Timer(const Duration(milliseconds: 800), () async {
      await _requestCaptureBestEffort();
    });
  }

  void _stopTimers() {
    _clearFingerprintProgressUi();
    progressTimer?.cancel();
    progressTimer = null;
    secondTimer?.cancel();
    secondTimer = null;
  }

  void _showFingerprintCapturingUi() {
    fingerprintProgressState.value = FingerprintProgressState.capturingImage;
    _isCountdownPaused = true;
  }

  void _showFingerprintMatchingUi() {
    fingerprintProgressState.value = FingerprintProgressState.matchingOnServer;
    _isCountdownPaused = true;
  }

  void _clearFingerprintProgressUi() {
    fingerprintProgressState.value = FingerprintProgressState.idle;
    _isCountdownPaused = false;
  }

  @override
  void onClose() {
    _stopTimers();
    unawaited(_disposeScanner(sendAbort: !_flowCompleted));
    timerService.startTimer();
    super.onClose();
  }
}
