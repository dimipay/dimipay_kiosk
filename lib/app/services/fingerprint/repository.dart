import 'package:dimipay_kiosk/app/core/utils/errors.dart';
import 'package:dimipay_kiosk/app/provider/api_interface.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/model.dart';
import 'package:dimipay_kiosk/app/services/fingerprint/png_encoder.dart';
import 'package:dimipay_kiosk/app/services/transaction/model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/instance_manager.dart';

// ignore: depend_on_referenced_packages
import 'package:http_parser/http_parser.dart';

class FingerprintRepository {
  final SecureApiProvider secureApi;

  FingerprintRepository({SecureApiProvider? secureApi})
      : secureApi = secureApi ?? Get.find<SecureApiProvider>();

  Future<FingerprintMatchData> getUserWithFingerprint({
    required Uint8List image,
    required String transactionId,
    int width = FingerprintPngEncoder.defaultWidth,
    int height = FingerprintPngEncoder.defaultHeight,
    int bpp = FingerprintPngEncoder.defaultBpp,
  }) async {
    const String url = '/kiosk/fingerprint';

    try {
      final Uint8List pngBytes = FingerprintPngEncoder.isPng(image)
          ? image
          : FingerprintPngEncoder.encodeToPng(
              image,
              width: width,
              height: height,
              bpp: bpp,
            );

      final response = await secureApi.post(
        url,
        data: FormData.fromMap(
          {
            'image': MultipartFile.fromBytes(
              pngBytes,
              filename: 'fp.png',
              contentType: MediaType('image', 'png'),
            ),
          },
        ),
        options: Options(
          headers: {
            'Transaction-ID': transactionId,
          },
        ),
      );
      debugPrint('[FP] /kiosk/fingerprint raw response: ${response.data}');

      final Map<String, dynamic> body = _asMap(response.data);
      final String code = body['code']?.toString() ?? '';
      final String message = body['message']?.toString() ?? '';
      final dynamic rawData = body['data'];
      final bool isDirectPayload =
          body['user'] is Map && body['methods'] is List;
      final Map<String, dynamic>? data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : (isDirectPayload ? Map<String, dynamic>.from(body) : null);
      debugPrint(
        '[FP] /kiosk/fingerprint code=$code message=$message wrappedData=$rawData directPayload=$isDirectPayload',
      );

      if (code == 'ERR_NO_MATCHED_FINGERPRINT_USER') {
        throw NoMatchedFingerprintUserException(message: message);
      }
      if (code == 'ERR_NO_TRANSACTION_ID_FOUND') {
        throw NoTransactionIdFoundException(message: message);
      }
      if (code.isNotEmpty && code != 'OK' && !isDirectPayload) {
        throw UnknownException(message: message.isNotEmpty ? message : code);
      }

      if (data == null) {
        throw NoMatchedFingerprintUserException(message: message);
      }
      if (data['user'] == null) {
        throw NoMatchedFingerprintUserException(message: message);
      }
      return FingerprintMatchData.fromJson(data);
    } on DioException catch (e) {
      debugPrint(
        '[FP] /kiosk/fingerprint DioException status=${e.response?.statusCode} body=${e.response?.data}',
      );
      final Map<String, dynamic> errorBody = _asMap(e.response?.data);
      final String code = errorBody['code']?.toString() ?? '';
      final String message = errorBody['message']?.toString() ?? '';

      if (code == 'ERR_NO_MATCHED_FINGERPRINT_USER') {
        throw NoMatchedFingerprintUserException(
          message: message,
        );
      }
      if (code == 'ERR_NO_TRANSACTION_ID_FOUND') {
        throw NoTransactionIdFoundException(
          message: message,
        );
      }
      throw UnknownException(message: message);
    }
  }

  Future<TransactionResult> approveFingerprintPayment({
    required String transactionId,
    required String paymentOtp,
    required String paymentMethodId,
    required List<Map<String, dynamic>> formattedProductList,
    String? dchUserId,
  }) async {
    const String url = '/kiosk/fingerprint/payments/approve';

    try {
      final Map<String, dynamic> headers = {
        'Transaction-ID': transactionId,
        'DP-PAYMENT-OTP': paymentOtp,
      };
      if (dchUserId != null && dchUserId.isNotEmpty) {
        headers['DP-DCH-USER-ID'] = dchUserId;
      }

      final response = await secureApi.post(
        url,
        data: {
          'products': formattedProductList,
          'paymentMethodId': paymentMethodId,
        },
        options: Options(headers: headers),
      );
      debugPrint(
        '[FP] /kiosk/fingerprint/payments/approve raw response: ${response.data}',
      );

      final Map<String, dynamic> body = _asMap(response.data);
      final String code = body['code']?.toString() ?? '';
      final String message = body['message']?.toString() ?? '';
      final dynamic rawData = body['data'];
      final bool isDirectPayload = body['status'] != null;
      final Map<String, dynamic>? data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : (isDirectPayload ? Map<String, dynamic>.from(body) : null);
      debugPrint(
        '[FP] /kiosk/fingerprint/payments/approve code=$code message=$message wrappedData=$rawData directPayload=$isDirectPayload',
      );
      if (code.isNotEmpty && code != 'OK' && !isDirectPayload) {
        throw UnknownException(message: message.isNotEmpty ? message : code);
      }

      if (data == null) {
        throw UnknownException(message: '지문 결제 응답 형식이 올바르지 않습니다.');
      }
      return TransactionResult.fromJson(data);
    } on DioException catch (e) {
      debugPrint(
        '[FP] /kiosk/fingerprint/payments/approve DioException status=${e.response?.statusCode} body=${e.response?.data}',
      );
      final Map<String, dynamic> errorBody = _asMap(e.response?.data);
      final String code = errorBody['code']?.toString() ?? '';
      final String message = errorBody['message']?.toString() ?? '';

      if (code == 'ERR_INVALID_FINGERPRINT_OTP') {
        throw InvalidFingerprintOtpException(
          message: message,
        );
      }
      if (code == 'ERR_FORBIDDEN_USER') {
        throw ForbiddenUserException(message: message);
      }
      if (code == 'ERR_DISABLED_PRODUCT') {
        throw DisabledProductException(message: message);
      }
      if (code == 'ERR_FAILED_TO_CANCEL_TRANSACTION') {
        throw FailedToCancelTransactionException(
          message: message,
        );
      }
      if (code == 'ERR_NO_TRANSACTION_ID_FOUND') {
        throw NoTransactionIdFoundException(
          message: message,
        );
      }
      throw UnknownException(message: message);
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map(
        (dynamic key, dynamic val) => MapEntry(key.toString(), val),
      );
    }
    return <String, dynamic>{};
  }
}
