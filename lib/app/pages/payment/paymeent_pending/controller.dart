import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/checkout/session.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/transaction/model.dart';
import 'package:dimipay_kiosk/app/services/transaction/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:get/get.dart';

class PaymentPendingPageController extends GetxController {
  final CheckoutSession checkout = Get.find<CheckoutSession>();
  TransactionService transactionService = Get.find<TransactionService>();
  FingerprintService fingerprintService = Get.find<FingerprintService>();

  @override
  void onInit() {
    super.onInit();

    // 10초 데드라인은 IdlePolicies.byRoute 의 Routes.PAYMENT_PENDING 이 담당한다.
    switch (checkout.paymentType.value) {
      case PaymentType.qr:
        startQRPayment();
      case PaymentType.faceSign:
        startFaceSignPayment();
      case PaymentType.fingerprint:
        startFingerprintPayment();
      case null:
        _finishFailure('결제 정보가 없습니다.');
    }
  }

  /// 데드라인이 이미 온보딩으로 보내버린 뒤 도착한 늦은 HTTP 응답이
  /// 폐기된 컨트롤러에서 결과 화면으로 내비게이션하는 것을 막는다.
  bool get _isStillOnPendingRoute =>
      !isClosed && Get.currentRoute == Routes.PAYMENT_PENDING;

  void _finishSuccess() {
    if (!_isStillOnPendingRoute) return;
    checkout.clear();
    Get.offAndToNamed(Routes.PAYMENT_SUCCESS);
  }

  void _finishFailure(String message) {
    if (!_isStillOnPendingRoute) return;
    DPAlertModal.open(message);
    Get.offAndToNamed(Routes.PAYMENT_FAILED);
  }

  Future<void> startQRPayment() async {
    try {
      TransactionResult result = await transactionService.payQR(
        transactionId: checkout.transactionId.value ?? '',
        dpToken: checkout.dpToken.value ?? '',
        formattedProductList: checkout.formattedProductList,
      );

      if (result.status == 'CONFIRMED') {
        _finishSuccess();
      } else {
        _finishFailure(result.message);
      }
    } on NoTransactionIdFoundException catch (e) {
      _finishFailure(e.message);
    } on ForbiddenUserException catch (e) {
      _finishFailure(e.message);
    } on WrongPayTokenException catch (e) {
      _finishFailure(e.message);
    } on UnknownProductException catch (e) {
      _finishFailure(e.message);
    } on FailedToCancelTransactionException catch (e) {
      _finishFailure(e.message);
    } on UnknownException catch (e) {
      _finishFailure(e.message);
    }
  }

  Future<void> startFaceSignPayment() async {
    try {
      TransactionResult result = await transactionService.payFaceSign(
        transactionId: checkout.transactionId.value ?? '',
        otp: checkout.otp.value ?? '',
        paymentMethodId: checkout.paymentMethodId.value ?? '',
        formattedProductList: checkout.formattedProductList,
      );

      if (result.status == 'CONFIRMED') {
        _finishSuccess();
      } else {
        _finishFailure(result.message);
      }
    } on NoTransactionIdFoundException catch (e) {
      _finishFailure(e.message);
    } on InvalidOTPException catch (e) {
      _finishFailure(e.message);
    } on ForbiddenUserException catch (e) {
      _finishFailure(e.message);
    } on UnknownProductException catch (e) {
      _finishFailure(e.message);
    } on FailedToCancelTransactionException catch (e) {
      _finishFailure(e.message);
    } on UnknownException catch (e) {
      _finishFailure(e.message);
    }
  }

  Future<void> startFingerprintPayment() async {
    try {
      TransactionResult result =
          await fingerprintService.approveFingerprintPayment(
        transactionId: checkout.transactionId.value ?? '',
        paymentOtp: checkout.otp.value ?? '',
        paymentMethodId: checkout.paymentMethodId.value ?? '',
        formattedProductList: checkout.formattedProductList,
      );

      if (result.status == 'CONFIRMED') {
        _finishSuccess();
      } else {
        _finishFailure(result.message);
      }
    } on NoTransactionIdFoundException catch (e) {
      _finishFailure(e.message);
    } on InvalidFingerprintOtpException catch (e) {
      _finishFailure(e.message);
    } on ForbiddenUserException catch (e) {
      _finishFailure(e.message);
    } on DisabledProductException catch (e) {
      _finishFailure(e.message);
    } on FailedToCancelTransactionException catch (e) {
      _finishFailure(e.message);
    } on UnknownException catch (e) {
      _finishFailure(e.message);
    }
  }
}
