// Run from server/: dart run tool/check_owner_venues_api.dart
// Starts an isolated API process and removes all temporary fixtures afterwards.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:postgres/postgres.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
  stdout.writeln('PASS $message');
}

Future<void> main() async {
  final configFile = File('config.local.json').existsSync()
      ? File('config.local.json')
      : File('config.json');
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  final db = await Connection.open(
    Endpoint(
      host: config['DB_HOST'] as String? ?? 'localhost',
      port: config['DB_PORT'] as int? ?? 5432,
      database: config['DB_NAME'] as String? ?? 'klik_db',
      username: config['DB_USERNAME'] as String? ?? 'postgres',
      password: config['DB_PASSWORD'] as String? ?? '',
    ),
    settings: const ConnectionSettings(sslMode: SslMode.disable),
  );
  final temp = await Directory.systemTemp.createTemp('klik-owner-api-');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  final userIds = <int>[];
  Process? server;
  final suffix = DateTime.now().microsecondsSinceEpoch.toString();
  try {
    await File('${temp.path}/config.local.json')
        .writeAsString(jsonEncode({...config, 'PORT': 0}));
    server = await Process.start(Platform.resolvedExecutable, [
      File('bin/server.dart').absolute.path,
    ], workingDirectory: temp.path);
    final portReady = Completer<int>();
    server.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final port = RegExp(r'http://localhost:(\d+)').firstMatch(line);
          if (port != null && !portReady.isCompleted) {
            portReady.complete(int.parse(port[1]!));
          }
        });
    server.stderr.transform(utf8.decoder).listen((_) {});
    unawaited(
      server.exitCode.then((code) {
        if (!portReady.isCompleted) {
          portReady.completeError(
            StateError('Test API exited with code $code'),
          );
        }
      }),
    );
    final port = await portReady.future.timeout(const Duration(seconds: 30));
    final secret = SecretKey(
      config['JWT_SECRET'] as String? ?? 'klik-dev-secret-change-me',
    );
    final tokens = <String>[];
    for (final role in ['pemilik', 'pemilik', 'pemain']) {
      final rows = await db.execute(
        Sql.named(
          'INSERT INTO users (email, password, display_name, role) VALUES (@email, @password, @name, @role) RETURNING id',
        ),
        parameters: {
          'email': 'owner-test-$suffix-${userIds.length}@example.invalid',
          'password': 'test-login-disabled',
          'name': 'Uji Lapangan',
          'role': role,
        },
      );
      final id = rows.first.toColumnMap()['id'] as int;
      userIds.add(id);
      tokens.add(
        JWT({'sub': id}).sign(secret, expiresIn: const Duration(minutes: 5)),
      );
    }

    Future<dynamic> api(
      String path, {
      String? token,
      Object? body,
      int expected = 200,
    }) async {
      final request = await client.openUrl(
        body == null ? 'GET' : 'POST',
        Uri.parse('http://localhost:$port/api/$path'),
      );
      if (token != null) request.headers.set('authorization', 'Bearer $token');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      final data = jsonDecode(await response.transform(utf8.decoder).join());
      check(response.statusCode == expected, '$path returns HTTP $expected');
      return data;
    }

    final input = {
      'name': 'Uji Lapangan A $suffix',
      'sport': 'Futsal',
      'address': 'Bogor',
      'description': 'Lapangan uji',
    };
    await api('owner/venues', expected: 401);
    await api('owner/venues', body: input, expected: 401);
    await api('owner/venues', token: tokens[2], expected: 403);
    await api('owner/venues', token: tokens[2], body: input, expected: 403);
    await api('venues', token: tokens[2], body: input, expected: 403);
    final a = await api(
      'owner/venues',
      token: tokens[0],
      body: {...input, 'owner_user_id': userIds[1]},
      expected: 201,
    ) as Map;
    check(
      a['owner_user_id'] == userIds[0],
      'ownership comes from authenticated account',
    );
    final b = await api(
      'owner/venues',
      token: tokens[0],
      body: {...input, 'name': 'Uji Lapangan B $suffix'},
      expected: 201,
    ) as Map;
    check(a['id'] != b['id'], 'one owner can create multiple separate venues');
    final own = await api('owner/venues', token: tokens[0]) as Map;
    check(
      (own['venues'] as List).length == 2,
      'both venues are persisted and listed',
    );
    final other = await api('owner/venues', token: tokens[1]) as Map;
    check(
      (other['venues'] as List).isEmpty,
      'another owner cannot see these venues',
    );
    await api('owner/venues', token: tokens[0], body: input, expected: 409);
    await api(
      'owner/venues',
      token: tokens[0],
      body: {...input, 'name': '   '},
      expected: 400,
    );
    await api(
      'owner/venues',
      token: tokens[0],
      body: {...input, 'sport': 'Unknown'},
      expected: 400,
    );
    await api(
      'owner/venues',
      token: tokens[0],
      body: {...input, 'address': 123},
      expected: 400,
    );
    await api('owner/venues', token: tokens[0], body: [], expected: 400);
    final catalog = await api('venues') as List;
    check(
      catalog.any((v) => v['id'] == a['id']) &&
          catalog.any((v) => v['id'] == b['id']),
      'new venues are available in public catalog',
    );
  } finally {
    server?.kill();
    if (server != null) await server.exitCode;
    for (final id in userIds) {
      await db.execute(
        Sql.named('DELETE FROM venues WHERE owner_user_id = @id'),
        parameters: {'id': id},
      );
      await db.execute(
        Sql.named('DELETE FROM users WHERE id = @id'),
        parameters: {'id': id},
      );
    }
    client.close(force: true);
    await db.close();
    await temp.delete(recursive: true);
    stdout.writeln('Temporary owner fixtures and API process removed.');
  }
}
