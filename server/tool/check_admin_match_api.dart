// Run from server/: dart run tool/check_admin_match_api.dart
// Uses temporary fixtures and a separate API process; no payment is created.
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
  final file = File('config.local.json').existsSync()
      ? File('config.local.json')
      : File('config.json');
  final config = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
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
  final temp = await Directory.systemTemp.createTemp('klik-admin-match-');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  final suffix = DateTime.now().microsecondsSinceEpoch.toString();
  final userIds = <int>[];
  final playerIds = <String>[];
  final teamIds = <String>[];
  final activityIds = <String>[];
  Process? server;
  try {
    await File('${temp.path}/config.local.json')
        .writeAsString(jsonEncode({...config, 'PORT': 0}));
    server = await Process.start(Platform.resolvedExecutable, [
      File('bin/server.dart').absolute.path,
    ], workingDirectory: temp.path);
    final ready = Completer<int>();
    server.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final match = RegExp(r'http://localhost:(\d+)').firstMatch(line);
          if (match != null && !ready.isCompleted) {
            ready.complete(int.parse(match[1]!));
          }
        });
    server.stderr.transform(utf8.decoder).listen((_) {});
    unawaited(
      server.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(StateError('Test API exited with code $code'));
        }
      }),
    );
    final port = await ready.future.timeout(const Duration(seconds: 30));
    final secret = SecretKey(
      config['JWT_SECRET'] as String? ?? 'klik-dev-secret-change-me',
    );
    final tokens = <String>[];
    for (final role in ['admin', 'pemain', 'pemain']) {
      final rows = await db.execute(
        Sql.named(
          "INSERT INTO users (email,password,display_name,role) VALUES (@email,'test-login-disabled','Uji Skor Admin',@role) RETURNING id",
        ),
        parameters: {
          'email': 'admin-match-$suffix-${userIds.length}@example.invalid',
          'role': role,
        },
      );
      final id = rows.first.toColumnMap()['id'] as int;
      userIds.add(id);
      tokens.add(
        JWT({'sub': id}).sign(secret, expiresIn: const Duration(minutes: 5)),
      );
      final player = 'admin-match-$suffix-${userIds.length}';
      playerIds.add(player);
      await db.execute(
        Sql.named(
          "INSERT INTO players (id,name,handle,sport,city,level,initials,user_id) VALUES (@id,'Ketua Uji',@handle,'Futsal','Bogor','Menengah','KU',@uid)",
        ),
        parameters: {'id': player, 'handle': '@$player', 'uid': id},
      );
    }
    for (var i = 1; i <= 2; i++) {
      final team = 'team-admin-match-$suffix-$i';
      teamIds.add(team);
      await db.execute(
        Sql.named(
          'INSERT INTO teams (id,name,captain_id,captain_name) VALUES (@id,@name,@captain,@name)',
        ),
        parameters: {'id': team, 'name': 'Tim Uji $i', 'captain': playerIds[i]},
      );
    }
    for (final ended in [false, true]) {
      final id = 'admin-match-$suffix-$ended';
      activityIds.add(id);
      await db.execute(
        Sql.named(
          "INSERT INTO activities (id,kind,title,sport,venue,city,mode,starts_at,duration_minutes,capacity,occupied,price,owner) VALUES (@id,'room','Uji Detail Admin','Futsal','Lapangan Uji','Bogor','Berperingkat',@starts,120,10,0,@price,'Pengujian')",
        ),
        parameters: {
          'id': id,
          'starts': DateTime.now().toUtc().add(
            Duration(hours: ended ? -3 : 24),
          ),
          'price': ended ? 0 : 35000,
        },
      );
    }
    final future = activityIds[0], ended = activityIds[1];
    await db.execute(
      Sql.named(
        'INSERT INTO ranked_matches (activity_id,team_a_id,team_b_id) VALUES (@id,@a,@b)',
      ),
      parameters: {'id': ended, 'a': teamIds[0], 'b': teamIds[1]},
    );

    Future<dynamic> api(
      String path,
      String token, {
      Object? body,
      int expected = 200,
    }) async {
      final request = await client.openUrl(
        body == null ? 'GET' : 'POST',
        Uri.parse('http://localhost:$port/api/$path'),
      );
      request.headers.set('authorization', 'Bearer $token');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      final result = jsonDecode(await response.transform(utf8.decoder).join());
      check(response.statusCode == expected, '$path returns HTTP $expected');
      return result;
    }

    await api('activities/$future/join', tokens[0], body: {}, expected: 403);
    await api('checkout/$future', tokens[0], expected: 403);
    await api(
      'matches/$ended/teams',
      tokens[0],
      body: {'name': 'Tim Admin'},
      expected: 403,
    );
    await api(
      'matches/$ended/score',
      tokens[0],
      body: {'scoreA': 9, 'scoreB': 0},
      expected: 403,
    );
    await db.execute(
      Sql.named('UPDATE activities SET price = 0 WHERE id = @id'),
      parameters: {'id': future},
    );
    await api('activities/$future/join', tokens[0], body: {}, expected: 403);
    final pending = await api(
      'matches/$ended/score',
      tokens[1],
      body: {'scoreA': 5, 'scoreB': 3},
    ) as Map;
    check(
      pending['status'] == 'Menunggu konfirmasi',
      'one captain does not finalize the result',
    );
    final confirmed = await api(
      'matches/$ended/score',
      tokens[2],
      body: {'scoreA': 5, 'scoreB': 3},
    ) as Map;
    check(
      confirmed['status'] == 'Disahkan',
      'matching captain scores finalize the result',
    );
    final result = await api('matches/$ended/result', tokens[0]) as Map;
    check(
      result['status'] == 'Disahkan' &&
          result['own'] == 5 &&
          result['other'] == 3,
      'admin can read the final score',
    );
    check(
      (result['submissions'] as Map).length == 2,
      'admin can read both captain submissions',
    );
    final sync = await api('sync', tokens[0]) as Map;
    check(
      sync['results'][ended]['status'] == 'Disahkan' &&
          sync['rankedMatches'][ended]['teamB']['name'] == 'Tim Uji 2',
      'admin sync includes the final result and both teams',
    );
    final participants = await db.execute(
      Sql.named('SELECT id FROM activity_participants WHERE user_id = @uid'),
      parameters: {'uid': userIds[0]},
    );
    check(participants.isEmpty, 'admin is never enrolled');
    final payments = await db.execute(
      Sql.named('SELECT id FROM checkout_previews WHERE user_id = @uid'),
      parameters: {'uid': userIds[0]},
    );
    check(payments.isEmpty, 'admin is never charged');
  } finally {
    server?.kill();
    if (server != null) await server.exitCode;
    for (final id in activityIds) {
      await db.execute(
        Sql.named('DELETE FROM activities WHERE id = @id'),
        parameters: {'id': id},
      );
    }
    for (final id in teamIds) {
      await db.execute(
        Sql.named('DELETE FROM teams WHERE id = @id'),
        parameters: {'id': id},
      );
    }
    for (final id in playerIds) {
      await db.execute(
        Sql.named('DELETE FROM players WHERE id = @id'),
        parameters: {'id': id},
      );
    }
    for (final id in userIds) {
      await db.execute(
        Sql.named('DELETE FROM users WHERE id = @id'),
        parameters: {'id': id},
      );
    }
    client.close(force: true);
    await db.close();
    await temp.delete(recursive: true);
    stdout.writeln('Temporary match fixtures and API process removed.');
  }
}
