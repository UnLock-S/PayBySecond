import 'dart:convert';

import 'package:earnings_core/earnings_core.dart';

import '../application/key_value_store.dart';
import 'document_integrity.dart';
import 'profile_lock_stub.dart'
    if (dart.library.js_interop) 'profile_lock_web.dart';
import 'policy_fetch_stub.dart'
    if (dart.library.io) 'policy_fetch_io.dart'
    if (dart.library.js_interop) 'policy_fetch_web.dart';

/// No startup/automatic network access. Update is a user gesture; a candidate
/// never rewrites salary schedules or changes its pending review state.
class PolicyRepository {
  PolicyRepository(this.store, {Future<String> Function(Uri)? fetch})
    : fetch = fetch ?? fetchPolicy;
  final KeyValueStore store;
  final Future<String> Function(Uri) fetch;
  static const key = 'pay_by_second.policy.v1', previousKey = '$key.previous';
  static const supportedYears = [2026, 2027];
  static const key2027 = '$key.2027', previousKey2027 = '$key2027.previous';

  static String cacheKey(int year) => switch (year) {
    2026 => key,
    2027 => key2027,
    _ => throw ArgumentError.value(year, 'year', 'Unsupported policy year'),
  };
  static String previousCacheKey(int year) => '${cacheKey(year)}.previous';

  static Uri endpointForYear(int year) {
    cacheKey(year); // Restrict requests to the explicitly supported datasets.
    return Uri.parse(
      'https://raw.githubusercontent.com/UnLock-S/PayBySecond/main/config/policy/cn-$year.json',
    );
  }

  Future<CalendarDataset?> load(int year) async {
    final raw = await store.read(cacheKey(year));
    return raw == null ? null : decodeForYear(raw, year);
  }

  CalendarDataset decode(String raw) => CalendarDataset.fromJson(
    openDocument(raw)['payload'] as Map<String, dynamic>,
  );
  CalendarDataset decodeForYear(String raw, int year) {
    final dataset = decode(raw);
    if (dataset.year != year) {
      throw const FormatException('Policy dataset year mismatch');
    }
    return dataset;
  }

  Future<void> cache(String raw, int year) => withProfileLock(() async {
    final key = cacheKey(year), previousKey = previousCacheKey(year);
    final next = decodeForYear(raw, year), old = await store.read(key);
    if (next.source.checkedAt.isAfter(
      DateTime.now().toUtc().add(const Duration(days: 1)),
    )) {
      throw StateError('Future policy check date');
    }
    if (old != null) {
      final current = decodeForYear(old, year);
      if (next.source.checkedAt.isBefore(current.source.checkedAt)) {
        throw StateError('Policy downgrade rejected');
      }
      if (next.version == current.version &&
          canonicalJson(next.toJson()) != canonicalJson(current.toJson())) {
        throw StateError('Immutable policy version changed');
      }
      if (old == raw) return;
      if (next.revision <= current.revision) {
        throw StateError('Policy revision did not advance');
      }
      await store.write(previousKey, old);
    }
    await store.write(key, raw);
    if (await store.read(key) != raw) {
      throw StateError('Policy readback failed');
    }
  });

  Future<CalendarDataset> update(int year) async {
    final raw = await fetch(endpointForYear(year));
    if (utf8.encode(raw).length > 1024 * 1024) {
      throw const FormatException('Policy payload too large');
    }
    await cache(raw, year);
    return decodeForYear(raw, year);
  }

  Future<void> rollback(int year) => withProfileLock(() async {
    final key = cacheKey(year), previousKey = previousCacheKey(year);
    final raw = await store.read(previousKey);
    if (raw == null) throw StateError('No previous policy cache');
    decodeForYear(raw, year);
    final current = await store.read(key);
    await store.write(key, raw);
    if (current != null) await store.write(previousKey, current);
  });
}
