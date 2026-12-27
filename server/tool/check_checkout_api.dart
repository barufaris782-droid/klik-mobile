// Integration test: creates temporary database fixtures and real Sandbox orders.
// All database fixtures are removed and Sandbox orders cancelled in finally.
import 'dart:convert';
import 'dart:io';
import 'package:postgres/postgres.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:klik_server/midtrans.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  stdout.writeln('PASS $label');
}

Future<void> main() async {
  final config = jsonDecode(File('config.local.json').readAsStringSync()) as Map;
  if (config['MIDTRANS_IS_PRODUCTION'] != false) {
    throw StateError('This integration test requires explicit Sandbox configuration.');
  }
  final gateway = MidtransClient(config['MIDTRANS_SERVER_KEY'] as String);
  final db = await Connection.open(Endpoint(
    host: config['DB_HOST'] as String,
    port: config['DB_PORT'] as int,
    database: config['DB_NAME'] as String,
    username: config['DB_USERNAME'] as String,
    password: config['DB_PASSWORD'] as String,
  ), settings: const ConnectionSettings(sslMode: SslMode.disable));
  final client = HttpClient();
  final suffix = DateTime.now().microsecondsSinceEpoch.toString();
  int? uid;
  final activities = <String>[];
  final references = <String>[];
  Future<Map<String, dynamic>> api(String path, String token, {bool post = false, int expected = 200}) async {
    final request = await client.openUrl(post ? 'POST' : 'GET', Uri.parse('http://localhost:${config['PORT'] ?? 8080}/api/checkout/$path'));
    request.headers.set('authorization', 'Bearer $token');
    final response = await request.close();
    final body = jsonDecode(await utf8.decoder.bind(response).join()) as Map<String, dynamic>;
    if (response.statusCode != expected) throw StateError('Checkout API HTTP ${response.statusCode}: ${body['error']}');
    return body;
  }
  try {
    final users = await db.execute(Sql.named("INSERT INTO users (email,password,display_name) VALUES (@email,'integration-test-disabled','Uji QRIS Sementara') RETURNING id"), parameters: {'email': 'qris-test-$suffix@example.invalid'});
    uid = users.first.toColumnMap()['id'] as int;
    final secret = SecretKey(config['JWT_SECRET'] as String? ?? 'klik-dev-secret-change-me');
    final token = JWT({'sub': uid}).sign(secret, expiresIn: const Duration(minutes: 5));
    final otherToken = JWT({'sub': -1}).sign(secret, expiresIn: const Duration(minutes: 5));
    for (final price in [17000, 42000]) {
      final id = 'qris-test-$suffix-$price';
      activities.add(id);
      await db.execute(Sql.named("INSERT INTO activities (id,kind,title,sport,venue,city,mode,starts_at,capacity,occupied,price,owner) VALUES (@id,'room','Uji QRIS Sementara','Futsal','Lapangan Uji','Bogor','Kasual',@starts,10,0,@price,'Pengujian')"), parameters: {'id': id, 'starts': DateTime.now().toUtc().add(const Duration(days: 1)), 'price': price});
      final order = await api(id, token);
      final reference = order['reference'] as String;
      references.add(reference);
      check(order['amount'] == price && order['activityId'] == id, 'activity price Rp$price returned by checkout');
      check(order['paymentEnvironment'] == 'sandbox', 'Sandbox response contract');
      check((order['qrPayload'] as String?)?.isNotEmpty == true || (order['qrImageUrl'] as String?)?.isNotEmpty == true, 'QR supplied by Midtrans');
      final midtrans = (await gateway.status(reference))!;
      check(verifiedQrisStatus(midtrans, reference, price) == 'pending', 'Midtrans gross_amount matches Rp$price');
      final reopened = await api(id, token);
      check(reopened['reference'] == reference, 'reopening reuses same order');
      final confirmation = await api('$reference/confirm', token, post: true);
      check(confirmation['status'] == 'pending' && confirmation['success'] == false, 'unpaid confirmation stays pending');
      await api('$reference/status', otherToken, expected: 404);
      stdout.writeln('PASS another account cannot read this payment');
      final participants = await db.execute(Sql.named('SELECT id FROM activity_participants WHERE activity_id = @id'), parameters: {'id': id});
      check(participants.isEmpty, 'unpaid user is not enrolled');
    }
  } finally {
    for (final reference in references) {
      try { await gateway.request('/v2/${Uri.encodeComponent(reference)}/cancel', body: {}); }
      on PaymentError catch (error) { stdout.writeln('Sandbox cancellation: ${error.message}'); }
    }
    for (final id in activities) {
      await db.execute(Sql.named('DELETE FROM activities WHERE id = @id'), parameters: {'id': id});
    }
    if (uid != null) await db.execute(Sql.named('DELETE FROM users WHERE id = @uid'), parameters: {'uid': uid});
    client.close(force: true);
    await db.close();
    stdout.writeln('Temporary database fixtures removed.');
  }
}
