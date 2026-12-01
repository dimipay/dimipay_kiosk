import 'dart:typed_data';

import 'package:dimipay_kiosk/app/services/fingerprint/model.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/png_encoder.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/repository.dart';
import 'package:dimipay_kiosk/app/services/transaction/model.dart';
import 'package:get/get.dart';

class FingerprintService extends GetxController {
  final FingerprintRepository repository;

  Rx<String?> paymentOtp = Rx<String?>(null);

  FingerprintService({FingerprintRepository? repository})
      : repository = repository ?? FingerprintRepository();

  Future<FingerprintMatchData> getUserWithFingerprint({
    required Uint8List image,
    required String transactionId,
    int width = FingerprintPngEncoder.defaultWidth,
    int height = FingerprintPngEncoder.defaultHeight,
    int bpp = FingerprintPngEncoder.defaultBpp,
  }) async {
    final FingerprintMatchData data = await repository.getUserWithFingerprint(
      image: image,
      transactionId: transactionId,
      width: width,
      height: height,
      bpp: bpp,
    );
    paymentOtp.value = data.paymentOtp;
    return data;
  }

  Future<TransactionResult> approveFingerprintPayment({
    required String transactionId,
    required String paymentOtp,
    required String paymentMethodId,
    required List<Map<String, dynamic>> formattedProductList,
    String? dchUserId,
  }) async {
    return repository.approveFingerprintPayment(
      transactionId: transactionId,
      paymentOtp: paymentOtp,
      paymentMethodId: paymentMethodId,
      formattedProductList: formattedProductList,
      dchUserId: dchUserId,
    );
  }

  void resetPaymentOtp() {
    paymentOtp.value = null;
  }
}
