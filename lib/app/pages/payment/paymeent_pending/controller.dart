import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:dimipay_kiosk/app/services/transaction/model.dart';
import 'package:dimipay_kiosk/app/services/transaction/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:get/get.dart';

enum PaymentType { qr, faceSign, fingerprint }

class PaymentPendingPageController extends GetxController {
  TransactionService transactionService = TransactionService();
  FingerprintService fingerprintService = Get.find<FingerprintService>();

  final paymentType = PaymentType.qr.obs;
  final transactionId = RxString('');
  final productItems = RxList<ProductItem>([]);
  final dpToken = RxString('');

  final paymentMethodId = RxString('');
  final otp = RxString('');

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args != null && args is Map<String, dynamic>) {
      paymentType.value = args['type'] ?? PaymentType.qr;
      transactionId.value = args['transactionId'] ?? '';
      productItems.value = args['productItems'];
      dpToken.value = args['dpToken'] ?? '';
      paymentMethodId.value = args['paymentMethodId'] ?? '';
      otp.value = args['otp'] ?? '';
    }

    // 10초 데드라인은 IdlePolicies.byRoute 의 Routes.PAYMENT_PENDING 이 담당한다.

    if (paymentType.value == PaymentType.qr) {
      startQRPayment();
    } else if (paymentType.value == PaymentType.faceSign) {
      startFaceSignPayment();
    } else if (paymentType.value == PaymentType.fingerprint) {
      startFingerprintPayment();
    }
  }

  /// 데드라인이 이미 온보딩으로 보내버린 뒤 도착한 늦은 HTTP 응답이
  /// 폐기된 컨트롤러에서 결과 화면으로 내비게이션하는 것을 막는다.
  bool get _isStillOnPendingRoute =>
      !isClosed && Get.currentRoute == Routes.PAYMENT_PENDING;

  void _finishSuccess() {
    if (!_isStillOnPendingRoute) return;
    Get.offAndToNamed(Routes.PAYMENT_SUCCESS);
  }

  void _finishFailure(String message) {
    if (!_isStillOnPendingRoute) return;
    DPAlertModal.open(message);
    Get.offAndToNamed(Routes.PAYMENT_FAILED);
  }

  List<Map<String, dynamic>> _formatProductList() {
    return productItems
        .map((product) => {"id": product.id, "amount": product.amount})
        .toList();
  }

  Future<void> startQRPayment() async {
    try {
      TransactionResult result = await transactionService.payQR(
          transactionId: transactionId.value,
          dpToken: dpToken.value,
          formattedProductList: _formatProductList());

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
          transactionId: transactionId.value,
          otp: otp.value,
          paymentMethodId: paymentMethodId.value,
          formattedProductList: _formatProductList());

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
        transactionId: transactionId.value,
        paymentOtp: otp.value,
        paymentMethodId: paymentMethodId.value,
        formattedProductList: _formatProductList(),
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
