import 'dart:async';

import 'package:dart_ttl_cache/dart_ttl_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SwrCache validation', () {
    test('throws on negative ttl or staleGracePeriod', () {
      expect(
        () => SwrCache<String, String>(
          ttl: const Duration(seconds: -1),
          staleGracePeriod: const Duration(seconds: 10),
        ),
        throwsArgumentError,
      );
      expect(
        () => SwrCache<String, String>(
          ttl: const Duration(seconds: 10),
          staleGracePeriod: const Duration(seconds: -1),
        ),
        throwsArgumentError,
      );

      final swr = SwrCache<String, String>(
        ttl: const Duration(seconds: 10),
        staleGracePeriod: const Duration(seconds: 10),
      );
      expect(
        () => swr.set('a', '1', ttl: const Duration(seconds: -1)),
        throwsArgumentError,
      );
      expect(
        () => swr.set('a', '1', staleGracePeriod: const Duration(seconds: -1)),
        throwsArgumentError,
      );
    });
  });

  group('SwrCache stale-while-revalidate behavior', () {
    test('serves fresh, serves stale with background refresh, then hard-expires',
        () async {
      var now = DateTime(2026, 6, 1, 10, 0, 0);
      final swr = SwrCache<String, String>(
        ttl: const Duration(seconds: 10),
        staleGracePeriod: const Duration(seconds: 20),
        maxEntries: 10,
        clock: () => now,
      );

      var fetchCount = 0;
      Future<String> loader() async {
        fetchCount++;
        await Future<void>.delayed(Duration.zero);
        return 'v$fetchCount';
      }

      // 1. Initial miss -> awaits loader -> 'v1'
      expect(await swr.get('profile', loader), 'v1');
      expect(fetchCount, 1);
      expect(swr.length, 1);
      expect(swr.isEmpty, false);
      expect(swr.isNotEmpty, true);
      expect(swr.containsKey('profile'), true);
      expect(swr.getCached('profile'), 'v1');

      // 2. Within fresh TTL (5s) -> returns 'v1' without calling loader.
      now = now.add(const Duration(seconds: 5));
      expect(await swr.get('profile', loader), 'v1');
      expect(fetchCount, 1);

      // 3. Past fresh TTL (12s) but within staleGracePeriod (30s total):
      //    5 concurrent calls return stale 'v1' immediately and trigger ONLY 1
      //    background refresh.
      now = now.add(const Duration(seconds: 7));
      final staleBatch = await Future.wait(
        List.generate(5, (_) => swr.get('profile', loader)),
      );
      expect(staleBatch, List<String>.filled(5, 'v1'));

      // Wait for background refresh microtask to finish.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(fetchCount, 2);
      expect(await swr.get('profile', loader), 'v2');

      // 4. Advance past ttl + staleGracePeriod (35s) -> hard expired -> awaits v3.
      now = now.add(const Duration(seconds: 35));
      expect(await swr.get('profile', loader), 'v3');
      expect(fetchCount, 3);

      await swr.dispose();
    });

    test('forwards background refresh errors to onBackgroundError', () async {
      var now = DateTime(2026, 6, 1, 10, 0, 0);
      Object? capturedError;

      final swr = SwrCache<String, String>(
        ttl: const Duration(seconds: 5),
        staleGracePeriod: const Duration(seconds: 15),
        clock: () => now,
        onBackgroundError: (error, _) => capturedError = error,
      );

      swr.set('k', 'initial');
      now = now.add(const Duration(seconds: 8)); // Stale

      final value = await swr.get('k', () async {
        await Future<void>.delayed(Duration.zero);
        throw StateError('bg error');
      });
      expect(value, 'initial');

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(capturedError, isA<StateError>());

      await swr.dispose();
    });

    test('forwards all event types and supports remove, purgeExpired, clear, dispose',
        () async {
      var now = DateTime(2026, 6, 1, 10, 0, 0);
      final swr = SwrCache<String, int>(
        ttl: const Duration(seconds: 5),
        staleGracePeriod: const Duration(seconds: 5),
        maxEntries: 2,
        clock: () => now,
      );

      final eventTypes = <CacheEventType>[];
      final sub = swr.events.listen((e) => eventTypes.add(e.type));

      swr.set('a', 1);
      expect(swr.getCached('a'), 1);
      expect(swr.getCached('missing'), isNull);
      expect(swr.remove('a'), 1);

      swr.set('b', 2);
      swr.set('c', 3);
      swr.set('d', 4); // evicts 'b'

      now = now.add(const Duration(seconds: 15));
      expect(swr.purgeExpired(), 2);

      swr.set('e', 5);
      swr.clear();

      await Future<void>.delayed(Duration.zero);
      expect(
        eventTypes,
        containsAll([
          CacheEventType.set,
          CacheEventType.hit,
          CacheEventType.miss,
          CacheEventType.removed,
          CacheEventType.evicted,
          CacheEventType.expired,
          CacheEventType.cleared,
        ]),
      );

      await sub.cancel();
      await swr.dispose();
      await swr.dispose(); // idempotent

      expect(swr.isDisposed, true);
      expect(swr.getCached('e'), isNull);
      swr.set('f', 6);
      swr.clear();
      expect(await swr.get('x', () async => 42), 42);
      expect(swr.stats.size, 0);
    });
  });
}
