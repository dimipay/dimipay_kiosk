import 'package:dimipay_kiosk/app/core/middleware/login.dart';
import 'package:dimipay_kiosk/app/pages/firmware_update/binding.dart';
import 'package:dimipay_kiosk/app/pages/firmware_update/page.dart';
import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/binding.dart';
import 'package:dimipay_kiosk/app/pages/payment/paymeent_pending/page.dart';
import 'package:dimipay_kiosk/app/pages/payment/payment_failed/page.dart';
import 'package:dimipay_kiosk/app/pages/payment/payment_select/binding.dart';
import 'package:dimipay_kiosk/app/pages/payment/payment_select/page.dart';
import 'package:dimipay_kiosk/app/pages/payment/payment_success/binding.dart';
import 'package:dimipay_kiosk/app/pages/payment/payment_success/page.dart';
import 'package:dimipay_kiosk/app/pages/test/page.dart';
import 'package:get/get.dart';

import 'package:dimipay_kiosk/app/pages/onboard/binding.dart';
import 'package:dimipay_kiosk/app/pages/product/binding.dart';
import 'package:dimipay_kiosk/app/pages/payment/binding.dart';
import 'package:dimipay_kiosk/app/pages/onboard/page.dart';
import 'package:dimipay_kiosk/app/pages/product/page.dart';
import 'package:dimipay_kiosk/app/pages/payment/page.dart';
import 'package:dimipay_kiosk/app/pages/pin/binding.dart';
import 'package:dimipay_kiosk/app/pages/pin/page.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';

import '../pages/payment/payment_failed/binding.dart';

class AppPages {
  static final pages = [
    GetPage(name: Routes.TEST, page: () => const TestPage()),
    GetPage(
      name: Routes.PIN,
      page: () => const PinPage(),
      binding: PinPageBinding(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.ONBOARDING,
      page: () => const OnboardingPage(),
      binding: OnboardPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
    ),
    GetPage(
      name: Routes.PRODUCT,
      page: () => const ProductPage(),
      binding: ProductPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
    ),
    GetPage(
      name: Routes.PAYMENT,
      page: () => const PaymentPage(),
      binding: PaymentPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
    ),
    GetPage(
      name: Routes.PAYMENT_SELECT,
      page: () => const PaymentSelectPage(),
      binding: PaymentSelectPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
    ),
    GetPage(
      name: Routes.PAYMENT_PENDING,
      page: () => const PaymentPendingPage(),
      binding: PaymentPendingPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
      gestureWidth: (_) => 0,
    ),
    GetPage(
      name: Routes.PAYMENT_SUCCESS,
      page: () => const PaymentSuccessPage(),
      binding: PaymentSuccessPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
    ),
    GetPage(
      name: Routes.FIRMWARE_UPDATE,
      page: () => const FirmwareUpdatePage(),
      binding: FirmwareUpdatePageBinding(),
      transition: Transition.cupertino,
      gestureWidth: (_) => 0,
    ),
    GetPage(
      name: Routes.PAYMENT_FAILED,
      page: () => const PaymentFailedPage(),
      binding: PaymentFailedPageBinding(),
      transition: Transition.cupertino,
      middlewares: [
        LoginMiddleware(),
      ],
    ),
  ];
}
