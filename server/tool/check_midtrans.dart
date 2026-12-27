import 'dart:convert';
import 'dart:io';

import 'package:klik_server/midtrans.dart';

void check(bool value, String label) {
  if (!value) throw StateError(label);
  stdout.writeln('PASS $label');
}

Future<void> rejects(Future<dynamic> Function() action, String label) async {
  try {
    await action();
  } on PaymentError {
    check(true, label);
    return;
  }
  throw StateError('Expected rejection: $label');
}

Future<void> main(List<String> args) async {
  final response = <String, dynamic>{
    'order_id': 'test',
    'gross_amount': '35000.00',
    'currency': 'IDR',
    'payment_type': 'qris',
    'transaction_status': 'settlement',
    'status_code': '200',
    'fraud_status': 'accept',
  };
  check(
    verifiedQrisStatus(response, 'test', 35000) == 'paid',
    'settlement verified',
  );
  for (final entry in {
    'pending': 'pending',
    'expire': 'expired',
    'cancel': 'cancelled',
    'deny': 'failed',
  }.entries) {
    check(
      verifiedQrisStatus(
            {...response, 'transaction_status': entry.key},
            'test',
            35000,
          ) ==
          entry.value,
      'status ${entry.key}',
    );
  }
  for (final change in [
    {'order_id': 'another'},
    {'gross_amount': '35000.01'},
    {'gross_amount': '35001'},
    {'currency': 'USD'},
    {'payment_type': 'credit_card'},
    {'transaction_status': 'capture'},
    {'fraud_status': 'deny'},
    {'status_code': '201'},
  ]) {
    await rejects(
      () async => verifiedQrisStatus({...response, ...change}, 'test', 35000),
      'reject $change',
    );
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var correctCharge = false;
  server.listen((request) async {
    request.response.headers.contentType = ContentType.json;
    if (request.uri.path == '/v2/charge') {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      correctCharge =
          body['payment_type'] == 'qris' &&
          body['custom_expiry']['expiry_duration'] == 15 &&
          body['transaction_details']['gross_amount'] == 35000 &&
          request.headers.value('authorization') ==
              'Basic ${base64Encode(utf8.encode('sandbox-key:'))}';
      request.response.write(
        jsonEncode({
          ...response,
          'status_code': '201',
          'transaction_status': 'pending',
          'qr_string': 'gateway-qr',
        }),
      );
    } else if (request.uri.path.contains('missing')) {
      request.response.statusCode = 404;
      request.response.write('{"status_code":"404"}');
    } else if (request.uri.path.contains('invalid')) {
      request.response.statusCode = 401;
      request.response.write('{}');
    } else {
      request.response.write(jsonEncode(response));
    }
    await request.response.close();
  });
  final gateway = MidtransClient(
    'sandbox-key',
    baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
  );
  try {
    final order = await gateway.charge('test', 35000);
    check(
      correctCharge && order['qr_string'] == 'gateway-qr',
      'authenticated QRIS charge and explicit expiry',
    );
    check(
      await gateway.status('missing') == null,
      'missing order can be recovered',
    );
    check(
      (await gateway.status('test'))!['transaction_status'] == 'settlement',
      'status request',
    );
    await rejects(
      () => gateway.status('invalid'),
      'invalid credentials never succeed',
    );
    await rejects(
      () => MidtransClient('').status('test'),
      'missing key never generates a QR',
    );
  } finally {
    await server.close(force: true);
  }
  if (args.contains('--sandbox')) {
    final config =
        jsonDecode(File('config.local.json').readAsStringSync()) as Map;
    check(config['MIDTRANS_IS_PRODUCTION'] != true, 'Sandbox environment');
    final live = MidtransClient(config['MIDTRANS_SERVER_KEY'] as String? ?? '');
    check(
      await live.status(
            'klik-connectivity-check-${DateTime.now().millisecondsSinceEpoch}',
          ) ==
          null,
      'Sandbox API reachable with configured credentials (no charge created)',
    );
  }
}
