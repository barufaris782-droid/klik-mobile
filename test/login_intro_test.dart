import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:klik_mobile/app.dart';
import 'package:klik_mobile/core/routes/app_router.dart';
import 'package:klik_mobile/data/providers/local_state.dart';
import 'package:klik_mobile/features/auth/presentation/auth_screen.dart';
import 'package:klik_mobile/features/auth/presentation/login_intro_screen.dart';

import 'app_test.dart' show MemoryRepository;

const captureKey = ValueKey('intro-capture');

Future<void> loadLogo(WidgetTester tester) async {
  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage(LoginIntroScreen.logoAsset),
      tester.element(find.byType(LoginIntroScreen)),
    );
  });
  await tester.pump();
  await tester.pump();
}

Future<void> capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(captureKey),
  );
  await tester.runAsync(() async {
    final rendered = await boundary.toImage(pixelRatio: 1);
    final bytes = (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
    final file = File('build/review/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes.buffer.asUint8List());
    rendered.dispose();
  });
}

double logoOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(find.byKey(const ValueKey('login-intro-logo')))
    .opacity
    .value;

Future<void> intro(
  WidgetTester tester,
  VoidCallback onComplete, {
  bool reduceMotion = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(disableAnimations: reduceMotion),
        child: RepaintBoundary(
          key: captureKey,
          child: LoginIntroScreen(onComplete: onComplete),
        ),
      ),
    ),
  );
  await loadLogo(tester);
}

void main() {
  testWidgets('matches both Figma states and completes after reveal and hold', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final font = FontLoader('Inter')
        ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
      await font.load();
    });
    var completed = 0;
    await intro(tester, () => completed++);
    expect(logoOpacity(tester), .2);
    expect(
      tester.getRect(find.byKey(const ValueKey('login-intro-logo'))),
      const Rect.fromLTWH(71, 270, 260, 260),
    );
    expect(find.text('Siap untuk main bareng.'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Siap untuk main bareng.')).dy, 543);
    expect(
      tester.widget<Image>(find.byType(Image)).image,
      const AssetImage(LoginIntroScreen.logoAsset),
    );
    await capture(tester, 'login-intro-01');
    await tester.pump(const Duration(milliseconds: 450));
    expect(logoOpacity(tester), greaterThan(.2));
    expect(logoOpacity(tester), lessThan(1));
    expect(completed, 0);
    await tester.pump(const Duration(milliseconds: 450));
    expect(logoOpacity(tester), 1);
    expect(completed, 0);
    await capture(tester, 'login-intro-02');
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(LoginIntroScreen.holdDuration);
    expect(completed, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(completed, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows the ready logo and enters login promptly', (
    tester,
  ) async {
    var completed = 0;
    await intro(tester, () => completed++, reduceMotion: true);
    expect(logoOpacity(tester), 1);
    await tester.pump(const Duration(milliseconds: 200));
    expect(completed, 1);
  });

  testWidgets('leaving during the animation or hold cancels navigation', (
    tester,
  ) async {
    var completed = 0;
    for (final elapsed in [
      const Duration(milliseconds: 300),
      LoginIntroScreen.revealDuration,
    ]) {
      await intro(tester, () => completed++);
      await tester.pump(elapsed);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    }
    expect(completed, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('small screen and enlarged text remain visible', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await intro(tester, () {});
    await tester.pump(LoginIntroScreen.revealDuration);
    await capture(tester, 'login-intro-small-text-200');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(LoginIntroScreen.holdDuration);
  });

  testWidgets(
    'new app launch shows intro then login without returning to intro',
    (tester) async {
      final repository = MemoryRepository(onboarded: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [localRepositoryProvider.overrideWithValue(repository)],
          child: const KlikApp(),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(LoginIntroScreen), findsOneWidget);
      await loadLogo(tester);
      await tester.pump(LoginIntroScreen.revealDuration);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(LoginIntroScreen.holdDuration);
      await tester.pumpAndSettle();
      expect(find.byType(LoginIntroScreen), findsNothing);
      expect(find.byType(AuthScreen), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(KlikApp)),
      );
      final router = container.read(appRouterProvider);
      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(router.canPop(), isFalse);
      expect(repository.record['onboarded'], isFalse);
      router.go('/welcome');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Masuk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Masuk'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(LoginIntroScreen), findsOneWidget);
      await loadLogo(tester);
      await tester.pump(LoginIntroScreen.revealDuration);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(LoginIntroScreen.holdDuration);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(router.canPop(), isFalse);
    },
  );

  test('returning users keep the destination for their role', () async {
    for (final entry in {
      'pemain': '/',
      'pemilik': '/owner-dashboard',
      'admin': '/admin',
    }.entries) {
      final repository = MemoryRepository()..record['role'] = entry.key;
      final container = ProviderContainer(
        overrides: [localRepositoryProvider.overrideWithValue(repository)],
      );
      await container.read(localStateProvider.future);
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        entry.value,
      );
      container.dispose();
    }
  });
}
