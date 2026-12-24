import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pay_by_second/application/key_value_store.dart';
import 'package:pay_by_second/application/settings.dart';
import 'package:pay_by_second/features/settings/presentation/policy_page.dart';
import 'package:pay_by_second/infrastructure/policy_repository.dart';
import 'package:pay_by_second/shared/presentation/design.dart';

void main() {
  testWidgets('China civil midnight selects the 2027 offline candidate', (
    tester,
  ) async {
    final store = MemoryKeyValueStore();
    final requests = <Uri>[];
    final years = <int>[];
    final saved = <Settings>[];
    final repository = PolicyRepository(
      store,
      fetch: (uri) async {
        requests.add(uri);
        throw StateError('unexpected request');
      },
    );
    final settings = Settings(salary: '10000', start: DateTime.utc(2026));
    Future<void> open(DateTime now) async {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(now),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: PolicyPage(
            repository: repository,
            getSettings: () => settings,
            onSave: (value) async {
              saved.add(value);
            },
            now: now,
            loadBundled: (year) async {
              years.add(year);
              return repository.decodeForYear(
                File('assets/policy/cn-$year.json').readAsStringSync(),
                year,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(DateTime.parse('2026-12-31T07:59:59-08:00'));
    expect(find.text('2026-12'), findsOneWidget);
    expect(years, [2026]);
    await open(DateTime.parse('2026-12-31T08:00:00-08:00'));
    expect(find.text('2027-01'), findsOneWidget);
    expect(years, [2026, 2027]);
    expect(
      find.textContaining('cn-2027.arrangements.pending.1'),
      findsOneWidget,
    );
    // Browsing an earlier year restores its baseline, without online access
    // or implicit schedule changes.
    await tester.tap(find.widgetWithText(OutlinedButton, '2027-01'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextFormField)),
      '2026-12-31',
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();
    expect(find.text('2026-12'), findsOneWidget);
    expect(years, [2026, 2027, 2026]);
    expect(
      find.textContaining('cn-2026.arrangements.pending.1'),
      findsOneWidget,
    );
    expect(requests, isEmpty);
    expect(saved, isEmpty);
  });
  testWidgets('a 2027 candidate cannot be applied to a 2026 effective date', (
    tester,
  ) async {
    final repository = PolicyRepository(MemoryKeyValueStore());
    final settings = Settings(salary: '10000', start: DateTime.utc(2026));
    final saved = <Settings>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: PolicyPage(
          repository: repository,
          getSettings: () => settings,
          onSave: (value) async {
            saved.add(value);
          },
          now: DateTime.utc(2026, 12, 31, 16),
          loadBundled: (year) async => repository.decodeForYear(
            File('assets/policy/cn-$year.json').readAsStringSync(),
            year,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final check = find.byType(CheckboxListTile);
    final effective = find.byType(TextFormField);
    final apply = find.widgetWithText(
      FilledButton,
      'Apply reviewed working-day assumptions',
    );
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    await tester.ensureVisible(effective);
    await tester.enterText(effective, '2026-12-31');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(
      find.text('Effective date must be within the selected calendar year.'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(saved, isEmpty);
    await tester.ensureVisible(effective);
    await tester.enterText(effective, '2027-01-01');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(saved, isEmpty);
    await tester.tap(
      find.descendant(of: dialog, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();
    expect(saved.single.effectiveFrom, DateTime.utc(2027));
    expect(saved.single.calendarVersion, 'cn-2027.arrangements.pending.1');
    expect(saved.single.policyOverrides['2027-01-31'], true);
  });
}
