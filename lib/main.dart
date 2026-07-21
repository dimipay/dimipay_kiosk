import 'package:dimipay_kiosk/app/core/theme/dark.dart';
import 'package:dimipay_kiosk/app/core/theme/light.dart';
import 'package:dimipay_kiosk/app/core/utils/ios_console_logger.dart';
import 'package:dimipay_kiosk/app/services/theme/service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'dart:async';

import 'package:dimipay_kiosk/app/core/utils/loader.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/routes/pages.dart';

import 'app/core/utils/logger.dart';
import 'package:dimipay_kiosk/app/services/idle/route_observer.dart';
import 'package:dimipay_kiosk/app/widgets/idle_scope.dart';

String getInitialRoute({bool debug = false}) {
  return debug ? Routes.TEST : Routes.ONBOARDING;
}

/// 루트 Obx 밖에 둔다. 테마 변경으로 GetMaterialApp 이 통째로 리빌드될 때
/// 새 옵저버 인스턴스가 생기면 자체 라우트 스택이 비워져 정책 해석이 깨진다.
final List<NavigatorObserver> _appNavigatorObservers = <NavigatorObserver>[
  IdleRouteObserver(),
];

void main() {
  runZonedGuarded(() async {
    await AppLoader().load();
    runApp(
      Obx(
            () {
          ThemeService themeService = Get.find<ThemeService>();
          return GetMaterialApp(
            navigatorObservers: _appNavigatorObservers,
            builder: (context, child) {
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.noScaling),
                child: IdleScope(child: child!),
              );
            },
            title: '디미페이 키오스크',
            initialRoute: getInitialRoute(debug: false),
            getPages: AppPages.pages,
            debugShowCheckedModeBanner: false,
            theme: lightThemeData,
            darkTheme: darkThemeData,
            themeMode: themeService.themeMode,
          );
        },
      ),
    );
  }, (error, stackTrace) {
    debugPrint('Error: $error');
    debugPrint('Stack trace: $stackTrace');
    IosConsoleLogger.error('APP', error, stackTrace, message: 'runZonedGuarded');
  }, zoneSpecification: ZoneSpecification(
    print: (Zone self, ZoneDelegate parent, Zone zone, String line) {
      parent.print(zone, line);
      DPLogCollector.addCustomLog(line);
    },
  ));
}
