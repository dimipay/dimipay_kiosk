import 'package:dimipay_design_kit/interfaces/dimipay_colors.dart';
import 'package:dimipay_design_kit/interfaces/dimipay_typography.dart';
import 'package:dimipay_kiosk/app/pages/firmware_update/controller.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/firmware/service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class FirmwareUpdatePage extends GetView<FirmwareUpdatePageController> {
  const FirmwareUpdatePage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorTheme = Theme.of(context).extension<DPColors>()!;
    final textTheme = Theme.of(context).extension<DPTypography>()!;
    final FingerprintFirmwareUpdateService firmware = controller.firmware;

    // 업데이트 중에는 뒤로 나갈 수 없다. 완료/포기 시 서비스가 온보딩으로 보낸다.
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            // 단일 Obx. 어떤 상태에서든 아래 Rx 를 전부 읽으므로 구독이
            // 상태에 따라 빠지지 않는다.
            child: Obx(() {
              final FingerprintFirmwareUpdateState state = firmware.state.value;
              final double progress = firmware.progress.value;
              final int sentBytes = firmware.sentBytes.value;
              final int totalBytes = firmware.totalBytes.value;
              final int attempt = firmware.attempt.value;
              final String? version = firmware.activeVersion.value;

              final String meta = <String>[
                controller.versionLabelOf(version),
                controller.attemptLabelOf(attempt),
              ].where((String label) => label.isNotEmpty).join('  ·  ');

              // 상태/버전은 화면 중앙보다 살짝 위, 진행바와 진행률은 맨 아래.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Spacer(flex: 4),
                  Text(
                    controller.titleOf(state),
                    textAlign: TextAlign.center,
                    style: textTheme.title
                        .copyWith(color: colorTheme.grayscale1000),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    controller.descriptionOf(state),
                    textAlign: TextAlign.center,
                    style: textTheme.readable
                        .copyWith(color: colorTheme.grayscale600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    meta,
                    textAlign: TextAlign.center,
                    style: textTheme.description
                        .copyWith(color: colorTheme.grayscale600),
                  ),
                  const Spacer(flex: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: controller.progressValueOf(state, progress),
                      minHeight: 12,
                      backgroundColor: colorTheme.grayscale200,
                      color: colorTheme.primaryBrand,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    controller.progressLabelOf(
                      state,
                      progress,
                      sentBytes,
                      totalBytes,
                    ),
                    textAlign: TextAlign.center,
                    style: textTheme.readable
                        .copyWith(color: colorTheme.grayscale1000),
                  ),
                  const SizedBox(height: 48),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}
