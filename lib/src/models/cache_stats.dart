import 'package:flutter/foundation.dart';

/// Immutable snapshot of cache performance and capacity statistics.
///
/// ```dart
/// final stats = cache.stats;
/// print('Hit rate: ${stats.hitRate.toStringAsFixed(1)}%');
/// ```
@immutable
class CacheStats {
  /// Creates an immutable [CacheStats] snapshot.
  const CacheStats({
    required this.hits,
    required this.misses,
    required this.evictions,
    required this.expirations,
    required this.size,
  });

  /// Total number of successful cache lookups.
  final int hits;

  /// Total number of cache lookups that missed or found an expired entry.
  final int misses;

  /// Total number of entries evicted due to `maxEntries` capacity limits.
  final int evictions;

  /// Total number of entries removed because their TTL elapsed.
  final int expirations;

  /// Current number of entries stored in the cache.
  final int size;

  /// Percentage of lookups that resulted in a cache hit (`0.0` to `100.0`).
  ///
  /// Returns `0.0` when no lookups (`hits + misses == 0`) have occurred.
  double get hitRate {
    final total = hits + misses;
    if (total == 0) return 0.0;
    return (hits / total) * 100.0;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CacheStats &&
        other.hits == hits &&
        other.misses == misses &&
        other.evictions == evictions &&
        other.expirations == expirations &&
        other.size == size;
  }

  @override
  int get hashCode => Object.hash(hits, misses, evictions, expirations, size);

  @override
  String toString() {
    return 'CacheStats(hits: $hits, misses: $misses, evictions: $evictions, '
        'expirations: $expirations, size: $size, '
        'hitRate: ${hitRate.toStringAsFixed(1)}%)';
  }
}
