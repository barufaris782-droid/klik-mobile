import 'dart:convert';

class CheckoutPreview {
  const CheckoutPreview({
    required this.reference,
    required this.activityId,
    required this.amount,
    required this.createdAt,
    required this.expiresAt,
    this.status = 'pending',
    this.customQrPayload,
    this.qrImageUrl,
    this.paymentEnvironment,
  });
  final String reference, activityId, status;
  final int amount;
  final DateTime createdAt, expiresAt;
  final String? customQrPayload;
  final String? qrImageUrl, paymentEnvironment;

  bool expired(DateTime now) => !now.isBefore(expiresAt);
  bool get confirmed => status == 'demo_confirmed' || status == 'paid';

  String get qrPayload =>
      customQrPayload ??
      (paymentEnvironment != null
          ? ''
          : jsonEncode({
              'test_only': true,
              'purpose': 'checkout-preview',
              'reference': reference,
              'amount': amount,
            }));

  factory CheckoutPreview.fromJson(Map<String, dynamic> j) => CheckoutPreview(
    reference: j['reference'] as String,
    activityId: j['activityId'] as String,
    amount: j['amount'] as int,
    status: j['status'] as String,
    createdAt: DateTime.parse(j['createdAt'] as String),
    expiresAt: DateTime.parse(j['expiresAt'] as String),
    customQrPayload: j['qrPayload'] as String?,
    qrImageUrl: j['qrImageUrl'] as String?,
    paymentEnvironment: j['paymentEnvironment'] as String?,
  );
  Map<String, dynamic> toJson() => {
    'reference': reference,
    'activityId': activityId,
    'amount': amount,
    'status': status,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    if (qrImageUrl != null) 'qrImageUrl': qrImageUrl,
    if (paymentEnvironment != null) 'paymentEnvironment': paymentEnvironment,
    if (customQrPayload != null) 'qrPayload': customQrPayload,
  };
}
