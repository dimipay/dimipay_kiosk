import 'package:dimipay_kiosk/app/pages/payment/payment_select/controller.dart';
import 'package:get/get.dart';

class PaymentSelectPageBinding implements Bindings {
  @override
  void dependencies() {
    Get.lazyPut(() => PaymentSelectPageController());
  }
}
