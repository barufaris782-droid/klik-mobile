import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:klik_mobile/data/models/ranked_match.dart';
import 'package:klik_mobile/data/providers/local_state.dart';
import 'package:klik_mobile/features/auth/data/auth_api_client.dart';
import 'package:klik_mobile/features/auth/logic/session_provider.dart';
import 'package:klik_mobile/features/events/logic/activity_rules.dart';
import 'package:klik_mobile/features/events/presentation/activity_detail_screen.dart';
import 'package:klik_mobile/features/payments/logic/checkout_rules.dart';
import 'package:klik_mobile/features/payments/presentation/checkout_screen.dart';
import 'package:klik_mobile/features/tanding/logic/match_rules.dart';
import 'package:klik_mobile/features/tanding/presentation/match_teams_screen.dart';
import 'package:klik_mobile/features/tanding/presentation/score_screen.dart';

import 'app_test.dart' show MemoryRepository;

const fixture = RankedMatch(
  teamA: MatchTeam(
    id: 'a',
    name: 'Tim Merah',
    captainId: 'captain-a',
    captainName: 'Ketua Merah',
  ),
  teamB: MatchTeam(
    id: 'b',
    name: 'Tim Biru',
    captainId: 'captain-b',
    captainName: 'Ketua Biru',
  ),
);

MemoryRepository repository({
  String role = 'admin',
  bool ranked = true,
  int price = 0,
  String? status,
}) {
  final repo = MemoryRepository();
  final data = repo.record;
  data['role'] = role;
  data['playerId'] = 'captain-a';
  data['activities'][0]['mode'] = ranked ? 'Berperingkat' : 'Kasual';
  data['activities'][0]['price'] = price;
  if (ranked) data['rankedMatches'] = {'test-room': fixture.toJson()};
  if (status != null) {
    final now = DateTime.now();
    data['activities'][0]['startsAt'] = now
        .subtract(const Duration(hours: 3))
        .toIso8601String();
    data['joined'] = ['test-room'];
    MatchRules.submit({...data, 'role': 'pemain'}, 'test-room', 5, 3, now);
    if (status != 'Menunggu konfirmasi') {
      MatchRules.submit(
        {...data, 'role': 'pemain', 'playerId': 'captain-b'},
        'test-room',
        status == 'Disahkan' ? 5 : 4,
        3,
        now,
      );
    }
  }
  return repo;
}

class AdminApi extends AuthApiClient {
  AdminApi() : super('http://unused.invalid');
  Map<String, dynamic>? sync;
  int checkoutRequests = 0;
  int syncRequests = 0;
  @override
  String? get token => 'admin-test-session';
  @override
  Future<Map<String, dynamic>?> fetchSync() async {
    syncRequests++;
    return sync == null
        ? null
        : jsonDecode(jsonEncode(sync)) as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> getCheckout(String id) async {
    checkoutRequests++;
    throw StateError('Admin must not open checkout');
  }
}

Future<ProviderContainer> show(
  WidgetTester tester,
  MemoryRepository repo,
  Widget screen, {
  AuthApiClient? api,
}) async {
  final container = ProviderContainer(
    overrides: [
      localRepositoryProvider.overrideWithValue(repo),
      if (api != null) authApiClientProvider.overrideWithValue(api),
    ],
  );
  addTearDown(container.dispose);
  await container.read(localStateProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  test('admin cannot join free or paid rooms, even with stale membership', () {
    for (final price in [0, 35000]) {
      final data = repository(price: price).record;
      final before = jsonEncode(data);
      expect(
        () => ActivityRules.join(
          data,
          'test-room',
          DateTime.now(),
          previewPaymentConfirmed: true,
        ),
        throwsStateError,
      );
      expect(
        () => CheckoutRules.open(data, 'test-room', DateTime.now()),
        throwsStateError,
      );
      expect(
        () => CheckoutRules.confirm(data, 'test-room', 'any', DateTime.now()),
        throwsStateError,
      );
      expect(
        () => CheckoutRules.applyServer(data, 'test-room', {}),
        throwsStateError,
      );
      expect(jsonEncode(data), before);
      data['joined'] = ['test-room'];
      expect(
        () => ActivityRules.join(data, 'test-room', DateTime.now()),
        throwsStateError,
      );
    }
  });

  test('admin cannot register a team or submit scores as an old captain', () {
    final data = repository(status: 'Menunggu konfirmasi').record;
    expect(MatchRules.isCaptain(data, 'test-room'), isFalse);
    expect(
      () => MatchRules.submit(data, 'test-room', 9, 0, DateTime.now()),
      throwsStateError,
    );
    expect(
      () => MatchRules.registerTeam(
        data,
        'test-room',
        'Tim Admin',
        DateTime.now(),
      ),
      throwsStateError,
    );
    expect(data['results']['test-room']['status'], 'Menunggu konfirmasi');
  });

  testWidgets(
    'admin detail has no join action for free, paid, or event activities',
    (tester) async {
      for (final price in [0, 35000]) {
        for (final kind in ['room', 'event']) {
          final repo = repository(ranked: false, price: price);
          repo.record['activities'][0]['kind'] = kind;
          await show(tester, repo, const ActivityDetailScreen(id: 'test-room'));
          expect(find.text('Gabung Ruang'), findsNothing);
          expect(find.text('Daftar Event'), findsNothing);
          expect(find.text('Input hasil pertandingan'), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    },
  );

  testWidgets(
    'admin sees final scores and both captain submissions without participant controls',
    (tester) async {
      await show(
        tester,
        repository(status: 'Disahkan'),
        const ActivityDetailScreen(id: 'test-room'),
      );
      await tester.scrollUntilVisible(
        find.text('Hasil akhir pertandingan'),
        400,
      );
      await tester.pumpAndSettle();
      expect(find.text('Disahkan'), findsOneWidget);
      expect(find.text('5 – 3'), findsOneWidget);
      expect(find.text('Ketua Merah (Tim Merah)\n5 – 3'), findsOneWidget);
      expect(find.text('Ketua Biru (Tim Biru)\n5 – 3'), findsOneWidget);
      expect(find.text('Gabung Ruang'), findsNothing);
      expect(find.text('Keluar dari kegiatan'), findsNothing);
      expect(find.text('Kamu sudah bergabung'), findsNothing);
      expect(find.text('Input hasil pertandingan'), findsNothing);
      expect(find.text('Perbarui skor saya'), findsNothing);
    },
  );

  testWidgets('pending and disputed scores are never presented as final', (
    tester,
  ) async {
    for (final status in ['Menunggu konfirmasi', 'Skor berbeda']) {
      await show(
        tester,
        repository(status: status),
        const ActivityDetailScreen(id: 'test-room'),
      );
      await tester.scrollUntilVisible(find.text(status), 400);
      await tester.pumpAndSettle();
      expect(find.text(status), findsOneWidget);
      expect(find.text('5 – 3'), findsNothing);
      expect(find.text('Disahkan'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'admin loads server results on entry and can refresh the result',
    (tester) async {
      final server = repository(status: 'Menunggu konfirmasi').record;
      final api = AdminApi()
        ..sync = {
          'activities': server['activities'],
          'rankedMatches': server['rankedMatches'],
          'results': server['results'],
        };
      final repo = repository();
      final container = await show(
        tester,
        repo,
        const ActivityDetailScreen(id: 'test-room'),
        api: api,
      );
      expect(api.syncRequests, 1);
      expect(
        container
            .read(localStateProvider)
            .requireValue['results']['test-room']['status'],
        'Menunggu konfirmasi',
      );
      final confirmed = repository(status: 'Disahkan').record;
      api.sync = {
        'activities': confirmed['activities'],
        'rankedMatches': confirmed['rankedMatches'],
        'results': confirmed['results'],
      };
      await tester.tap(find.byTooltip('Segarkan hasil pertandingan'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Disahkan'), 400);
      await tester.pumpAndSettle();
      expect(find.text('5 – 3'), findsOneWidget);
      expect(repo.record['results']['test-room']['status'], 'Disahkan');
      expect(api.syncRequests, 2);
    },
  );

  testWidgets('failed result refresh keeps the last known score visible', (
    tester,
  ) async {
    await show(
      tester,
      repository(status: 'Disahkan'),
      const ActivityDetailScreen(id: 'test-room'),
      api: AdminApi(),
    );
    await tester.scrollUntilVisible(
      find.text('Hasil terbaru belum dapat dimuat. Coba segarkan kembali.'),
      400,
    );
    await tester.pumpAndSettle();
    expect(find.text('Disahkan'), findsOneWidget);
    expect(find.text('5 – 3'), findsOneWidget);
  });

  testWidgets('empty ranked result explains that captains have not submitted', (
    tester,
  ) async {
    await show(
      tester,
      repository(),
      const ActivityDetailScreen(id: 'test-room'),
    );
    await tester.scrollUntilVisible(
      find.text('Belum ada hasil akhir. Menunggu skor dari ketua kedua tim.'),
      400,
    );
    expect(find.text('Disahkan'), findsNothing);
  });

  testWidgets('direct checkout and score links remain read only for admin', (
    tester,
  ) async {
    final api = AdminApi();
    await show(
      tester,
      repository(price: 35000),
      const CheckoutScreen(id: 'test-room'),
      api: api,
    );
    expect(find.text('Akses khusus pemain'), findsOneWidget);
    expect(api.checkoutRequests, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await show(
      tester,
      repository(status: 'Menunggu konfirmasi'),
      const ScoreScreen(id: 'test-room'),
    );
    expect(find.byType(TextFormField), findsNothing);
    expect(
      find.text(
        'Admin hanya dapat melihat hasil pertandingan. Skor diisi oleh ketua kedua tim.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    final repo = repository();
    repo.record['joined'] = ['test-room'];
    repo.record['rankedMatches']['test-room']['teamB'] = null;
    repo.record['playerId'] = 'another-player';
    await show(tester, repo, const MatchTeamsScreen(id: 'test-room'));
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Daftarkan tim saya'), findsNothing);
  });

  testWidgets('players keep the join action and captain score input', (
    tester,
  ) async {
    await show(
      tester,
      repository(role: 'pemain', ranked: false),
      const ActivityDetailScreen(id: 'test-room'),
    );
    await tester.scrollUntilVisible(find.text('Gabung Ruang'), 400);
    expect(find.text('Gabung Ruang'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await show(
      tester,
      repository(role: 'pemain', status: 'Menunggu konfirmasi'),
      const ActivityDetailScreen(id: 'test-room'),
    );
    await tester.scrollUntilVisible(find.text('Perbarui skor saya'), 400);
    expect(find.text('Perbarui skor saya'), findsOneWidget);
  });

  test('sync preserves unsent local results and their fixture', () async {
    final repo = repository(status: 'Disahkan');
    final container = ProviderContainer(
      overrides: [localRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await container.read(localStateProvider.future);
    final incomplete = fixture.toJson()..['teamB'] = null;
    await container.read(localStateProvider.notifier).syncWithServer({
      'rankedMatches': {'test-room': incomplete},
      'results': {},
    });
    expect(repo.record['results']['test-room']['status'], 'Disahkan');
    expect(RankedMatch.read(repo.record, 'test-room')!.ready, isTrue);
  });
}
