import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/controller.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/model.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:dimipay_kiosk/app/services/timer/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:get/get.dart';

class PaymentSelectPageController extends GetxController {
  final TimerService timerService = Get.find<TimerService>();

  final Rx<PaymentType> paymentType = PaymentType.fingerprint.obs;
  final RxString transactionId = ''.obs;
  final RxList<ProductItem> productItems = <ProductItem>[].obs;
  final RxString otp = ''.obs;
  final RxList<FingerprintPaymentMethod> paymentMethods =
      <FingerprintPaymentMethod>[].obs;
  final Rx<FingerprintPaymentMethod?> selectedPaymentMethod =
      Rx<FingerprintPaymentMethod?>(null);
  final RxInt selectedPaymentMethodIndex = (-1).obs;
  String? fallbackRoute;
  Map<String, dynamic>? fallbackArguments;

  @override
  void onInit() {
    super.onInit();
    timerService.stopTimer();

    final dynamic args = Get.arguments;
    if (args is! Map<String, dynamic>) {
      DPAlertModal.open('결제수단 정보를 불러오지 못했습니다.');
      return;
    }

    paymentType.value = args['type'] ?? PaymentType.fingerprint;
    transactionId.value = args['transactionId'] ?? '';
    otp.value = args['otp'] ?? '';
    final dynamic rawFallbackRoute = args['fallbackRoute'];
    if (rawFallbackRoute is String && rawFallbackRoute.isNotEmpty) {
      fallbackRoute = rawFallbackRoute;
    }
    final dynamic rawFallbackArguments = args['fallbackArguments'];
    if (rawFallbackArguments is Map) {
      fallbackArguments = Map<String, dynamic>.from(rawFallbackArguments);
    }

    final dynamic rawProductItems = args['productItems'];
    if (rawProductItems is List<ProductItem>) {
      productItems.assignAll(rawProductItems);
    } else if (rawProductItems is List) {
      productItems.assignAll(
        rawProductItems
            .whereType<Map>()
            .map((e) => ProductItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
    }

    final dynamic rawPaymentMethods =
        args['paymentMethods'] ?? args['payment_method'];
    paymentMethods.assignAll(_parsePaymentMethods(rawPaymentMethods));

    final String? initialPaymentMethodId = args['paymentMethodId']?.toString();
    if (initialPaymentMethodId != null && initialPaymentMethodId.isNotEmpty) {
      final int initialIndex = paymentMethods.indexWhere(
        (method) => method.id == initialPaymentMethodId,
      );
      if (initialIndex != -1) {
        _setSelectedPaymentMethodIndex(initialIndex);
      }
    }

    if (selectedPaymentMethod.value == null && paymentMethods.isNotEmpty) {
      _setSelectedPaymentMethodIndex(0);
    }
  }

  @override
  void onClose() {
    timerService.startTimer();
    super.onClose();
  }

  List<FingerprintPaymentMethod> _parsePaymentMethods(dynamic raw) {
    if (raw == null) {
      return <FingerprintPaymentMethod>[];
    }

    if (raw is List<FingerprintPaymentMethod>) {
      return raw;
    }

    if (raw is FingerprintPaymentMethod) {
      return <FingerprintPaymentMethod>[raw];
    }

    if (raw is List) {
      return raw
          .map<FingerprintPaymentMethod?>((item) {
            if (item is FingerprintPaymentMethod) {
              return item;
            }
            if (item is Map) {
              return FingerprintPaymentMethod.fromJson(
                Map<String, dynamic>.from(item),
              );
            }
            return null;
          })
          .whereType<FingerprintPaymentMethod>()
          .toList();
    }

    if (raw is Map && raw['methods'] is List) {
      return _parsePaymentMethods(raw['methods']);
    }

    return <FingerprintPaymentMethod>[];
  }

  FingerprintPaymentMethod? get currentSelectedPaymentMethod {
    final int index = selectedPaymentMethodIndex.value;
    if (index >= 0 && index < paymentMethods.length) {
      return paymentMethods[index];
    }
    return selectedPaymentMethod.value;
  }

  void _setSelectedPaymentMethodIndex(int index) {
    if (index < 0 || index >= paymentMethods.length) {
      selectedPaymentMethodIndex.value = -1;
      selectedPaymentMethod.value = null;
      return;
    }

    selectedPaymentMethodIndex.value = index;
    selectedPaymentMethod.value = paymentMethods[index];
  }

  void selectPaymentMethodAt(int index) {
    _setSelectedPaymentMethodIndex(index);
    timerService.resetTimer();
  }

  void selectPaymentMethod(FingerprintPaymentMethod method) {
    final int index = paymentMethods.indexWhere(
      (item) =>
          identical(item, method) ||
          (item.id == method.id &&
              item.sequence == method.sequence &&
              item.preview == method.preview),
    );
    if (index != -1) {
      _setSelectedPaymentMethodIndex(index);
    } else {
      selectedPaymentMethodIndex.value = -1;
      selectedPaymentMethod.value = method;
    }
    timerService.resetTimer();
  }

  void goBack() {
    if (fallbackRoute != null) {
      Get.offNamed(fallbackRoute!, arguments: fallbackArguments);
      return;
    }

    final bool canPop = Get.key.currentState?.canPop() ?? false;
    if (canPop) {
      Get.back();
      return;
    }

    Get.offAllNamed(Routes.PRODUCT);
  }

  Future<void> submitPayment() async {
    if (paymentType.value != PaymentType.fingerprint) {
      DPAlertModal.open('아직 지원하지 않는 결제 방식입니다.');
      return;
    }

    if (transactionId.value.isEmpty) {
      DPAlertModal.open('트랜잭션 ID가 없습니다.');
      return;
    }

    if (otp.value.isEmpty) {
      DPAlertModal.open('지문 OTP 정보가 없습니다.');
      return;
    }

    final FingerprintPaymentMethod? selected = currentSelectedPaymentMethod;
    if (selected == null) {
      DPAlertModal.open('결제 수단을 선택해주세요.');
      return;
    }

    Get.toNamed(
      Routes.PAYMENT_PENDING,
      arguments: {
        'type': PaymentType.fingerprint,
        'transactionId': transactionId.value,
        'productItems': productItems,
        'otp': otp.value,
        'paymentMethodId': selected.id,
      },
    );
  }

  String getLogoImagePath(String cardCode) {
    const String url = 'assets/images/cards/';
    const Map<String, String> companyCodeToImagePath = {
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
      'NACUFOK': 'NACUFOK.svg',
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
