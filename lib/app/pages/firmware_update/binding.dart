import 'package:dimipay_kiosk/app/pages/firmware_update/controller.dart';
import 'package:get/get.dart';

class FirmwareUpdatePageBinding implements Bindings {
  @override
  void dependencies() {
    Get.put(FirmwareUpdatePageController());
  }
}
