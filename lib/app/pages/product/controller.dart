import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/controller.dart';
import 'package:dimipay_kiosk/app/pages/pin/controller.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/face_sign/model.dart';
import 'package:dimipay_kiosk/app/services/face_sign/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/scanner.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:dimipay_kiosk/app/services/kiosk/service.dart';
import 'package:dimipay_kiosk/app/services/timer/service.dart';
import 'package:dimipay_kiosk/app/services/transaction/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;

enum FaceDetectionStatus { searching, detected, failed }

class ProductPageController extends GetxController {
  final Product? firstProduct = Get.arguments;
  KioskService kioskService = Get.find<KioskService>();
  TransactionService transactionService = Get.find<TransactionService>();
  FaceSignService faceSignService = Get.find<FaceSignService>();
  FingerprintScannerConnectionService fingerprintScannerConnectionService =
      Get.find<FingerprintScannerConnectionService>();
  TimerService timerService = Get.find<TimerService>();

  final RxList<ProductItem> productItems = <ProductItem>[].obs;
  final Rx<String?> transactionId = Rx<String?>(null);
  late String dpToken;
  User? user;

  final Rx<FaceDetectionStatus> faceDetectionStatus =
      Rx<FaceDetectionStatus>(FaceDetectionStatus.searching);

  late CameraController _cameraController;
  bool _isCameraInitialized = false;
  int _faceDetectionRunId = 0;

  late Rx<Method?> selectedPaymentMethod = Rx<Method?>(null);
  StreamSubscription<NusStateMessage>? _fingerprintStateSub;
  NusClient? _fingerprintStateClient;
  Worker? _fingerprintConnectionWorker;
  bool _isFingerOn = false;
  bool _fingerprintNavigationInProgress = false;

  RxBool get isPaymentMethodSelectable =>
      (faceDetectionStatus.value == FaceDetectionStatus.detected &&
              user != null)
          .obs;

  @override
  void onInit() async {
    super.onInit();
    unawaited(_bindFingerprintStateStream());
    _fingerprintConnectionWorker = ever<FingerprintScannerConnectionStatus>(
      fingerprintScannerConnectionService.connectionStatus,
      (_) => unawaited(_bindFingerprintStateStream()),
    );
    await _initializeCamera();
    if (firstProduct != null) {
      addOrUpdateProductItem(firstProduct!);
    }
    await generateTransactionId();
    if (_isFingerOn) {
      unawaited(_navigateToFingerprintPaymentIfPossible());
    }
    timerService.startTimer();
    unawaited(doFaceSignAction());
  }

  @override
  void onClose() {
    _fingerprintConnectionWorker?.dispose();
    unawaited(_fingerprintStateSub?.cancel());
    _faceDetectionRunId++;
    timerService.stopTimer();
    _cameraController.dispose();
    faceSignService.resetOTP();
    super.onClose();
  }

  Future<void> _bindFingerprintStateStream() async {
    final NusClient? client = fingerprintScannerConnectionService.client;
    if (identical(client, _fingerprintStateClient) &&
        _fingerprintStateSub != null) {
      return;
    }

    await _fingerprintStateSub?.cancel();
    _fingerprintStateSub = null;
    _fingerprintStateClient = client;

    if (client == null) {
      _isFingerOn = false;
      return;
    }

    _fingerprintStateSub = client.stateStream.listen((NusStateMessage message) {
      if (message case final NusFingerTouchStateMessage touchState) {
        unawaited(_handleFingerprintTouchState(touchState.isFingerOn));
      }
    });
  }

  Future<void> _handleFingerprintTouchState(bool isFingerOn) async {
    if (_isFingerOn == isFingerOn) {
      return;
    }

    _isFingerOn = isFingerOn;
    if (!isFingerOn) {
      return;
    }

    await _navigateToFingerprintPaymentIfPossible();
  }

  Future<void> _navigateToFingerprintPaymentIfPossible() async {
    _isFingerOn = _isFingerOn || fingerprintScannerConnectionService.isFingerOn;

    if (_fingerprintNavigationInProgress ||
        Get.currentRoute != Routes.PRODUCT ||
        transactionId.value == null ||
        productItems.isEmpty ||
        !_isFingerOn) {
      return;
    }

    _fingerprintNavigationInProgress = true;
    timerService.stopTimer();

    try {
      await _suspendProductCaptureForFingerprintPayment();
      await Get.toNamed(
        Routes.PAYMENT,
        arguments: {
          'transactionId': transactionId.value,
          'productItems': productItems,
          'fingerOnAtEntry': true,
        },
      );
    } finally {
      _fingerprintNavigationInProgress = false;
      if (Get.currentRoute == Routes.PRODUCT) {
        timerService.startTimer();
        _fingerprintConnectionWorker ??=
            ever<FingerprintScannerConnectionStatus>(
          fingerprintScannerConnectionService.connectionStatus,
          (_) => unawaited(_bindFingerprintStateStream()),
        );
        unawaited(_bindFingerprintStateStream());
      }
    }
  }

  Future<void> _suspendProductCaptureForFingerprintPayment() async {
    stopFaceDetection();
    _fingerprintConnectionWorker?.dispose();
    _fingerprintConnectionWorker = null;
    await _fingerprintStateSub?.cancel();
    _fingerprintStateSub = null;
    _fingerprintStateClient = null;

    if (_isCameraInitialized && _cameraController.value.isStreamingImages) {
      try {
        await _cameraController.stopImageStream();
      } on CameraException catch (e) {
        debugPrint('Failed to stop product camera stream: $e');
      }
    }
  }

  Future<void> _initializeCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw CameraException(
          'No cameras found', 'No cameras available on this device');
    }

    final CameraDescription selectedCamera = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    _cameraController = CameraController(
      selectedCamera,
      ResolutionPreset.medium,
      enableAudio: false,
    );

    try {
      await _cameraController.initialize();
      await _cameraController.setFlashMode(FlashMode.off);
      await _cameraController.setFocusMode(FocusMode.auto);
      await _cameraController.setExposureMode(ExposureMode.auto);
      _isCameraInitialized = true;
    } on CameraException catch (e) {
      debugPrint('Error initializing camera: $e');
      _isCameraInitialized = false;
    }
  }

  Future<Uint8List> captureImage() async {
    if (!_isCameraInitialized) {
      throw CameraException('Camera not initialized',
          'Please initialize the camera before capturing an image');
    }

    // Give AF/AE a brief moment before capture to improve sharpness.
    await _cameraController.setFocusMode(FocusMode.auto);
    await _cameraController.setExposureMode(ExposureMode.auto);
    await Future<void>.delayed(const Duration(milliseconds: 250));

    if (_cameraController.value.isStreamingImages) {
      await _cameraController.stopImageStream();
    }

    final Completer<Uint8List> completer = Completer<Uint8List>();
    int receivedFrameCount = 0;
    bool captureStarted = false;

    await _cameraController.startImageStream((CameraImage cameraImage) {
      if (captureStarted || completer.isCompleted) {
        return;
      }

      // Skip a couple of initial frames so auto focus/exposure can settle.
      receivedFrameCount++;
      if (receivedFrameCount < 3) {
        return;
      }
      captureStarted = true;

      () async {
        try {
          final Uint8List convertedImage = _cameraImageToJpeg(cameraImage);
          completer.complete(convertedImage);
        } catch (e) {
          completer.completeError(
            CameraException(
              'ImageCaptureFailed',
              'Failed to capture image from stream: $e',
            ),
          );
        } finally {
          if (_cameraController.value.isStreamingImages) {
            await _cameraController.stopImageStream();
          }
        }
      }();
    });

    return completer.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () async {
        if (_cameraController.value.isStreamingImages) {
          await _cameraController.stopImageStream();
        }
        throw CameraException(
          'ImageCaptureTimeout',
          'Timed out while waiting for streamed frame',
        );
      },
    );
  }

  Uint8List _cameraImageToJpeg(CameraImage cameraImage) {
    final ImageFormatGroup format = cameraImage.format.group;

    img.Image image;
    if (format == ImageFormatGroup.yuv420) {
      image = _convertYuv420ToImage(cameraImage);
      // Previous pipeline rotated Android stream frames by 90 degrees.
      image = img.copyRotate(image, angle: 90);
    } else if (format == ImageFormatGroup.bgra8888) {
      image = _convertBgra8888ToImage(cameraImage);
    } else {
      throw CameraException(
        'UnsupportedImageFormat',
        'Unsupported camera image format: $format',
      );
    }

    if (image.width > 960) {
      image = img.copyResize(image, width: 960);
    }

    return Uint8List.fromList(img.encodeJpg(image, quality: 85));
  }

  img.Image _convertBgra8888ToImage(CameraImage cameraImage) {
    final int width = cameraImage.width;
    final int height = cameraImage.height;
    final Plane plane = cameraImage.planes.first;
    final Uint8List bytes = plane.bytes;
    final int bytesPerRow = plane.bytesPerRow;

    final img.Image out = img.Image(width: width, height: height);
    for (int y = 0; y < height; y++) {
      final int rowOffset = y * bytesPerRow;
      for (int x = 0; x < width; x++) {
        final int i = rowOffset + (x * 4);
        if (i + 3 >= bytes.length) continue;
        final int b = bytes[i];
        final int g = bytes[i + 1];
        final int r = bytes[i + 2];
        out.setPixelRgba(x, y, r, g, b, 255);
      }
    }
    return out;
  }

  img.Image _convertYuv420ToImage(CameraImage cameraImage) {
    final int width = cameraImage.width;
    final int height = cameraImage.height;

    final Plane yPlane = cameraImage.planes[0];
    final Plane uPlane = cameraImage.planes[1];
    final Plane vPlane = cameraImage.planes[2];

    final Uint8List yBytes = yPlane.bytes;
    final Uint8List uBytes = uPlane.bytes;
    final Uint8List vBytes = vPlane.bytes;

    final int yRowStride = yPlane.bytesPerRow;
    final int uRowStride = uPlane.bytesPerRow;
    final int vRowStride = vPlane.bytesPerRow;
    final int uPixelStride = uPlane.bytesPerPixel ?? 1;
    final int vPixelStride = vPlane.bytesPerPixel ?? 1;

    final img.Image out = img.Image(width: width, height: height);

    for (int y = 0; y < height; y++) {
      final int yRowOffset = y * yRowStride;
      final int uvRow = y >> 1;
      final int uRowOffset = uvRow * uRowStride;
      final int vRowOffset = uvRow * vRowStride;

      for (int x = 0; x < width; x++) {
        final int yIndex = yRowOffset + x;
        if (yIndex >= yBytes.length) continue;

        final int uvCol = x >> 1;
        final int uIndex = uRowOffset + (uvCol * uPixelStride);
        final int vIndex = vRowOffset + (uvCol * vPixelStride);
        if (uIndex >= uBytes.length || vIndex >= vBytes.length) continue;

        final int yValue = yBytes[yIndex];
        final int uValue = uBytes[uIndex];
        final int vValue = vBytes[vIndex];

        final int c = yValue - 16;
        final int d = uValue - 128;
        final int e = vValue - 128;

        int r = (298 * c + 409 * e + 128) >> 8;
        int g = (298 * c - 100 * d - 208 * e + 128) >> 8;
        int b = (298 * c + 516 * d + 128) >> 8;

        if (r < 0) r = 0;
        if (g < 0) g = 0;
        if (b < 0) b = 0;
        if (r > 255) r = 255;
        if (g > 255) g = 255;
        if (b > 255) b = 255;

        out.setPixelRgba(x, y, r, g, b, 255);
      }
    }

    return out;
  }

  void stopFaceDetection() {
    _faceDetectionRunId++;
    if (faceDetectionStatus.value == FaceDetectionStatus.searching) {
      faceDetectionStatus.value = FaceDetectionStatus.failed;
    }
  }

  Future<void> doFaceSignAction() async {
    final int runId = ++_faceDetectionRunId;
    int attempts = 0;
    const int maxAttempts = 5;
    faceSignService.resetOTP();
    while (_isCurrentFaceDetectionRun(runId) && attempts < maxAttempts) {
      try {
        final String? currentTransactionId = transactionId.value;
        if (currentTransactionId == null) {
          faceDetectionStatus.value = FaceDetectionStatus.failed;
          return;
        }

        Uint8List image = await captureImage();
        if (!_isCurrentFaceDetectionRun(runId)) {
          return;
        }
        User detectedUser = await faceSignService.getUserWithFaceSign(
          image: image,
          transactionId: currentTransactionId,
        );
        if (!_isCurrentFaceDetectionRun(runId)) {
          return;
        }
        faceDetectionStatus.value = FaceDetectionStatus.detected;
        user = detectedUser;
        debugPrint(user?.toJson().toString());
        if (user!.paymentMethods.methods.isEmpty) {
          DPAlertModal.open('등록된 결제수단이 없습니다.');
          return;
        }

        if (user!.paymentMethods.mainPaymentMethodId != null) {
          try {
            selectedPaymentMethod.value =
                user!.paymentMethods.methods.firstWhere(
              (method) => method.id == user!.paymentMethods.mainPaymentMethodId,
            );
          } catch (e) {
            selectedPaymentMethod.value = user!.paymentMethods.methods.first;
          }
        } else {
          selectedPaymentMethod.value = user!.paymentMethods.methods.first;
        }
        return;
      } on NoMatchedUserException {
        attempts++;
        if (!_isCurrentFaceDetectionRun(runId)) {
          return;
        }
        if (attempts >= maxAttempts) {
          faceDetectionStatus.value = FaceDetectionStatus.failed;
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      } on NoTransactionIdFoundException catch (e) {
        if (!_isCurrentFaceDetectionRun(runId)) {
          return;
        }
        DPAlertModal.open(e.message);
        break;
      } on UnknownException catch (e) {
        if (!_isCurrentFaceDetectionRun(runId)) {
          return;
        }
        DPAlertModal.open(e.message);
        break;
      } on CameraException catch (e) {
        if (!_isCurrentFaceDetectionRun(runId)) {
          return;
        }
        debugPrint('Face sign camera capture failed: $e');
        faceDetectionStatus.value = FaceDetectionStatus.failed;
        break;
      }
    }
  }

  bool _isCurrentFaceDetectionRun(int runId) {
    return !isClosed &&
        runId == _faceDetectionRunId &&
        faceDetectionStatus.value == FaceDetectionStatus.searching;
  }

  void faceSignPayment() {
    if (transactionId.value == null) {
      DPAlertModal.open('트랜잭션 ID가 생성되지 않았습니다. 다시 시도해 주세요.');
      return;
    }

    if (faceDetectionStatus.value == FaceDetectionStatus.searching) {
      stopFaceDetection();
      DPAlertModal.open('얼굴 인식이 완료되지 않았습니다. 다시 시도해 주세요.');
      return;
    }

    if (user?.paymentMethods.methods.isEmpty ?? true) {
      DPAlertModal.open('등록된 결제수단이 없습니다.');
      return;
    }

    timerService.stopTimer();

    if (faceSignService.otp.value != null) {
      Get.toNamed(Routes.PAYMENT_PENDING, arguments: {
        'type': PaymentType.faceSign,
        'transactionId': transactionId.value,
        'productItems': productItems,
        'paymentMethodId': selectedPaymentMethod.value!.id,
        'otp': faceSignService.otp.value,
      });
    } else {
      Get.toNamed(Routes.PIN, arguments: {
        'pinPageType': PinPageType.facesign,
        'type': PaymentType.faceSign,
        'transactionId': transactionId.value,
        'productItems': productItems,
        'paymentPinAuthURL': user!.paymentMethods.paymentPinAuthURL,
        'paymentMethodId': selectedPaymentMethod.value!.id,
        'fingerOnAtEntry': _isFingerOn,
      });
    }
  }

  Future<void> restartFaceDetection() async {
    timerService.resetTimer();
    faceDetectionStatus.value = FaceDetectionStatus.searching;
    user = null;
    selectedPaymentMethod.value = null;
    await doFaceSignAction();
  }

  Future<void> generateTransactionId() async {
    try {
      transactionId.value = await transactionService.generateTransactionId();
      unawaited(_navigateToFingerprintPaymentIfPossible());
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
    }
  }

  void deleteTransactionId({required String transactionId}) async {
    try {
      this.transactionId.value = null;
    } on DeletingTransactionIfNotFoundException catch (e) {
      debugPrint('DeletingTransactionIfNotFoundException: ${e.message}');
      return;
    } on NoTransactionIdFoundException catch (e) {
      DPAlertModal.open(e.message);
      return;
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
    }
  }

  void setDPToken({required String barcode}) {
    if (transactionId.value == null) {
      DPAlertModal.open('트랜잭션 ID가 생성되지 않았습니다. 다시 시도해 주세요.');
      return;
    }

    dpToken = barcode;
    stopFaceDetection();
    payQR();
  }

  void payQR() {
    if (transactionId.value == null) {
      DPAlertModal.open('트랜잭션 ID가 생성되지 않았습니다. 다시 시도해 주세요.');
      return;
    }

    stopFaceDetection();
    timerService.stopTimer();
    Get.toNamed(Routes.PAYMENT_PENDING, arguments: {
      'type': PaymentType.qr,
      'transactionId': transactionId.value,
      'productItems': productItems,
      'dpToken': dpToken,
    });
  }

  void qrPayment() {
    if (transactionId.value == null) {
      DPAlertModal.open('트랜잭션 ID가 생성되지 않았습니다. 다시 시도해 주세요.');
      return;
    }
    stopFaceDetection();
    timerService.stopTimer();
    Get.toNamed(
      Routes.PAYMENT,
      arguments: {
        'transactionId': transactionId.value,
        'productItems': productItems,
      },
    );
  }

  Future<Product?> getProduct({required String barcode}) async {
    timerService.resetTimer();
    try {
      Product data = await kioskService.getProduct(barcode: barcode);
      addOrUpdateProductItem(data);
      return data;
    } on ProductNotFoundException catch (e) {
      DPAlertModal.open(e.message);
    } on DisabledProductException catch (e) {
      DPAlertModal.open(e.message);
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
    }
    return null;
  }

  void addOrUpdateProductItem(Product product) {
    int index = productItems.indexWhere((item) => item.id == product.id);
    if (index != -1) {
      ProductItem updatedItem = ProductItem(
        id: product.id,
        name: product.name,
        price: product.price,
        amount: productItems[index].amount + 1,
      );
      productItems[index] = updatedItem;
    } else {
      productItems.add(ProductItem(
        id: product.id,
        name: product.name,
        price: product.price,
        amount: 1,
      ));
    }
    timerService.resetTimer();
    unawaited(_navigateToFingerprintPaymentIfPossible());
  }

  void checkAndNavigateBack() {
    if (productItems.isEmpty) {
      if (transactionId.value != null) {
        deleteTransactionId(transactionId: transactionId.value!);
      }
      Get.offAllNamed(Routes.ONBOARDING);
    }
  }

  void decreaseProductItemAmount(String id) {
    int index = productItems.indexWhere((item) => item.id == id);
    if (index != -1) {
      if (productItems[index].amount > 1) {
        ProductItem updatedItem = ProductItem(
          id: productItems[index].id,
          name: productItems[index].name,
          price: productItems[index].price,
          amount: productItems[index].amount - 1,
        );
        productItems[index] = updatedItem;
      } else {
        productItems.removeAt(index);
      }
      checkAndNavigateBack();
    }
    timerService.resetTimer();
  }

  void increaseProductItemAmount(String id) {
    int index = productItems.indexWhere((item) => item.id == id);
    if (index != -1) {
      ProductItem updatedItem = ProductItem(
        id: productItems[index].id,
        name: productItems[index].name,
        price: productItems[index].price,
        amount: productItems[index].amount + 1,
      );
      productItems[index] = updatedItem;
      checkAndNavigateBack();
    }
    timerService.resetTimer();
  }

  void clearProductItems() {
    productItems.clear();
    checkAndNavigateBack();
    timerService.resetTimer();
  }

  void updateSelectedPaymentMethod(Method newMethod) {
    selectedPaymentMethod.value = newMethod;
    timerService.resetTimer();
  }

  String getLogoImagePath(String cardCode) {
    const url = 'assets/images/cards/';
    final companyCodeToImagePath = {
      'BC': 'BC.svg',
      'Kb': 'Kb.svg',
      'Hana': 'Hana.svg',
      'Samsung': 'Samsung.svg',
      'Shinhan': 'Shinhan.svg',
      'Hyundai': 'Hyundai.svg',
      'Lotte': 'Lotte.svg',
      'Citi': 'Citi.svg',
      'NH': 'NH.svg',
      'Suhyup': 'Suhyup.svg',
      'NACUFOK': 'Shinhyup.svg',
      'Woori': 'Woori.svg',
      'KJB': 'KJB.svg',
      'VISA': 'VISA.svg',
      'Mastercard': 'Mastercard.svg',
      'Post': 'Post.svg',
      'MG': 'MG.svg',
      'KDB': 'KDB.svg',
      'Kakaobank': 'Kakaobank.svg',
      'Kbank': 'Kbank.svg',
      'AMEX': 'AMEX.svg',
      'Unionpay': 'Unionpay.svg',
      'Tossbank': 'Tossbank.svg',
      'Naverpay': 'Naverpay.svg',
    };
    return url + (companyCodeToImagePath[cardCode] ?? 'Unknown.svg');
  }
}
