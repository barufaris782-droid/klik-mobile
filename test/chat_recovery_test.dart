import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:klik_mobile/data/providers/local_state.dart';
import 'package:klik_mobile/features/auth/data/auth_api_client.dart';
import 'package:klik_mobile/features/auth/logic/session_provider.dart';
import 'package:klik_mobile/features/auth/presentation/auth_screen.dart';
import 'package:klik_mobile/features/social/presentation/direct_chat_screen.dart';

import 'app_test.dart' show MemoryRepository;

class _Api extends AuthApiClient {
  _Api() : super('http://unused.invalid');
  bool offline = true;
  int sends = 0;
  String? recoveryEmail;
  String? recoveryCode;

  @override
  Future<Map<String, dynamic>?> fetchSync() async => null;

  @override
  Future<List<Map<String, dynamic>>> getDirectMessages(
    String targetPlayerId,
  ) async {
    if (offline) throw Exception('Offline');
    return [
      {'id': 1, 'message': 'Halo', 'isMe': false},
    ];
  }

  @override
  Future<Map<String, dynamic>?> sendDirectMessage(
    String targetPlayerId,
    String message,
  ) async {
    sends++;
    if (offline) return null;
    return {'id': 2, 'isMe': true, 'message': message};
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    recoveryEmail = email;
    if (offline) throw Exception('Email gagal dikirim');
  }

  @override
  Future<void> confirmPasswordReset(String token, String password) async {
    recoveryCode = token;
    throw Exception('Kode kedaluwarsa');
  }
}

void main() {
  late _Api api;
  late MemoryRepository repository;

  setUp(() {
    api = _Api();
    repository = MemoryRepository();
    repository.record['conversations'] = [
      {'playerId': 'p1', 'unreadCount': 1},
    ];
  });

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiClientProvider.overrideWithValue(api),
          localRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'chat retains history and draft on failure and marks read after loading',
    (tester) async {
      await show(
        tester,
        const DirectChatScreen(friendId: 'p1', friendName: 'Ayu'),
      );
      int unread() =>
          (repository.record['conversations'] as List).first['unreadCount']
              as int;
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(unread(), 1);
      api.offline = false;
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      expect(find.text('Halo'), findsOneWidget);
      expect(unread(), 0);
      api.offline = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('Halo'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Mabar?');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(
        find.textContaining('Pengiriman belum terkonfirmasi'),
        findsOneWidget,
      );
      expect(find.text('Mabar?'), findsOneWidget);
      api.offline = false;
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(api.sends, 2);
      expect(find.text('Mabar?'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'recovery waits for server acceptance and reports rejected codes',
    (tester) async {
      await show(tester, const AuthScreen(mode: 'reset'));
      await tester.enterText(find.byType(TextFormField), 'ayu@example.org');
      await tester.tap(find.text('Kirim email pemulihan'));
      await tester.pumpAndSettle();
      expect(api.recoveryEmail, 'ayu@example.org');
      expect(find.text('Email gagal dikirim'), findsOneWidget);
      expect(find.text('Kode pemulihan'), findsNothing);
      api.offline = false;
      await tester.tap(find.text('Kirim email pemulihan'));
      await tester.pumpAndSettle();
      final code = 'a' * 43;
      await tester.enterText(find.byType(TextFormField).first, code);
      await tester.enterText(find.byType(TextFormField).last, 'password-baru');
      await tester.tap(find.text('Simpan kata sandi baru'));
      await tester.pumpAndSettle();
      expect(api.recoveryCode, code);
      expect(find.text('Kode kedaluwarsa'), findsOneWidget);
    },
  );
}
