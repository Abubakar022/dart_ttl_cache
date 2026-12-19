// ignore_for_file: avoid_print

import 'dart:math';

import 'package:dart_ttl_cache/dart_ttl_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'stress test: 5,000 randomized set/get/expire/evict operations',
    () async {
      const totalOps = 5000;
      const keySpace = 250;
      const maxEntries = 50;

      final random = Random(42);
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final cache = TtlCache<String, int>(
        maxEntries: maxEntries,
        defaultTtl: const Duration(seconds: 15),
        clock: () => now,
      );

      final stopwatch = Stopwatch()..start();

      for (var i = 0; i < totalOps; i++) {
        final key = 'key_${random.nextInt(keySpace)}';
        final action = random.nextInt(100);

        if (action < 40) {
          // 40% writes with varied TTLs
          final ttl = Duration(seconds: 1 + random.nextInt(30));
          cache.set(key, i, ttl: ttl);
        } else if (action < 85) {
          // 45% reads
          cache.get(key);
        } else if (action < 93) {
          // 8% removals
          cache.remove(key);
        } else {
          // 7% purge expired
          cache.purgeExpired();
        }

        // Advance deterministic clock occasionally to trigger expirations.
        if (i % 25 == 0) {
          now = now.add(const Duration(seconds: 2));
        }

        expect(cache.length, lessThanOrEqualTo(maxEntries));
      }

      stopwatch.stop();
      final stats = cache.stats;

      print('=== dart_ttl_cache Stress Test (5,000 ops) ===');
      print('Elapsed: ${stopwatch.elapsedMilliseconds} ms');
      print('Hits: ${stats.hits}');
      print('Misses: ${stats.misses}');
      print('Hit Rate: ${stats.hitRate.toStringAsFixed(2)}%');
      print('Evictions: ${stats.evictions}');
      print('Expirations: ${stats.expirations}');
      print('Final Cache Size: ${stats.size}/$maxEntries');

      expect(stats.hits + stats.misses, greaterThan(0));
      expect(stats.evictions, greaterThan(0));
      expect(stats.expirations, greaterThan(0));

      await cache.dispose();
    },
  );
}
