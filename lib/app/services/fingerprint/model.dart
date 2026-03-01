import 'package:json_annotation/json_annotation.dart';

part 'model.g.dart';

@JsonSerializable()
class FingerprintUser {
  String id;
  String name;
  String profileImage;

  FingerprintUser({
    required this.id,
    required this.name,
    required this.profileImage,
  });

  factory FingerprintUser.fromJson(Map<String, dynamic> json) =>
      _$FingerprintUserFromJson(json);

  Map<String, dynamic> toJson() => _$FingerprintUserToJson(this);
}

@JsonSerializable()
class FingerprintPaymentMethod {
  String id;
  String? createdAt;
  String name;
  int sequence;
  String type;
  String preview;
  String cardCode;

  FingerprintPaymentMethod({
    required this.id,
    required this.createdAt,
    required this.name,
    required this.sequence,
    required this.type,
    required this.preview,
    required this.cardCode,
  });

  factory FingerprintPaymentMethod.fromJson(Map<String, dynamic> json) =>
      _$FingerprintPaymentMethodFromJson(json);

  Map<String, dynamic> toJson() => _$FingerprintPaymentMethodToJson(this);
}

@JsonSerializable()
class FingerprintMatchData {
  FingerprintUser user;
  String? mainPaymentMethodId;
  List<FingerprintPaymentMethod> methods;
  String? paymentOtp;

  FingerprintMatchData({
    required this.user,
    required this.mainPaymentMethodId,
    required this.methods,
    required this.paymentOtp,
  });

  factory FingerprintMatchData.fromJson(Map<String, dynamic> json) =>
      _$FingerprintMatchDataFromJson(json);

  Map<String, dynamic> toJson() => _$FingerprintMatchDataToJson(this);
}
