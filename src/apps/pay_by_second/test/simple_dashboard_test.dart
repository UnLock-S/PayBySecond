import 'package:earnings_core/earnings_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pay_by_second/app/app.dart';
import 'package:pay_by_second/application/key_value_store.dart';
import 'package:pay_by_second/application/language_repository.dart';
import 'package:pay_by_second/application/overtime.dart';
import 'package:pay_by_second/application/settings.dart';
import 'package:pay_by_second/shared/presentation/appearance.dart';
import 'app_test.dart' show TestClock, TestRepository, tap;

class FailingAppearanceStore extends MemoryKeyValueStore {
  bool fail = false;
  @override
  Future<void> write(String key, String value) async {
    if (fail) throw StateError('storage unavailable');
    await super.write(key, value);
  }
}

void main() {
  testWidgets(
    'simple mode snaps pages, masks amounts, uses the same overtime ledger and persists',
    (tester) async {
      final clock = TestClock(), store = MemoryKeyValueStore();
      final salary = TestRepository()
        ..value = Settings(salary: '17400', start: DateTime.utc(2026));
      final overtime = MemoryOvertimeRepository()
        ..value = OvertimeBook(
          policy: OvertimePolicy(monthlyMinor: BigInt.from(1740000)),
        );
      Future<void> launch() async {
        await tester.pumpWidget(
          PayBySecondApp(
            repository: salary,
            clock: clock,
            appearanceStore: store,
            overtimeRepository: overtime,
          ),
        );
        await tester.pumpAndSettle();
      }

      final toggle = find.byKey(const Key('dashboard-mode-toggle'));
      final pages = find.byKey(const Key('simple-dashboard-pages'));
      await launch();
      expect(find.text('让每一秒，有所积累。'), findsOneWidget);
      final before = tester
          .widget<Text>(find.byKey(const Key('main-amount')))
          .data;
      await tap(tester, toggle);
      expect(
        store.values[Appearance.dashboardModeKey],
        DashboardMode.simple.name,
      );
      expect(find.text('让每一秒，有所积累。'), findsNothing);
      expect(tester.widget<PageView>(pages).scrollDirection, Axis.vertical);
      expect(
        tester.widget<Text>(find.byKey(const Key('main-amount'))).data,
        before,
      );
      await tap(tester, find.byKey(const Key('simple-amount-visibility')));
      expect(
        tester.widget<Text>(find.byKey(const Key('main-amount'))).data,
        '••••••',
      );
      await tester.drag(pages, const Offset(0, -550));
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(pages).controller!.page, 1);
      expect(
        tester.widget<Text>(find.byKey(const Key('simple-rate-amount'))).data,
        '••••••',
      );
      await tap(tester, find.byKey(const Key('simple-amount-visibility')));
      expect(
        tester.widget<Text>(find.byKey(const Key('simple-rate-amount'))).data,
        startsWith('CN¥ '),
      );
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(pages),
          scrollDelta: const Offset(0, 100),
          kind: PointerDeviceKind.mouse,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(pages).controller!.page, 2);
      await tap(tester, find.byKey(const Key('overtime-toggle')));
      expect(overtime.value.active, isNotNull);
      clock.time = clock.time.add(const Duration(minutes: 7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('00:07:00'), findsOneWidget);
      await tap(tester, toggle);
      expect(pages, findsNothing);
      expect(
        store.values[Appearance.dashboardModeKey],
        DashboardMode.full.name,
      );
      expect(overtime.value.active, isNotNull);
      await tap(tester, toggle);
      await tester.pumpWidget(const SizedBox());
      await launch();
      expect(pages, findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('simple-page-2')));
      expect(find.text('00:07:00'), findsOneWidget);
      await tap(tester, find.byKey(const Key('overtime-toggle')));
      expect(overtime.value.active, isNull);
      expect(
        overtime.value.entries.single.elapsed(clock.time),
        const Duration(minutes: 7),
      );
      expect(salary.writes, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('failed preference write leaves full display intact', (
    tester,
  ) async {
    final store = FailingAppearanceStore()..fail = true;
    await tester.pumpWidget(
      PayBySecondApp(
        repository: TestRepository()
          ..value = Settings(salary: '10000', start: DateTime.utc(2026)),
        clock: TestClock(),
        appearanceStore: store,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('dashboard-mode-toggle')));
    expect(find.byKey(const Key('simple-dashboard-pages')), findsNothing);
    expect(find.text('显示切换失败，请重试。'), findsOneWidget);
    expect(store.values[Appearance.dashboardModeKey], isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final locale in ['zh', 'en', 'ja']) {
    for (final size in [
      const Size(320, 640),
      const Size(640, 320),
      const Size(1280, 800),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('simple dashboard $locale $size scale $scale', (
          tester,
        ) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final store = MemoryKeyValueStore()
            ..values[Appearance.dashboardModeKey] = 'simple';
          await tester.pumpWidget(
            PayBySecondApp(
              repository: TestRepository()
                ..value = Settings(
                  salary: '9999999999.99',
                  start: DateTime.utc(2025),
                ),
              clock: TestClock(),
              appearanceStore: store,
              languageRepository: MemoryLanguageRepository()..value = locale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('main-amount')).hitTestable(),
            findsOneWidget,
          );
          for (var page = 1; page <= 2; page++) {
            await tap(tester, find.byKey(ValueKey('simple-page-$page')));
            expect(tester.takeException(), isNull, reason: 'page $page');
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
