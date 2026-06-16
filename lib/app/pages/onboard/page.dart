import 'dart:async';

import 'package:dimipay_design_kit/interfaces/dimipay_colors.dart';
import 'package:dimipay_design_kit/interfaces/dimipay_typography.dart';
import 'package:dimipay_kiosk/app/pages/onboard/controller.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/scanner/connection_service.dart';
import 'package:dimipay_kiosk/app/widgets/barcode_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

import 'package:dimipay_kiosk/app/routes/routes.dart';
import 'package:dimipay_kiosk/app/widgets/button.dart';

class OnboardingPage extends GetView<OnboardPageController> {
  const OnboardingPage({super.key});

  @override
  Widget build(BuildContext context) {
    DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;
    return BarcodeScanner(
      onKey: (input) async {
        if (!input.startsWith('http')) {
          controller.getProduct(input: input);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: SizedBox.expand(
            child: Column(
              children: [
                const Spacer(),
                Column(
                  children: [
                    SvgPicture.asset(
                      'assets/images/dimipay_logo.svg',
                      width: 346,
                      height: 72,
                    ),
                    const SizedBox(height: 64),
                    Text(
                      '매점에 오신 것을 환영합니다!',
                      style: textTheme.title
                          .copyWith(color: colorTheme.grayscale1000),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '물건의 바코드를 스캔하여 결제를 시작해주세요.',
                      style: textTheme.header2
                          .copyWith(color: colorTheme.grayscale700),
                    ),
                    const SizedBox(height: 64),
                    DPGestureDetectorWithOpacityInteraction(
                      onTap: () {
                        Get.toNamed(Routes.PRODUCT);
                        // controller.getProduct(input: "1202303246757");
                      },
                      child: Text(
                        '바코드가 인식되지 않나요?',
                        style: textTheme.header2
                            .copyWith(color: colorTheme.grayscale500),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Obx(
                      () => controller.healthAreaStatus.value.when(
                        loading: () => const HealthAreaLoading(),
                        success: () => const HealthAreaSuccess(),
                        failed: () => const HealthAreaFailed(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HealthAreaLoading extends StatelessWidget {
  const HealthAreaLoading({super.key});

  @override
  Widget build(BuildContext context) {
    DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;
    return Row(
      children: [
        _ServerStatusIcon(
          type: HealthStatusType.loading,
          colorTheme: colorTheme,
        ),
        const SizedBox(width: 6),
        Text(
          '서버 연결 확인 중...',
          style: textTheme.description.copyWith(color: colorTheme.grayscale500),
        ),
        const SizedBox(width: 16),
        _StatusDivider(color: colorTheme.grayscale500),
        const SizedBox(width: 16),
        const FingerprintSensorIndicator(),
      ],
    );
  }
}

class HealthAreaFailed extends StatelessWidget {
  const HealthAreaFailed({super.key});

  @override
  Widget build(BuildContext context) {
    DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;
    return Row(
      children: [
        _ServerStatusIcon(
          type: HealthStatusType.failed,
          colorTheme: colorTheme,
        ),
        const SizedBox(width: 6),
        Text(
          '서버 연결 실패',
          style:
              textTheme.description.copyWith(color: colorTheme.primaryNegative),
        ),
        const SizedBox(width: 16),
        _StatusDivider(color: colorTheme.grayscale500),
        const SizedBox(width: 16),
        const FingerprintSensorIndicator(),
      ],
    );
  }
}

class HealthAreaSuccess extends GetView<OnboardPageController> {
  const HealthAreaSuccess({super.key});

  @override
  Widget build(BuildContext context) {
    DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _ServerStatusIcon(
            type: HealthStatusType.success,
            colorTheme: colorTheme,
          ),
          const SizedBox(width: 6),
          Text(
            '서버 연결 완료',
            style:
                textTheme.description.copyWith(color: colorTheme.grayscale500),
          ),
          const SizedBox(width: 16),
          _StatusDivider(color: colorTheme.grayscale500),
          const SizedBox(width: 16),
          const FingerprintSensorIndicator(),
          const SizedBox(width: 16),
          _StatusDivider(color: colorTheme.grayscale500),
          const SizedBox(width: 16),
          Icon(
            Icons.monitor_outlined,
            color: colorTheme.grayscale500,
            size: 20,
          ),
          const SizedBox(width: 6),
          Text(
            controller.authService.name ?? '알 수 없는 기기',
            style:
                textTheme.description.copyWith(color: colorTheme.grayscale500),
          ),
          const SizedBox(width: 16),
          _StatusDivider(color: colorTheme.grayscale500),
          const SizedBox(width: 16),
          Icon(
            Icons.school_outlined,
            color: colorTheme.grayscale500,
            size: 20,
          ),
          const SizedBox(width: 6),
          Text(
            '한국디지털미디어고등학교',
            style:
                textTheme.description.copyWith(color: colorTheme.grayscale500),
          ),
        ],
      ),
    );
  }
}

class _ServerStatusIcon extends StatelessWidget {
  final HealthStatusType type;
  final DPColors colorTheme;

  const _ServerStatusIcon({
    required this.type,
    required this.colorTheme,
  });

  @override
  Widget build(BuildContext context) {
    switch (type) {
      case HealthStatusType.loading:
        return SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(colorTheme.grayscale500),
          ),
        );
      case HealthStatusType.success:
        return Icon(
          Icons.dns_outlined,
          color: colorTheme.grayscale500,
          size: 20,
        );
      case HealthStatusType.failed:
        return Icon(
          Icons.dns_outlined,
          color: colorTheme.primaryNegative,
          size: 20,
        );
    }
  }
}

class _StatusDivider extends StatelessWidget {
  final Color color;

  const _StatusDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 4,
      height: 4,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

class FingerprintSensorIndicator extends GetView<OnboardPageController> {
  const FingerprintSensorIndicator({super.key});

  Future<void> _openPicker() async {
    controller.fingerprintScanDevices.clear();
    unawaited(controller.refreshFingerprintSensorDevices());
    await Get.dialog(
      const FingerprintSensorPickerDialog(),
      barrierDismissible: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;

    return Obx(() {
      final FingerprintScannerConnectionStatus status =
          controller.fingerprintScannerService.connectionStatus.value;
      final bool connected =
          status == FingerprintScannerConnectionStatus.connected;
      final bool connecting =
          status == FingerprintScannerConnectionStatus.connecting;

      final Color color = connected
          ? colorTheme.grayscale500
          : (connecting ? colorTheme.grayscale500 : colorTheme.primaryNegative);

      return DPGestureDetectorWithOpacityInteraction(
        onTap: _openPicker,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.fingerprint, color: color, size: 20),
            const SizedBox(width: 6),
            Text(
              controller.fingerprintScannerService.indicatorText,
              style: textTheme.description.copyWith(color: color),
            ),
          ],
        ),
      );
    });
  }
}

class FingerprintSensorPickerDialog extends GetView<OnboardPageController> {
  const FingerprintSensorPickerDialog({super.key});

  @override
  Widget build(BuildContext context) {
    DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Container(
        width: 560,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '지문 센서 선택',
                  style: textTheme.header1
                      .copyWith(color: colorTheme.grayscale900),
                ),
                const Spacer(),
                Obx(() {
                  if (controller.isFingerprintScanLoading.value) {
                    return SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          colorTheme.grayscale600,
                        ),
                      ),
                    );
                  }
                  return DPGestureDetectorWithOpacityInteraction(
                    onTap: () {
                      controller.refreshFingerprintSensorDevices();
                    },
                    child: Icon(
                      Icons.refresh_rounded,
                      color: colorTheme.grayscale600,
                      size: 22,
                    ),
                  );
                }),
                const SizedBox(width: 12),
                DPGestureDetectorWithOpacityInteraction(
                  onTap: () => Get.back(),
                  child: Icon(
                    Icons.close,
                    color: colorTheme.grayscale600,
                    size: 24,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: Obx(() {
                if (controller.isFingerprintScanLoading.value &&
                    controller.fingerprintScanDevices.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        '지문 센서를 검색 중입니다...',
                        style: textTheme.description
                            .copyWith(color: colorTheme.grayscale600),
                      ),
                    ),
                  );
                }

                if (controller.fingerprintScanDevices.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'FP_SENSOR로 시작하는 기기를 찾지 못했습니다.',
                        style: textTheme.description
                            .copyWith(color: colorTheme.grayscale600),
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: controller.fingerprintScanDevices.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final FingerprintScannerDiscoveredDevice device =
                        controller.fingerprintScanDevices[index];
                    final bool isConnected = controller
                            .fingerprintScannerService
                            .connectedRemoteId
                            .value ==
                        device.remoteId;
                    final bool isConnecting =
                        controller.fingerprintConnectingRemoteId.value ==
                            device.remoteId;

                    return DPGestureDetectorWithFillInteraction(
                      onTap: isConnecting
                          ? null
                          : () async {
                              final bool connected =
                                  await controller.connectFingerprintSensor(
                                device,
                              );
                              if (connected && Get.isDialogOpen == true) {
                                Get.back();
                              }
                            },
                      effectBorderRadius: 12,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isConnected
                                ? colorTheme.grayscale800
                                : colorTheme.grayscale300,
                            width: isConnected ? 2 : 1,
                          ),
                          color: colorTheme.grayscale100,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.bluetooth_searching_rounded,
                              color: colorTheme.grayscale700,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    device.name,
                                    style: textTheme.itemTitle.copyWith(
                                        color: colorTheme.grayscale900),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    device.remoteId,
                                    style: textTheme.description.copyWith(
                                        color: colorTheme.grayscale600),
                                  ),
                                ],
                              ),
                            ),
                            if (isConnecting)
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    colorTheme.grayscale700,
                                  ),
                                ),
                              )
                            else
                              Icon(
                                isConnected
                                    ? Icons.check_circle_rounded
                                    : Icons.chevron_right_rounded,
                                color: isConnected
                                    ? colorTheme.primaryBrand
                                    : colorTheme.grayscale500,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}
