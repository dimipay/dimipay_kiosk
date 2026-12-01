import 'package:dimipay_design_kit/interfaces/dimipay_colors.dart';
import 'package:dimipay_design_kit/interfaces/dimipay_typography.dart';
import 'package:dimipay_kiosk/app/pages/payment/payment_select/controller.dart';
import 'package:dimipay_kiosk/app/widgets/button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

class PaymentSelectPage extends GetView<PaymentSelectPageController> {
  const PaymentSelectPage({super.key});

  @override
  Widget build(BuildContext context) {
    final DPColors colorTheme = Theme.of(context).extension<DPColors>()!;
    final DPTypography textTheme = Theme.of(context).extension<DPTypography>()!;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '결제 수단 선택',
                style:
                    textTheme.title.copyWith(color: colorTheme.grayscale1000),
              ),
              const SizedBox(height: 12),
              Text(
                '지문 인증이 완료되었습니다. 결제할 수단을 선택해주세요.',
                style:
                    textTheme.header2.copyWith(color: colorTheme.grayscale600),
              ),
              const SizedBox(height: 28),
              Expanded(
                child: Obx(() {
                  if (controller.paymentMethods.isEmpty) {
                    return Center(
                      child: Text(
                        '선택 가능한 결제 수단이 없습니다.',
                        style: textTheme.header1
                            .copyWith(color: colorTheme.primaryNegative),
                      ),
                    );
                  }

                  return ListView.separated(
                    itemCount: controller.paymentMethods.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final method = controller.paymentMethods[index];

                      return Obx(() {
                        final bool selected =
                            controller.selectedPaymentMethodIndex.value ==
                                index;

                        return Material(
                          key: ValueKey(
                            'fingerprint-payment-method-${method.id}-$index',
                          ),
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                controller.selectPaymentMethodAt(index),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: selected
                                    ? colorTheme.grayscale200
                                    : colorTheme.grayscale100,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected
                                      ? colorTheme.grayscale900
                                      : colorTheme.grayscale300,
                                  width: selected ? 2 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  SvgPicture.asset(
                                    controller
                                        .getLogoImagePath(method.cardCode),
                                    width: 42,
                                    height: 42,
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          method.name,
                                          style: textTheme.header1.copyWith(
                                              color: colorTheme.grayscale900),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${method.cardCode} (${method.preview})',
                                          style: textTheme.itemTitle.copyWith(
                                            color: colorTheme.grayscale600,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    selected
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off,
                                    color: selected
                                        ? colorTheme.grayscale900
                                        : colorTheme.grayscale500,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      });
                    },
                  );
                }),
              ),
              const SizedBox(height: 20),
              Obx(() {
                if (controller.currentSelectedPaymentMethod == null) {
                  return DPButton.disabled(
                    child: Text(
                      '결제하기',
                      style: textTheme.header1
                          .copyWith(color: colorTheme.grayscale100),
                    ),
                  );
                }
                return DPButton(
                  onTap: controller.submitPayment,
                  child: Text(
                    '선택한 수단으로 결제',
                    style: textTheme.header1
                        .copyWith(color: colorTheme.grayscale100),
                  ),
                );
              }),
              const SizedBox(height: 16),
              Center(
                child: DPGestureDetectorWithOpacityInteraction(
                  onTap: controller.goBack,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 20,
                        color: colorTheme.grayscale600,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '이전 화면으로 돌아가기',
                        style: textTheme.header2
                            .copyWith(color: colorTheme.grayscale600),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
