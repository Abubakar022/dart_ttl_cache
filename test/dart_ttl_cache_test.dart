import 'package:dart_ttl_cache/dart_ttl_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CacheEntry', () {
    test('stores fields, checks expiration, and supports value equality', () {
      final created = DateTime(2026, 1, 1, 12, 0, 0);
      final expires = created.add(const Duration(seconds: 30));
      final entry = CacheEntry<String>(
        value: 'hello',
        createdAt: created,
        expiresAt: expires,
        lastAccessedAt: created,
      );

      expect(entry.value, 'hello');
      expect(entry.createdAt, created);
      expect(entry.expiresAt, expires);
      expect(entry.lastAccessedAt, created);
      expect(entry.isExpiredAt(created.add(const Duration(seconds: 29))), false);
      expect(entry.isExpiredAt(expires), true);
      expect(entry.isExpiredAt(expires.add(const Duration(seconds: 1))), true);
      expect(entry.isExpired, isTrue); // 2026-01-01 is in the past

      final copy = entry.copyWith(lastAccessedAt: expires);
      expect(copy.lastAccessedAt, expires);
      expect(copy, isNot(equals(entry)));

      final identicalCopy = entry.copyWith();
      expect(identicalCopy, equals(entry));
      expect(identicalCopy.hashCode, equals(entry.hashCode));
      expect(entry.toString(), contains('CacheEntry(value: hello'));

      final eternal = CacheEntry<int>(
        value: 42,
        createdAt: created,
        expiresAt: null,
        lastAccessedAt: created,
      );
      expect(eternal.isExpired, false);
      expect(eternal.isExpiredAt(DateTime(2099)), false);
    });
  });

  group('CacheStats', () {
    test('computes hitRate and supports equality', () {
      const empty = CacheStats(
        hits: 0,
        misses: 0,
        evictions: 0,
        expirations: 0,
        size: 0,
      );
      expect(empty.hitRate, 0.0);

      const stats = CacheStats(
        hits: 3,
        misses: 1,
        evictions: 2,
        expirations: 4,
        size: 5,
      );
      expect(stats.hitRate, 75.0);
      expect(stats.toString(), contains('hitRate: 75.0%'));

      const same = CacheStats(
        hits: 3,
        misses: 1,
        evictions: 2,
        expirations: 4,
        size: 5,
      );
      expect(stats, equals(same));
      expect(stats.hashCode, equals(same.hashCode));
    });
  });

  group('CacheEvent', () {
    test('exposes event types and string representations', () {
      final now = DateTime(2026, 1, 1);
      final events = <CacheEvent<String, int>>[
        CacheSetEvent<String, int>('a', 1, timestamp: now, expiresAt: now),
        CacheHitEvent<String, int>('a', 1, timestamp: now),
        CacheMissEvent<String, int>('b', timestamp: now),
        CacheExpiredEvent<String, int>('a', 1, timestamp: now),
        CacheEvictedEvent<String, int>('a', 1, timestamp: now),
        CacheRemovedEvent<String, int>('a', 1, timestamp: now),
        CacheClearedEvent<String, int>(timestamp: now, clearedCount: 3),
      ];

      expect(
        events.map((e) => e.type).toList(),
        [
          CacheEventType.set,
          CacheEventType.hit,
          CacheEventType.miss,
          CacheEventType.expired,
          CacheEventType.evicted,
          CacheEventType.removed,
          CacheEventType.cleared,
        ],
      );

      for (final event in events) {
        expect(event.timestamp, now);
        expect(event.toString(), isNotEmpty);
      }
    });
  });
}
