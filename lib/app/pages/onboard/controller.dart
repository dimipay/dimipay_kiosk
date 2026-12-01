import 'dart:async';
import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/services/auth/service.dart';
import 'package:dimipay_kiosk/app/services/checkout/session.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/connection_service.dart';
import 'package:dimipay_kiosk/app/services/kiosk/model.dart';
import 'package:dimipay_kiosk/app/services/kiosk/service.dart';
import 'package:dimipay_kiosk/app/widgets/snackbar.dart';
import 'package:get/get.dart';
import 'dart:io';

class OnboardPageController extends GetxController {
  AuthService authService = Get.find<AuthService>();
  KioskService kioskService = Get.find<KioskService>();
  CheckoutSession checkout = Get.find<CheckoutSession>();
  FingerprintScannerConnectionService fingerprintScannerService =
      Get.find<FingerprintScannerConnectionService>();

  final Rx<HealthStatus> healthAreaStatus =
      Rx<HealthStatus>(HealthStatus.loading());
  final RxBool isFingerprintScanLoading = false.obs;
  final RxString fingerprintConnectingRemoteId = ''.obs;
  final RxList<FingerprintScannerDiscoveredDevice> fingerprintScanDevices =
      <FingerprintScannerDiscoveredDevice>[].obs;

  Timer? _healthCheckTimer;
  static const Duration healthCheckInterval = Duration(minutes: 5);

  @override
  void onInit() {
    super.onInit();
    getHealth();
    _startPeriodicHealthCheck();
  }

  @override
  void onReady() {
    super.onReady();
    fingerprintScannerService.startBackgroundReconnect();
  }

  @override
  void onClose() {
    _healthCheckTimer?.cancel();
    super.onClose();
  }

  Future<Product?> getProduct({required String input}) async {
    try {
      Product data = await kioskService.getProduct(barcode: input);
      checkout.begin(firstProduct: data);
      Get.offAllNamed(Routes.PRODUCT);
      return data;
    } on ProductNotFoundException catch (e) {
      DPAlertModal.open(e.message);
    } on DisabledProductException catch (e) {
      DPAlertModal.open(e.message);
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    }
    return null;
  }

  void startEmptyProductSession() {
    checkout.begin();
    Get.toNamed(Routes.PRODUCT);
  }

  void _startPeriodicHealthCheck() {
    _healthCheckTimer = Timer.periodic(healthCheckInterval, (_) => getHealth());
  }

  Future<void> logout() async {
    try {
      await authService.logout();
      Get.offAllNamed(Routes.PIN);
    } catch (_) {}
  }

  Future<void> getHealth() async {
    try {
      healthAreaStatus.value = HealthStatus.loading();

      bool isConnected = await checkInternetConnection();
      if (!isConnected) {
        healthAreaStatus.value = HealthStatus.failed();
        DPAlertModal.open('인터넷 연결이 없습니다. 네트워크 상태를 확인해주세요.');
        return;
      }

      final health = await kioskService.getHealth();
      if (health == 'healthy') {
        healthAreaStatus.value = HealthStatus.success();
      } else if (health == 'stopped') {
        healthAreaStatus.value = HealthStatus.failed();
      }
    } on WrongTransactionIdException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on ClientDisabledException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on WrongClientTypeException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on ClientNotFoundException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on TokenErrorException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on TokenExpiredException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on TokenNotFoundException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on UnauthenticatedException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on WrongTokenTypeException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on NoTransactionIdFoundException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    } on UnknownException catch (e) {
      DPAlertModal.open(e.message);
      healthAreaStatus.value = HealthStatus.failed();
    }
  }

  Future<void> refreshFingerprintSensorDevices() async {
    if (isFingerprintScanLoading.value) {
      return;
    }

    isFingerprintScanLoading.value = true;
    fingerprintScanDevices.clear();
    try {
      final List<FingerprintScannerDiscoveredDevice> devices =
          await fingerprintScannerService.scanSensors(
        onDevicesUpdated: (List<FingerprintScannerDiscoveredDevice> devices) {
          fingerprintScanDevices.assignAll(devices);
        },
      );
      fingerprintScanDevices.assignAll(devices);
    } catch (e) {
      fingerprintScanDevices.clear();
      if (e is StateError && e.message == 'BLUETOOTH_OFF') {
        DPAlertModal.open('블루투스가 꺼져 있습니다. 블루투스를 켜주세요.');
      } else if (e is StateError && e.message == 'BLUETOOTH_UNAUTHORIZED') {
        DPAlertModal.open('블루투스 권한이 없습니다. iOS 설정에서 앱 블루투스 권한을 허용해주세요.');
      } else if (e is StateError && e.message == 'BLUETOOTH_UNAVAILABLE') {
        DPAlertModal.open('이 기기에서는 블루투스를 사용할 수 없습니다.');
      } else if (e is StateError && e.message == 'BLUETOOTH_NOT_READY') {
        DPAlertModal.open('블루투스 초기화 중입니다. 잠시 후 다시 시도해주세요.');
      } else {
        DPAlertModal.open('지문 센서 검색에 실패했습니다. 잠시 후 다시 시도해주세요.');
      }
    } finally {
      isFingerprintScanLoading.value = false;
    }
  }

  Future<bool> connectFingerprintSensor(
    FingerprintScannerDiscoveredDevice device,
  ) async {
    fingerprintConnectingRemoteId.value = device.remoteId;
    try {
      final bool connected =
          await fingerprintScannerService.connectToDiscoveredDevice(device);
      if (!connected) {
        DPAlertModal.open('지문 센서 연결에 실패했습니다.');
      }
      return connected;
    } finally {
      fingerprintConnectingRemoteId.value = '';
    }
  }

  Future<bool> checkInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('prod-next.dimipay.io');
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } on SocketException catch (_) {
      return false;
    }
  }
}

enum HealthStatusType { loading, success, failed }

class HealthStatus {
  final HealthStatusType type;

  HealthStatus.loading() : type = HealthStatusType.loading;

  HealthStatus.success() : type = HealthStatusType.success;

  HealthStatus.failed() : type = HealthStatusType.failed;

  T when<T>({
    required T Function() loading,
    required T Function() success,
    required T Function() failed,
  }) {
    switch (type) {
      case HealthStatusType.loading:
        return loading();
      case HealthStatusType.success:
        return success();
      case HealthStatusType.failed:
        return failed();
    }
  }
}
