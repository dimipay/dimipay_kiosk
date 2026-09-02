import 'package:dimipay_kiosk/app/provider/api.dart';
import 'package:dimipay_kiosk/app/provider/api_interface.dart';
import 'package:dimipay_kiosk/app/services/auth/service.dart';
import 'package:dimipay_kiosk/app/services/checkout/session.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/firmware/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/service.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/connection_service.dart';
import 'package:dimipay_kiosk/app/services/theme/service.dart';
import 'package:dimipay_kiosk/app/services/idle/service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'logger.dart';

class AppLoader {
  Future<void> load() async {
    WidgetsFlutterBinding.ensureInitialized();
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);

    await dotenv.load(fileName: "env/.env", isOptional: true);

    await Hive.initFlutter();
    final bool enableVerboseBleLog =
        (dotenv.env['FBP_VERBOSE_LOG'] ?? '').toLowerCase() == 'true';
    await FlutterBluePlus.setLogLevel(
      enableVerboseBleLog ? LogLevel.verbose : LogLevel.warning,
      color: false,
    );
    await FlutterBluePlus.setOptions(showPowerAlert: true);

    Get.lazyPut<SecureApiProvider>(() => ProdSecureApiProvider());
    await Get.putAsync(AuthService().init);
    Get.put(FingerprintService(), permanent: true);
    Get.put(CheckoutSession(), permanent: true);
    await Get.putAsync(ThemeService().init);
    await Get.putAsync(FingerprintScannerConnectionService().init);
    await Get.putAsync(FingerprintFirmwareUpdateService().init, permanent: true);

    await Get.putAsync(IdleService().init, permanent: true);

    await initializeDateFormatting('ko_KR');

    final String? axiomApiToken = dotenv.env['AXIOM_API_TOKEN'];
    final String? axiomDatasetName = dotenv.env['AXIOM_DATASET_NAME'];
    if (axiomApiToken != null &&
        axiomApiToken.isNotEmpty &&
        axiomDatasetName != null &&
        axiomDatasetName.isNotEmpty) {
      DPLogCollector.initialize(
        axiomApiToken: axiomApiToken,
        axiomDatasetName: axiomDatasetName,
      );
    }

    DPLogCollector.addCustomLog("키오스크가 시작되었습니다.");
  }
}
