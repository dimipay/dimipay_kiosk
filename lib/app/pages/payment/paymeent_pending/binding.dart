import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/controller.dart';
import 'package:dimipay_kiosk/app/services/transaction/service.dart';
import 'package:get/get.dart';

class PaymentPendingPageBinding implements Bindings {
  @override
  void dependencies() {
    if (!Get.isRegistered<TransactionService>()) {
      Get.put(TransactionService());
    }
    Get.put(PaymentPendingPageController());
  }
}
