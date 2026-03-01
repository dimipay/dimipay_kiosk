import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/controller.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/scanner.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:dimipay_kiosk/app/services/timer/service.dart';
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
  Timer? progressTimer;
  Timer? secondTimer;

  String transactionId = '';
  List<ProductItem> productItems = <ProductItem>[];
  String dpToken = '';

  NusClient? _scannerClient;
  StreamSubscription<FingerprintFrame>? _frameSub;
  StreamSubscription<String>? _lineSub;
  bool _scannerReady = false;
  bool _fingerprintLookupInProgress = false;
  bool _flowCompleted = false;
  bool _qrInProgress = false;
  Timer? _fingerprintFlowRetryTimer;
  Timer? _captureRetryTimer;

  @override
  void onInit() {
    timerService.stopTimer();
    super.onInit();
    final args = Get.arguments;
    if (args != null && args is Map<String, dynamic>) {
      transactionId = args['transactionId'] ?? '';
      productItems = args['productItems'];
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

  void startTimers() {
    progressTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (progress.value > 0) {
        progress.value = max(0, progress.value - 1 / 300);
      } else {
        timer.cancel();
        Get.back();
      }
    });

    secondTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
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

    await _lineSub?.cancel();
    _lineSub = client.lineStream.listen((String line) async {
      if (_flowCompleted) return;
      debugPrint('[FP][PAYMENT] line: $line');
      if (line == 'READY') {
        await _requestCaptureBestEffort();
        return;
      }
      if (line == 'FP_SEC_REQUIRED') {
        _scheduleCaptureRetry();
        return;
      }
      if (line == 'FP_DONE') {
        await _requestCaptureBestEffort();
      }
    });

    await _frameSub?.cancel();
    _frameSub = client.frameStream.listen((FingerprintFrame frame) {
      unawaited(_handleFingerprintFrame(frame));
    });

    _scannerReady = true;
    await _requestCaptureBestEffort();
  }

  Future<void> _handleFingerprintFrame(FingerprintFrame frame) async {
    if (_flowCompleted ||
        _fingerprintLookupInProgress ||
        transactionId.isEmpty) {
      return;
    }

    _fingerprintLookupInProgress = true;
    try {
      final data = await fingerprintService.getUserWithFingerprint(
        image: frame.bytes,
        transactionId: transactionId,
        width: frame.width,
        height: frame.height,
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
        },
      );
    } on NoMatchedFingerprintUserException {
      if (_flowCompleted) {
        return;
      }
      await _requestCaptureBestEffort();
    } on NoTransactionIdFoundException catch (e) {
      debugPrint('[FP][PAYMENT] transactionId error: ${e.message}');
      _scheduleFingerprintFlowRetry();
    } on UnknownException catch (e) {
      debugPrint('[FP][PAYMENT] unknown fingerprint error: ${e.message}');
      _scheduleFingerprintFlowRetry();
    } catch (e) {
      debugPrint('[FP][PAYMENT] unexpected fingerprint error: $e');
      _scheduleFingerprintFlowRetry();
    } finally {
      _fingerprintLookupInProgress = false;
    }
  }

  Future<void> _requestCaptureBestEffort() async {
    if (_flowCompleted || !_scannerReady) return;
    try {
      _captureRetryTimer?.cancel();
      await _scannerClient?.requestFingerprintCapture();
    } catch (_) {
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
    _captureRetryTimer?.cancel();
    _captureRetryTimer = null;
    _fingerprintFlowRetryTimer?.cancel();
    _fingerprintFlowRetryTimer = null;
    if (sendAbort) {
      await _abortScannerBestEffort();
    }
    await _frameSub?.cancel();
    _frameSub = null;
    await _lineSub?.cancel();
    _lineSub = null;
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
    if (_flowCompleted || !_scannerReady) {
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
    progressTimer?.cancel();
    progressTimer = null;
    secondTimer?.cancel();
    secondTimer = null;
  }

  @override
  void onClose() {
    _stopTimers();
    unawaited(_disposeScanner(sendAbort: !_flowCompleted));
    timerService.startTimer();
    super.onClose();
  }
}
