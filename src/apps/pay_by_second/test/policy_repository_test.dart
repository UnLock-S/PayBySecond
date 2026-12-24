import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:earnings_core/earnings_core.dart';
import 'package:pay_by_second/application/key_value_store.dart';
import 'package:pay_by_second/infrastructure/policy_repository.dart';
import 'package:pay_by_second/infrastructure/document_integrity.dart';

void main() {
  final fixture = File('assets/policy/cn-2026.json').readAsStringSync();
  test(
    'bundled candidate digest matches; leave arrangements never manufacture statutory classification',
    () {
      final data = PolicyRepository(MemoryKeyValueStore()).decode(fixture);
      expect(data.source.review, PolicyReview.pending);
      expect(
        data.on(DateTime.utc(2026, 2, 15)).classification,
        HolidayClassification.unknown,
      );
      expect(data.workOverrides['2026-02-15'], false);
      expect(data.workOverrides['2026-02-14'], true);
      expect(
        data.on(DateTime.utc(2027)).classification,
        HolidayClassification.unknown,
      );
      expect(
        File('../../../config/policy/cn-2026.json').readAsStringSync(),
        fixture,
      );
    },
  );
  test(
    'updates require explicit call, offline failure keeps cache; same-version mutation rejected',
    () async {
      final store = MemoryKeyValueStore();
      var calls = 0;
      final repository = PolicyRepository(
        store,
        fetch: (_) async {
          calls++;
          throw StateError('offline');
        },
      );
      expect(calls, 0);
      await repository.cache(fixture, 2026);
      await expectLater(repository.update(2026), throwsStateError);
      expect(calls, 1);
      expect(
        (await repository.load(2026))!.version,
        'cn-2026.arrangements.pending.1',
      );
      final changed = openDocument(fixture)['payload'] as Map<String, dynamic>;
      (changed['days'] as Map)['2026-01-01'] = {
        'classification': 'statutoryHoliday',
        'working': false,
      };
      await expectLater(
        repository.cache(sealedDocument(changed), 2026),
        throwsStateError,
      );
      expect(store.values[PolicyRepository.key], fixture);
    },
  );
  test(
    'versioned cache rollback retains both versions; provenance and checksum failures reject writes',
    () async {
      final store = MemoryKeyValueStore(),
          repository = PolicyRepository(MemoryKeyValueStore());
      final repo = PolicyRepository(store);
      await repo.cache(fixture, 2026);
      final changed = openDocument(fixture)['payload'] as Map<String, dynamic>;
      changed['version'] = 'cn-2026.arrangements.pending.2';
      changed['revision'] = 2;
      final next = sealedDocument(changed);
      await repo.cache(next, 2026);
      await repo.rollback(2026);
      expect(store.values[PolicyRepository.key], fixture);
      expect(store.values[PolicyRepository.previousKey], next);
      await expectLater(
        repo.cache(next.replaceFirst('CN-mainland', 'JP'), 2026),
        throwsFormatException,
      );
      (changed['source'] as Map)['review'] = 'humanReviewed';
      expect(
        () => repository.decode(sealedDocument(changed)),
        throwsArgumentError,
      );
    },
  );
  test(
    '2027 official arrangements are complete and byte-identical offline',
    () {
      final raw = File('assets/policy/cn-2027.json').readAsStringSync();
      final data = PolicyRepository(
        MemoryKeyValueStore(),
      ).decodeForYear(raw, 2027);
      expect(
        File('../../../config/policy/cn-2027.json').readAsStringSync(),
        raw,
      );
      expect(data.version, 'cn-2027.arrangements.pending.1');
      expect(data.source.review, PolicyReview.pending);
      expect(data.source.documentNumber, '国办发明电〔2026〕10号');
      expect(data.source.effectiveFrom, DateTime.utc(2027));
      expect(data.source.effectiveUntil, DateTime.utc(2028));
      final rest = <String>{
        for (final range in [
          (1, 1, 3),
          (2, 5, 13),
          (4, 3, 5),
          (5, 1, 5),
          (6, 9, 9),
          (9, 15, 15),
          (10, 1, 7),
        ])
          for (var day = range.$2; day <= range.$3; day++)
            EarningsPolicy.dateKey(DateTime.utc(2027, range.$1, day)),
      };
      final adjusted = {
        '2027-01-31',
        '2027-02-14',
        '2027-05-08',
        '2027-09-26',
        '2027-10-09',
      };
      expect(rest.length, 29);
      expect(adjusted.length, 5);
      expect(data.days.keys.toSet(), {...rest, ...adjusted});
      for (final key in rest) {
        expect(data.days[key]!.working, false);
        expect(data.days[key]!.classification, HolidayClassification.unknown);
      }
      for (final key in adjusted) {
        expect(data.days[key]!.working, true);
        expect(
          data.days[key]!.classification,
          HolidayClassification.adjustedWorkday,
        );
      }
      expect(data.on(DateTime.utc(2027, 1, 4)).working, isNull);
    },
  );

  test(
    'per-year refresh and rollback preserve the 2026 legacy cache',
    () async {
      final store = MemoryKeyValueStore();
      final raw = File('assets/policy/cn-2027.json').readAsStringSync();
      var response = raw;
      var offline = false;
      final requests = <Uri>[];
      final repository = PolicyRepository(
        store,
        fetch: (uri) async {
          requests.add(uri);
          if (offline) throw StateError('offline');
          return response;
        },
      );
      await repository.cache(fixture, 2026);
      expect(await repository.load(2027), isNull);
      expect(requests, isEmpty);
      await repository.update(2027);
      expect(requests.single.path, endsWith('/cn-2027.json'));
      expect(store.values[PolicyRepository.key], fixture);
      final changed = openDocument(raw)['payload'] as Map<String, dynamic>;
      changed['revision'] = 2;
      changed['version'] = 'cn-2027.arrangements.pending.2';
      response = sealedDocument(changed);
      await repository.update(2027);
      expect((await repository.load(2027))!.revision, 2);
      offline = true;
      await expectLater(repository.update(2027), throwsStateError);
      expect((await repository.load(2027))!.revision, 2);
      offline = false;
      response = fixture;
      await expectLater(repository.update(2027), throwsFormatException);
      expect((await repository.load(2027))!.revision, 2);
      await repository.rollback(2027);
      expect((await repository.load(2027))!.revision, 1);
      expect(store.values[PolicyRepository.key], fixture);
      expect(store.values[PolicyRepository.previousKey], isNull);
      expect(
        store.values[PolicyRepository.previousKey2027],
        sealedDocument(changed),
      );
      await expectLater(repository.update(2028), throwsArgumentError);
      expect(requests.length, 4);
    },
  );
}
