import 'dart:async';

import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/controller.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/progress_state.dart';
import 'package:dimipay_kiosk/app/services/auth/service.dart';
import 'package:dimipay_kiosk/app/services/face_sign/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/scanner.dart';
import 'package:dimipay_kiosk/app/services/timer/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:get/get.dart';

enum PinPageType {
  login,
  facesign,
}

class PinPageController extends GetxController {
  AuthService authService = Get.find<AuthService>();
  FaceSignService faceSignService = Get.find<FaceSignService>();
  FingerprintService fingerprintService = Get.find<FingerprintService>();
  FingerprintScannerConnectionService scannerConnectionService =
      Get.find<FingerprintScannerConnectionService>();
  TimerService timerService = Get.find<TimerService>();

  final PinPageType pinPageType =
      Get.arguments?['pinPageType'] ?? PinPageType.login;

  final PaymentType? paymentType = Get.arguments?['type'];
  final String? transactionId = Get.arguments?['transactionId'];
  final List<dynamic>? productItems = Get.arguments?['productItems'];
  final String? paymentPinAuthURL = Get.arguments?['paymentPinAuthURL'];
  final String? paymentMethodId = Get.arguments?['paymentMethodId'];

  final Rx<List<int>> _nums = Rx([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);

  List<int> get nums => _nums.value;

  final Rx<String> _pin = Rx('');

  String get pin => _pin.value;

  bool get backBtnEnabled => pin.isNotEmpty && pin.length < 4;

  bool get numpadEnabled => pin.length < 4;
  final fingerprintProgressState = FingerprintProgressState.idle.obs;

  NusClient? _scannerClient;
  StreamSubscription<FingerprintFrame>? _frameSub;
  StreamSubscription<NusInMessage>? _messageSub;
  bool _scannerReady = false;
  bool _isFingerOn = false;
  bool _captureRequestedForCurrentTouch = false;
  bool _authCompleted = false;
  bool _fingerprintLookupInProgress = false;
  Timer? _fingerprintFlowRetryTimer;
  Timer? _captureRetryTimer;
  Timer? _fingerOffDebounceTimer;

  @override
  void onInit() {
    _shufleList();
    if (pinPageType == PinPageType.facesign) {
      _isFingerOn = Get.arguments?['fingerOnAtEntry'] == true;
      timerService.stopTimer();
      unawaited(_startFingerprintFlow());
    }
    super.onInit();
  }

  @override
  void onClose() {
    if (pinPageType == PinPageType.facesign) {
      _clearFingerprintProgressUi();
      _fingerprintFlowRetryTimer?.cancel();
      _captureRetryTimer?.cancel();
      _fingerOffDebounceTimer?.cancel();
      unawaited(_disposeScanner(sendAbort: !_authCompleted));
      timerService.startTimer();
    }
    super.onClose();
  }

  void _shufleList() {
    _nums.value.shuffle();
    _nums.refresh();
  }

  void onPinTap(String value) async {
    if (value == 'del') {
      if (pin.isNotEmpty && pin.length < 4) {
        _pin.value = pin.substring(0, pin.length - 1);
      }
      return;
    }
    _pin.value += value;
  }

  void clearPin() {
    _pin.value = '';
  }

  String get fingerprintTitle {
    switch (fingerprintProgressState.value) {
      case FingerprintProgressState.capturingImage:
        return '센서에서 지문 이미지를 가져오는 중입니다...';
      case FingerprintProgressState.matchingOnServer:
        return '서버에서 지문을 확인하는 중입니다...';
      case FingerprintProgressState.idle:
        return '';
    }
  }

  String get fingerprintSubtitle {
    switch (fingerprintProgressState.value) {
      case FingerprintProgressState.capturingImage:
        return '센서에서 손가락을 떼지 말아주세요.';
      case FingerprintProgressState.matchingOnServer:
        return '잠시만 기다려주세요.';
      case FingerprintProgressState.idle:
        return '';
    }
  }

  Future<void> loginWithPasscode() async {
    try {
      await authService.loginWithPasscode(passcode: pin);
      Get.offNamed(Routes.ONBOARDING);
    } on PasscodeNotFoundException catch (e) {
      DPAlertModal.open(e.message);
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
    }
  }

  Future<void> payFaceSign() async {
    if (_authCompleted) return;
    try {
      await faceSignService.getFaceSignOTP(
        transactionId: transactionId!,
        paymentPinAuthURL: paymentPinAuthURL!,
        pin: pin,
      );
      _authCompleted = true;
      await _abortScannerBestEffort();
      Get.offNamed(Routes.PAYMENT_PENDING, arguments: {
        'type': paymentType,
        'transactionId': transactionId,
        'productItems': productItems,
        'paymentMethodId': paymentMethodId,
        'otp': faceSignService.otp.value,
      });
    } on InvalidUserTokenException catch (e) {
      DPAlertModal.open(e.message);
    } on PaymentPinNotMatchException catch (e) {
      DPAlertModal.open(e.message);
    } on TryLimitExceededException catch (e) {
      DPAlertModal.open(e.message);
    } on NoTransactionIdFoundException catch (e) {
      DPAlertModal.open(e.message);
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
    }
  }

  Future<void> _startFingerprintFlow() async {
    if (transactionId == null) {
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
    _isFingerOn = _isFingerOn || scannerConnectionService.isFingerOn;
    await _messageSub?.cancel();
    _messageSub = client.messageStream.listen((NusInMessage message) {
      if (_authCompleted) return;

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
    if (_authCompleted ||
        _fingerprintLookupInProgress ||
        transactionId == null) {
      return;
    }

    _fingerprintLookupInProgress = true;
    _showFingerprintMatchingUi();
    try {
      final data = await fingerprintService.getUserWithFingerprint(
        image: frame.bytes,
        transactionId: transactionId!,
        width: frame.width,
        height: frame.height,
        bpp: frame.bpp,
      );

      if (_authCompleted) return;
      if (data.paymentOtp == null || data.paymentOtp!.isEmpty) {
        throw UnknownException(message: '지문 OTP를 가져오지 못했습니다.');
      }
      if (data.methods.isEmpty) {
        throw UnknownException(message: '선택 가능한 결제수단이 없습니다.');
      }

      _authCompleted = true;
      await _abortScannerBestEffort();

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
          'fallbackRoute': Routes.PIN,
          'fallbackArguments': {
            'pinPageType': PinPageType.facesign,
            'type': paymentType,
            'transactionId': transactionId,
            'productItems': productItems,
            'paymentPinAuthURL': paymentPinAuthURL,
            'paymentMethodId': paymentMethodId,
            'fingerOnAtEntry': false,
          },
        },
      );
    } on NoMatchedFingerprintUserException catch (e) {
      _clearFingerprintProgressUi();
      DPAlertModal.open(
        e.message.isNotEmpty ? e.message : '일치하는 지문 사용자를 찾지 못했습니다.',
      );
    } on NoTransactionIdFoundException catch (e) {
      _clearFingerprintProgressUi();
      DPAlertModal.open(e.message);
    } on UnknownException catch (e) {
      _clearFingerprintProgressUi();
      DPAlertModal.open(e.message);
    } finally {
      _fingerprintLookupInProgress = false;
    }
  }

  Future<void> _handleScannerError(NusErrorMessage message) async {
    if (_authCompleted) {
      return;
    }

    _captureRequestedForCurrentTouch = false;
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
      _fingerOffDebounceTimer?.cancel();
      if (!_fingerprintLookupInProgress) {
        _showFingerprintCapturingUi();
      }
      await _requestCaptureBestEffort();
      return;
    }

    _captureRequestedForCurrentTouch = false;
    _fingerOffDebounceTimer?.cancel();
    _fingerOffDebounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (!_isFingerOn && !_fingerprintLookupInProgress) {
        _clearFingerprintProgressUi();
      }
    });
  }

  Future<void> _requestCaptureBestEffort() async {
    if (_authCompleted ||
        !_scannerReady ||
        !_isFingerOn ||
        _captureRequestedForCurrentTouch) {
      return;
    }
    try {
      _captureRetryTimer?.cancel();
      await _scannerClient?.requestFingerprintCapture();
      _captureRequestedForCurrentTouch = true;
      _showFingerprintCapturingUi();
    } catch (_) {
      // Ignore scanner transient errors and keep pin auth available.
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
    _isFingerOn = false;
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
    if (_authCompleted || pinPageType != PinPageType.facesign) {
      return;
    }
    if (_fingerprintFlowRetryTimer?.isActive == true) {
      return;
    }
    _fingerprintFlowRetryTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_startFingerprintFlow());
    });
  }

  void _scheduleCaptureRetry() {
    if (_authCompleted || !_scannerReady || !_isFingerOn) {
      return;
    }
    if (_captureRetryTimer?.isActive == true) {
      return;
    }
    _captureRetryTimer = Timer(const Duration(milliseconds: 800), () async {
      await _requestCaptureBestEffort();
    });
  }

  void _showFingerprintCapturingUi() {
    fingerprintProgressState.value = FingerprintProgressState.capturingImage;
  }

  void _showFingerprintMatchingUi() {
    fingerprintProgressState.value = FingerprintProgressState.matchingOnServer;
  }

  void _clearFingerprintProgressUi() {
    fingerprintProgressState.value = FingerprintProgressState.idle;
  }
}
