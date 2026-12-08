import 'dart:async';
import 'dart:convert';
import 'dart:io';

class PaymentError implements Exception {
  const PaymentError(this.message, [this.status = 502]);
  final String message;
  final int status;
}

class MidtransClient {
  MidtransClient(
    this.serverKey, {
    this.production = false,
    Uri? baseUrl,
    this.timeout = const Duration(seconds: 15),
  }) : baseUrl =
           baseUrl ??
           Uri.parse(
             production
                 ? 'https://api.midtrans.com'
                 : 'https://api.sandbox.midtrans.com',
           );
  final String serverKey;
  final bool production;
  final Uri baseUrl;
  final Duration timeout;

  Future<Map<String, dynamic>?> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (serverKey.trim().isEmpty) {
      throw const PaymentError('Server Key Midtrans belum dikonfigurasi.', 503);
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      return await (() async {
        final req = await client.openUrl(
          body == null ? 'GET' : 'POST',
          baseUrl.resolve(path),
        );
        req.headers.set(
          'authorization',
          'Basic ${base64Encode(utf8.encode('$serverKey:'))}',
        );
        req.headers.set('accept', 'application/json');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final raw = await res.transform(utf8.decoder).join();
        if (res.statusCode == 404 && body == null) return null;
        if (res.statusCode == 401 || res.statusCode == 403) {
          throw const PaymentError(
            'Kredensial atau izin Core API Midtrans tidak valid.',
            503,
          );
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw const PaymentError(
            'Midtrans belum dapat memproses transaksi. Coba lagi.',
          );
        }
        final data = jsonDecode(raw) as Map<String, dynamic>;
        if (data['status_code'] == '404' && body == null) return null;
        if (!['200', '201', '202'].contains(data['status_code']?.toString())) {
          throw const PaymentError(
            'Permintaan ditolak Midtrans. Periksa konfigurasi Sandbox.',
          );
        }
        return data;
      })().timeout(timeout);
    } on PaymentError {
      rethrow;
    } on TimeoutException {
      throw const PaymentError(
        'Midtrans belum merespons. Coba periksa pembayaran kembali.',
        504,
      );
    } catch (_) {
      throw const PaymentError('Tidak dapat menghubungi Midtrans. Coba lagi.');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>?> status(String reference) =>
      request('/v2/${Uri.encodeComponent(reference)}/status');

  Future<Map<String, dynamic>> charge(String reference, int amount) async =>
      (await request(
        '/v2/charge',
        body: {
          'payment_type': 'qris',
          'qris': {'acquirer': 'gopay'},
          'transaction_details': {
            'order_id': reference,
            'gross_amount': amount,
          },
          'custom_expiry': {'expiry_duration': 15, 'unit': 'minute'},
        },
      ))!;
}

// Only responses fetched directly from Midtrans may be passed here.
String verifiedQrisStatus(
  Map<String, dynamic> response,
  String reference,
  int amount,
) {
  final gross = response['gross_amount']?.toString() ?? '';
  final parts = gross.split('.');
  final validAmount =
      parts.length <= 2 &&
      int.tryParse(parts.first) == amount &&
      (parts.length == 1 || RegExp(r'^0+$').hasMatch(parts[1]));
  if (response['order_id'] != reference ||
      !validAmount ||
      response['payment_type'] != 'qris' ||
      response['currency'] != 'IDR') {
    throw const PaymentError(
      'Data transaksi Midtrans tidak cocok dengan pesanan.',
    );
  }
  switch (response['transaction_status']) {
    case 'settlement':
      if (response['status_code']?.toString() != '200' ||
          (response['fraud_status'] != null &&
              response['fraud_status'] != 'accept')) {
        throw const PaymentError(
          'Pembayaran belum terverifikasi oleh Midtrans.',
        );
      }
      return 'paid';
    case 'pending':
      return 'pending';
    case 'expire':
      return 'expired';
    case 'cancel':
      return 'cancelled';
    case 'deny':
      return 'failed';
    default:
      throw const PaymentError(
        'Status transaksi perlu diperiksa di dashboard Midtrans.',
      );
  }
}

String? midtransQrImage(Map<String, dynamic> response) {
  for (final action in (response['actions'] as List? ?? [])) {
    if (action is Map && action['name'] == 'generate-qr-code') {
      final uri = Uri.tryParse(action['url']?.toString() ?? '');
      if (uri != null &&
          uri.scheme == 'https' &&
          ['api.midtrans.com', 'api.sandbox.midtrans.com'].contains(uri.host)) {
        return uri.toString();
      }
    }
  }
  return null;
}
