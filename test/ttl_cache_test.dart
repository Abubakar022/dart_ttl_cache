import 'dart:async';

import 'package:dart_ttl_cache/dart_ttl_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TtlCache validation', () {
    test('throws on invalid constructor arguments and negative ttl', () {
      expect(() => TtlCache<String, int>(maxEntries: 0), throwsArgumentError);
      expect(() => TtlCache<String, int>(maxEntries: -5), throwsArgumentError);
      expect(
        () => TtlCache<String, int>(defaultTtl: const Duration(seconds: -1)),
        throwsArgumentError,
      );

      final cache = TtlCache<String, int>();
      expect(
        () => cache.set('a', 1, ttl: const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
    });
  });

  group('TtlCache TTL & expiration', () {
    test('expires entries deterministically using injectable clock', () async {
      var now = DateTime(2026, 6, 1, 10, 0, 0);
      final cache = TtlCache<String, String>(
        defaultTtl: const Duration(seconds: 10),
        clock: () => now,
      );

      cache.set('token', 'abc');
      expect(cache.length, 1);
      expect(cache.isEmpty, false);
      expect(cache.isNotEmpty, true);
      expect(cache.containsKey('token'), true);
      expect(cache.get('token'), 'abc');

      // Advance 9 seconds -> still valid.
      now = now.add(const Duration(seconds: 9));
      expect(cache.get('token'), 'abc');

      // Advance 1 more second -> at exact expiry (10s).
      now = now.add(const Duration(seconds: 1));
      expect(cache.get('token'), isNull);
      expect(cache.stats.expirations, 1);
      expect(cache.stats.misses, 1);
      expect(cache.stats.hits, 2);
      expect(cache.length, 0);

      await cache.dispose();
    });

    test(
      'supports per-entry ttl override, zero ttl, and purgeExpired',
      () async {
        var now = DateTime(2026, 6, 1, 10, 0, 0);
        final cache = TtlCache<String, int>(
          defaultTtl: const Duration(seconds: 30),
          clock: () => now,
        );

        cache.set('short', 1, ttl: const Duration(seconds: 5));
        cache.set('instant', 2, ttl: Duration.zero);
        cache.set('long', 3);

        expect(cache.containsKey('instant'), false);
        expect(cache.containsKey('short'), true);

        now = now.add(const Duration(seconds: 6));
        final purged = cache.purgeExpired();
        expect(purged, 1);
        expect(cache.containsKey('short'), false);
        expect(cache.get('long'), 3);

        await cache.dispose();
      },
    );
  });

  group('TtlCache LRU eviction', () {
    test(
      'evicts least recently used entry when maxEntries is exceeded',
      () async {
        var now = DateTime(2026, 6, 1, 10, 0, 0);
        final cache = TtlCache<String, int>(maxEntries: 2, clock: () => now);

        cache.set('a', 1);
        now = now.add(const Duration(seconds: 1));
        cache.set('b', 2);
        now = now.add(const Duration(seconds: 1));

        // Access 'a' so 'b' becomes the least recently used.
        expect(cache.get('a'), 1);

        // Insert 'c' -> should evict 'b', keeping 'a' and 'c'.
        cache.set('c', 3);
        expect(cache.containsKey('b'), false);
        expect(cache.get('a'), 1);
        expect(cache.get('c'), 3);
        expect(cache.stats.evictions, 1);

        await cache.dispose();
      },
    );

    test(
      'overwriting existing key updates LRU without triggering eviction',
      () async {
        final cache = TtlCache<String, int>(maxEntries: 2);
        cache.set('a', 1);
        cache.set('b', 2);
        cache.set('a', 10); // Overwrite 'a', making 'b' LRU
        expect(cache.stats.evictions, 0);

        cache.set('c', 3); // Should evict 'b'
        expect(cache.get('a'), 10);
        expect(cache.get('b'), isNull);
        expect(cache.get('c'), 3);
        expect(cache.stats.evictions, 1);

        await cache.dispose();
      },
    );

    test(
      'evicting an already-expired head records expiration instead of eviction',
      () async {
        var now = DateTime(2026, 6, 1, 10, 0, 0);
        final cache = TtlCache<String, int>(maxEntries: 2, clock: () => now);

        cache.set('expired_head', 1, ttl: const Duration(seconds: 5));
        cache.set('fresh', 2, ttl: const Duration(seconds: 60));

        now = now.add(const Duration(seconds: 10));
        cache.set('new_entry', 3, ttl: const Duration(seconds: 60));

        expect(cache.stats.expirations, 1);
        expect(cache.stats.evictions, 0);

        await cache.dispose();
      },
    );
  });

  group('TtlCache single-flight getOrFetch', () {
    test(
      'deduplicates 10 concurrent calls into a single loader execution',
      () async {
        final cache = TtlCache<String, String>(
          defaultTtl: const Duration(minutes: 1),
        );

        var loaderCalls = 0;
        final completer = Completer<String>();

        final futures = List.generate(
          10,
          (_) => cache.getOrFetch('user_1', () {
            loaderCalls++;
            return completer.future;
          }),
        );

        completer.complete('Alice');
        final results = await Future.wait(futures);

        expect(loaderCalls, 1);
        expect(results, List<String>.filled(10, 'Alice'));
        expect(cache.get('user_1'), 'Alice');

        // Subsequent getOrFetch hits cache without calling loader again.
        final cached = await cache.getOrFetch('user_1', () async {
          loaderCalls++;
          return 'Bob';
        });
        expect(cached, 'Alice');
        expect(loaderCalls, 1);

        await cache.dispose();
      },
    );

    test(
      'cleans up in-flight map when loader throws so next call retries',
      () async {
        final cache = TtlCache<String, String>();
        var attempts = 0;

        await expectLater(
          Future.wait([
            cache.getOrFetch('k', () async {
              attempts++;
              await Future<void>.delayed(Duration.zero);
              throw StateError('network failed');
            }),
            cache.getOrFetch('k', () async {
              attempts++;
              return 'unreachable';
            }),
          ]),
          throwsStateError,
        );
        expect(attempts, 1);

        final recovered = await cache.getOrFetch('k', () async {
          attempts++;
          return 'ok';
        });
        expect(recovered, 'ok');
        expect(attempts, 2);

        await cache.dispose();
      },
    );

    test('supports nullable values and clear() during in-flight load', () async {
      final cache = TtlCache<String, String?>();
      final completer = Completer<String?>();

      final pending = cache.getOrFetch('nullable', () => completer.future);
      cache.clear();
      completer.complete(null);

      expect(await pending, isNull);
      // Because clear() happened during in-flight, stale result is not cached.
      expect(cache.containsKey('nullable'), false);

      final cachedNull = await cache.getOrFetch('nullable', () async => null);
      expect(cachedNull, isNull);
      expect(cache.containsKey('nullable'), true);

      await cache.dispose();
    });
  });

  group('TtlCache events, remove, clear, and dispose', () {
    test('emits typed events for lifecycle actions', () async {
      var now = DateTime(2026, 6, 1, 10, 0, 0);
      final cache = TtlCache<String, int>(
        maxEntries: 2,
        defaultTtl: const Duration(seconds: 10),
        clock: () => now,
      );

      final recorded = <CacheEventType>[];
      final sub = cache.events.listen((e) => recorded.add(e.type));

      cache.set('a', 1);
      cache.get('a');
      cache.get('missing');
      cache.remove('a');
      expect(cache.remove('nonexistent'), isNull);

      cache.set('b', 2);
      cache.set('c', 3);
      cache.set('d', 4); // evicts 'b'

      now = now.add(const Duration(seconds: 15));
      cache.get('c'); // expires 'c'

      cache.clear();

      await Future<void>.delayed(Duration.zero);
      expect(
        recorded,
        containsAllInOrder([
          CacheEventType.set,
          CacheEventType.hit,
          CacheEventType.miss,
          CacheEventType.removed,
          CacheEventType.set,
          CacheEventType.set,
          CacheEventType.set,
          CacheEventType.evicted,
          CacheEventType.expired,
          CacheEventType.miss,
          CacheEventType.cleared,
        ]),
      );

      await sub.cancel();
      await cache.dispose();
    });

    test('dispose is idempotent and post-dispose calls are safe', () async {
      final cache = TtlCache<String, int>();
      cache.set('a', 1);

      await cache.dispose();
      await cache.dispose(); // idempotent

      expect(cache.isDisposed, true);
      expect(cache.get('a'), isNull);
      expect(cache.getEntry('a'), isNull);
      expect(cache.containsKey('a'), false);
      expect(cache.remove('a'), isNull);
      expect(cache.purgeExpired(), 0);
      cache.set('b', 2);
      cache.clear();
      expect(await cache.getOrFetch('c', () async => 99), 99);
    });
  });
}
