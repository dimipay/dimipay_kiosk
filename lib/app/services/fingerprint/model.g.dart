// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'model.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

FingerprintUser _$FingerprintUserFromJson(Map<String, dynamic> json) =>
    FingerprintUser(
      id: json['id'] as String,
      name: json['name'] as String,
      profileImage: json['profileImage'] as String,
    );

Map<String, dynamic> _$FingerprintUserToJson(FingerprintUser instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'profileImage': instance.profileImage,
    };

FingerprintPaymentMethod _$FingerprintPaymentMethodFromJson(
        Map<String, dynamic> json) =>
    FingerprintPaymentMethod(
      id: json['id'] as String,
      createdAt: json['createdAt'] as String?,
      name: json['name'] as String,
      sequence: (json['sequence'] as num).toInt(),
      type: json['type'] as String,
      preview: json['preview'] as String,
      cardCode: json['cardCode'] as String,
    );

Map<String, dynamic> _$FingerprintPaymentMethodToJson(
        FingerprintPaymentMethod instance) =>
    <String, dynamic>{
      'id': instance.id,
      'createdAt': instance.createdAt,
      'name': instance.name,
      'sequence': instance.sequence,
      'type': instance.type,
      'preview': instance.preview,
      'cardCode': instance.cardCode,
    };

FingerprintMatchData _$FingerprintMatchDataFromJson(
        Map<String, dynamic> json) =>
    FingerprintMatchData(
      user: FingerprintUser.fromJson(json['user'] as Map<String, dynamic>),
      mainPaymentMethodId: json['mainPaymentMethodId'] as String?,
      methods: (json['methods'] as List<dynamic>)
          .map((e) =>
              FingerprintPaymentMethod.fromJson(e as Map<String, dynamic>))
          .toList(),
      paymentOtp: json['paymentOtp'] as String?,
    );

Map<String, dynamic> _$FingerprintMatchDataToJson(
        FingerprintMatchData instance) =>
    <String, dynamic>{
      'user': instance.user,
      'mainPaymentMethodId': instance.mainPaymentMethodId,
      'methods': instance.methods,
      'paymentOtp': instance.paymentOtp,
    };
