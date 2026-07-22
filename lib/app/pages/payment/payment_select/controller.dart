import 'package:dimipay_kiosk/app/core/utils/card_logo.dart';
import 'package:dimipay_kiosk/app/pages/pin/controller.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/checkout/session.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/model.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:get/get.dart';

class PaymentSelectPageController extends GetxController {
  final CheckoutSession checkout = Get.find<CheckoutSession>();

  RxList<FingerprintPaymentMethod> get paymentMethods =>
      checkout.fingerprintMethods;
  Rxn<FingerprintPaymentMethod> get selectedPaymentMethod =>
      checkout.selectedFingerprintMethod;
  RxInt get selectedPaymentMethodIndex =>
      checkout.selectedFingerprintMethodIndex;

  FingerprintPaymentMethod? get currentSelectedPaymentMethod =>
      checkout.selectedFingerprintMethod.value;

  @override
  void onInit() {
    super.onInit();

    if (checkout.paymentType.value != PaymentType.fingerprint ||
        checkout.otp.value == null ||
        checkout.otp.value!.isEmpty ||
        checkout.fingerprintMethods.isEmpty) {
      DPAlertModal.open('결제수단 정보를 불러오지 못했습니다.');
    }
  }

  void selectPaymentMethodAt(int index) {
    checkout.selectFingerprintMethodAt(index);
  }

  void selectPaymentMethod(FingerprintPaymentMethod method) {
    checkout.selectFingerprintMethod(method);
  }

  void goBack() {
    final String? fallback = checkout.fallbackRoute;

    if (fallback == Routes.PIN) {
      checkout.restoreFaceSignAfterFingerprintCancel();
      Get.offNamed(
        Routes.PIN,
        arguments: {'pinPageType': PinPageType.facesign},
      );
      return;
    }

    if (fallback != null) {
      checkout.clearPaymentCredentials();
      Get.offNamed(fallback);
      return;
    }

    checkout.clearPaymentCredentials();
    final bool canPop = Get.key.currentState?.canPop() ?? false;
    if (canPop) {
      Get.back();
      return;
    }

    Get.offAllNamed(Routes.PRODUCT);
  }

  Future<void> submitPayment() async {
    if (checkout.paymentType.value != PaymentType.fingerprint) {
      DPAlertModal.open('아직 지원하지 않는 결제 방식입니다.');
      return;
    }

    if (checkout.transactionId.value == null ||
        checkout.transactionId.value!.isEmpty) {
      DPAlertModal.open('트랜잭션 ID가 없습니다.');
      return;
    }

    if (checkout.otp.value == null || checkout.otp.value!.isEmpty) {
      DPAlertModal.open('지문 OTP 정보가 없습니다.');
      return;
    }

    final FingerprintPaymentMethod? selected = currentSelectedPaymentMethod;
    if (selected == null) {
      DPAlertModal.open('결제 수단을 선택해주세요.');
      return;
    }

    checkout.paymentMethodId.value = selected.id;
    Get.toNamed(Routes.PAYMENT_PENDING);
  }

  String getLogoImagePath(String cardCode) => getCardLogoImagePath(cardCode);
}
