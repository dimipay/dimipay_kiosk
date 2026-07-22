import 'package:dimipay_kiosk/app/services/face_sign/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/model.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:get/get.dart';

enum PaymentType { qr, faceSign, fingerprint }

/// 결제 세션 단위 상태. 페이지 간 Get.arguments 가방 대신 단일 진실 원천.
class CheckoutSession extends GetxService {
  final RxList<ProductItem> productItems = <ProductItem>[].obs;
  final RxnString transactionId = RxnString();
  final Rxn<PaymentType> paymentType = Rxn<PaymentType>();
  final RxnString dpToken = RxnString();
  final RxnString otp = RxnString();
  final RxnString paymentMethodId = RxnString();
  final RxnString facePaymentMethodId = RxnString();
  final RxnString paymentPinAuthURL = RxnString();
  final RxList<FingerprintPaymentMethod> fingerprintMethods =
      <FingerprintPaymentMethod>[].obs;
  final Rxn<FingerprintPaymentMethod> selectedFingerprintMethod =
      Rxn<FingerprintPaymentMethod>();
  final RxInt selectedFingerprintMethodIndex = (-1).obs;

  String? fallbackRoute;
  bool fingerOnAtEntry = false;
  bool _open = false;

  bool get isOpen => _open;

  bool get canPay =>
      transactionId.value != null &&
      transactionId.value!.isNotEmpty &&
      productItems.isNotEmpty;

  List<Map<String, dynamic>> get formattedProductList => productItems
      .map((product) => {'id': product.id, 'amount': product.amount})
      .toList();

  void begin({Product? firstProduct}) {
    clear();
    _open = true;
    if (firstProduct != null) {
      addOrUpdateProductItem(firstProduct);
    }
  }

  void clear() {
    _open = false;
    productItems.clear();
    transactionId.value = null;
    clearPaymentCredentials();
  }

  void clearPaymentCredentials() {
    paymentType.value = null;
    dpToken.value = null;
    otp.value = null;
    paymentMethodId.value = null;
    facePaymentMethodId.value = null;
    paymentPinAuthURL.value = null;
    fingerprintMethods.clear();
    selectedFingerprintMethod.value = null;
    selectedFingerprintMethodIndex.value = -1;
    fallbackRoute = null;
    fingerOnAtEntry = false;
    _resetServiceOtps();
  }

  /// 지문 선택 화면에서 PIN(얼굴) 경로로 되돌릴 때 지문 자격증명만 제거한다.
  void restoreFaceSignAfterFingerprintCancel() {
    otp.value = null;
    fingerprintMethods.clear();
    selectedFingerprintMethod.value = null;
    selectedFingerprintMethodIndex.value = -1;
    fallbackRoute = null;
    fingerOnAtEntry = false;
    paymentType.value = PaymentType.faceSign;
    paymentMethodId.value = facePaymentMethodId.value;
    if (Get.isRegistered<FingerprintService>()) {
      Get.find<FingerprintService>().resetPaymentOtp();
    }
  }

  void _resetServiceOtps() {
    if (Get.isRegistered<FaceSignService>()) {
      Get.find<FaceSignService>().resetOTP();
    }
    if (Get.isRegistered<FingerprintService>()) {
      Get.find<FingerprintService>().resetPaymentOtp();
    }
  }

  void setTransactionId(String? id) {
    transactionId.value = id;
  }

  void setDpToken(String token) {
    dpToken.value = token;
  }

  void prepareQrPayment() {
    paymentType.value = PaymentType.qr;
    otp.value = null;
    paymentMethodId.value = null;
    fingerprintMethods.clear();
    selectedFingerprintMethod.value = null;
    selectedFingerprintMethodIndex.value = -1;
    fallbackRoute = null;
  }

  void prepareFaceSignPayment({
    required String methodId,
    String? faceOtp,
    String? pinAuthURL,
  }) {
    paymentType.value = PaymentType.faceSign;
    paymentMethodId.value = methodId;
    facePaymentMethodId.value = methodId;
    otp.value = faceOtp;
    paymentPinAuthURL.value = pinAuthURL;
    dpToken.value = null;
    fingerprintMethods.clear();
    selectedFingerprintMethod.value = null;
    selectedFingerprintMethodIndex.value = -1;
    fallbackRoute = null;
  }

  void prepareFingerprintPayment({
    required String paymentOtp,
    required List<FingerprintPaymentMethod> methods,
    required String initialMethodId,
    required String fallback,
  }) {
    paymentType.value = PaymentType.fingerprint;
    otp.value = paymentOtp;
    fingerprintMethods.assignAll(methods);
    paymentMethodId.value = initialMethodId;
    fallbackRoute = fallback;
    dpToken.value = null;

    final int initialIndex = methods.indexWhere((m) => m.id == initialMethodId);
    if (initialIndex != -1) {
      selectFingerprintMethodAt(initialIndex);
    } else if (methods.isNotEmpty) {
      selectFingerprintMethodAt(0);
    } else {
      selectedFingerprintMethod.value = null;
      selectedFingerprintMethodIndex.value = -1;
    }
  }

  void selectFingerprintMethodAt(int index) {
    if (index < 0 || index >= fingerprintMethods.length) {
      selectedFingerprintMethodIndex.value = -1;
      selectedFingerprintMethod.value = null;
      paymentMethodId.value = null;
      return;
    }
    selectedFingerprintMethodIndex.value = index;
    selectedFingerprintMethod.value = fingerprintMethods[index];
    paymentMethodId.value = fingerprintMethods[index].id;
  }

  void selectFingerprintMethod(FingerprintPaymentMethod method) {
    final int index = fingerprintMethods.indexWhere(
      (item) =>
          identical(item, method) ||
          (item.id == method.id &&
              item.sequence == method.sequence &&
              item.preview == method.preview),
    );
    if (index != -1) {
      selectFingerprintMethodAt(index);
    } else {
      selectedFingerprintMethodIndex.value = -1;
      selectedFingerprintMethod.value = method;
      paymentMethodId.value = method.id;
    }
  }

  void addOrUpdateProductItem(Product product) {
    final int index = productItems.indexWhere((item) => item.id == product.id);
    if (index != -1) {
      productItems[index] = ProductItem(
        id: product.id,
        name: product.name,
        price: product.price,
        amount: productItems[index].amount + 1,
      );
    } else {
      productItems.add(ProductItem(
        id: product.id,
        name: product.name,
        price: product.price,
        amount: 1,
      ));
    }
  }

  void decreaseProductItemAmount(String id) {
    final int index = productItems.indexWhere((item) => item.id == id);
    if (index == -1) return;

    if (productItems[index].amount > 1) {
      productItems[index] = ProductItem(
        id: productItems[index].id,
        name: productItems[index].name,
        price: productItems[index].price,
        amount: productItems[index].amount - 1,
      );
    } else {
      productItems.removeAt(index);
    }
  }

  void increaseProductItemAmount(String id) {
    final int index = productItems.indexWhere((item) => item.id == id);
    if (index == -1) return;

    productItems[index] = ProductItem(
      id: productItems[index].id,
      name: productItems[index].name,
      price: productItems[index].price,
      amount: productItems[index].amount + 1,
    );
  }

  void clearProductItems() {
    productItems.clear();
  }
}
