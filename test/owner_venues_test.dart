import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:klik_mobile/data/providers/local_state.dart';
import 'package:klik_mobile/features/auth/data/auth_api_client.dart';
import 'package:klik_mobile/features/auth/logic/session_provider.dart';
import 'package:klik_mobile/features/venues/presentation/owner_dashboard_screen.dart';

import 'app_test.dart' show MemoryRepository;

Map<String, dynamic> venue(int id, String name) => {
  'id': id,
  'name': name,
  'sport': 'Futsal',
  'address': 'Jl. Olahraga, Bogor',
  'description': 'Lapangan indoor',
  'owner_user_id': 7,
};

class OwnerApi extends AuthApiClient {
  OwnerApi() : super('http://unused.invalid');
  final venues = <Map<String, dynamic>>[];
  int creates = 0;
  bool failLoad = false;
  bool failCreate = false;

  @override
  Future<List<Map<String, dynamic>>> getOwnerVenues() async {
    if (failLoad) throw StateError('Server tidak tersedia');
    return venues.map((v) => Map<String, dynamic>.from(v)).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> getOwnerBookings() async => [];

  @override
  Future<Map<String, dynamic>> createOwnerVenue({
    required String name,
    required String sport,
    required String address,
    String description = '',
  }) async {
    creates++;
    if (failCreate) {
      throw StateError('Lapangan dengan nama itu sudah terdaftar.');
    }
    final created = {
      ...venue(100 + creates, name),
      'sport': sport,
      'address': address,
      'description': description,
    };
    venues.add(created);
    return created;
  }
}

Future<MemoryRepository> openDashboard(
  WidgetTester tester,
  OwnerApi api,
) async {
  final repository = MemoryRepository();
  repository.record['venues'] = [venue(1, 'Lapangan pemilik lain')];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localRepositoryProvider.overrideWithValue(repository),
        authApiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: OwnerDashboardScreen()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Lapangan Saya'));
  await tester.pumpAndSettle();
  return repository;
}

Future<void> fillVenue(WidgetTester tester, String name) async {
  await tester.tap(find.text('Tambah Lapangan'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField).at(0), name);
  await tester.enterText(
    find.byType(TextFormField).at(1),
    'Jl. Lapangan Baru, Bogor',
  );
  await tester.ensureVisible(find.text('Simpan Lapangan'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Simpan Lapangan'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows multiple owned venues without another owner catalog', (
    tester,
  ) async {
    final api = OwnerApi()
      ..venues.addAll([venue(2, 'Futsal A'), venue(3, 'Futsal B')]);
    await openDashboard(tester, api);
    expect(find.text('Futsal A'), findsOneWidget);
    expect(find.text('Futsal B'), findsOneWidget);
    expect(find.text('2 Lapangan'), findsOneWidget);
    expect(find.text('Lapangan pemilik lain'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty owner does not fall back to public venues', (
    tester,
  ) async {
    await openDashboard(tester, OwnerApi());
    expect(find.text('0 Lapangan'), findsOneWidget);
    expect(find.text('Belum ada lapangan milik Anda'), findsOneWidget);
    expect(find.text('Lapangan pemilik lain'), findsNothing);
    expect(find.text('Tambah Lapangan'), findsOneWidget);
  });

  testWidgets('adds multiple venues and preserves them after reloading', (
    tester,
  ) async {
    final api = OwnerApi();
    final repository = await openDashboard(tester, api);
    await fillVenue(tester, '  Lapangan A  ');
    expect(find.text('Lapangan A'), findsOneWidget);
    await fillVenue(tester, 'Lapangan B');
    expect(api.creates, 2);
    expect(find.text('2 Lapangan'), findsOneWidget);
    expect(find.text('Lapangan A'), findsOneWidget);
    expect(find.text('Lapangan B'), findsOneWidget);
    expect(
      (repository.record['venues'] as List).map((v) => v['name']),
      containsAll(['Lapangan A', 'Lapangan B', 'Lapangan pemilik lain']),
    );
    await tester.tap(find.byTooltip('Segarkan'));
    await tester.pumpAndSettle();
    expect(find.text('2 Lapangan'), findsOneWidget);
    expect((repository.record['venues'] as List).length, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'validates required fields and retains inputs after server rejection',
    (tester) async {
      final api = OwnerApi()..failCreate = true;
      await openDashboard(tester, api);
      await tester.tap(find.text('Tambah Lapangan'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Simpan Lapangan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan Lapangan'));
      await tester.pumpAndSettle();
      expect(api.creates, 0);
      expect(find.text('Nama lapangan wajib diisi.'), findsOneWidget);
      expect(find.text('Alamat lapangan wajib diisi.'), findsOneWidget);
      await tester.ensureVisible(find.byType(TextFormField).at(0));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Lapangan Duplikat',
      );
      await tester.ensureVisible(find.byType(TextFormField).at(1));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(1), 'Bogor');
      await tester.ensureVisible(find.text('Simpan Lapangan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan Lapangan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Lapangan dengan nama itu sudah terdaftar.'),
        findsOneWidget,
      );
      expect(find.text('Lapangan berhasil ditambahkan.'), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).at(0))
            .controller!
            .text,
        'Lapangan Duplikat',
      );
      expect(api.creates, 1);
    },
  );

  testWidgets('load failure is visible and can be retried', (tester) async {
    final api = OwnerApi()..failLoad = true;
    await openDashboard(tester, api);
    expect(
      find.textContaining('Gagal memuat data pemilik lapangan'),
      findsOneWidget,
    );
    expect(find.text('0 Lapangan'), findsNothing);
    api.failLoad = false;
    await tester.tap(find.text('Coba Lagi'));
    await tester.pumpAndSettle();
    expect(find.text('0 Lapangan'), findsOneWidget);
  });

  test('owner endpoints require a logged in session', () async {
    final api = AuthApiClient('http://unused.invalid');
    await expectLater(api.getOwnerVenues(), throwsStateError);
    await expectLater(
      api.createOwnerVenue(name: 'Futsal', sport: 'Futsal', address: 'Bogor'),
      throwsStateError,
    );
  });
}
