import 'package:flutter/foundation.dart';

/// Identifies the kind of [CacheEvent] emitted by a cache instance.
enum CacheEventType {
  /// An entry was inserted or updated.
  set,

  /// A lookup found a valid, non-expired entry.
  hit,

  /// A lookup did not find a valid entry.
  miss,

  /// An entry expired because its TTL elapsed.
  expired,

  /// An entry was evicted to respect `maxEntries`.
  evicted,

  /// An entry was manually removed.
  removed,

  /// All entries were cleared from the cache.
  cleared,
}

/// Base sealed class for reactive cache lifecycle events.
///
/// Listen to `cache.events` for logging, metrics, or debugging:
/// ```dart
/// cache.events.listen((event) {
///   switch (event) {
///     case CacheHitEvent(:final key):
///       print('Hit: $key');
///     case CacheMissEvent(:final key):
///       print('Miss: $key');
///     default:
///       break;
///   }
/// });
/// ```
@immutable
sealed class CacheEvent<K, V> {
  /// Creates a [CacheEvent] with the given [timestamp].
  const CacheEvent({required this.timestamp});

  /// When this event occurred.
  final DateTime timestamp;

  /// The [CacheEventType] corresponding to this event.
  CacheEventType get type;
}

/// Emitted when a [key] and [value] are stored or updated in the cache.
@immutable
final class CacheSetEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheSetEvent].
  const CacheSetEvent(
    this.key,
    this.value, {
    required super.timestamp,
    this.expiresAt,
  });

  /// The cache key that was set.
  final K key;

  /// The value stored for [key].
  final V value;

  /// When this entry will expire, or `null` if it has no TTL.
  final DateTime? expiresAt;

  @override
  CacheEventType get type => CacheEventType.set;

  @override
  String toString() =>
      'CacheSetEvent(key: $key, expiresAt: $expiresAt, timestamp: $timestamp)';
}

/// Emitted when a lookup for [key] succeeds and returns [value].
@immutable
final class CacheHitEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheHitEvent].
  const CacheHitEvent(this.key, this.value, {required super.timestamp});

  /// The cache key that was hit.
  final K key;

  /// The cached value returned for [key].
  final V value;

  @override
  CacheEventType get type => CacheEventType.hit;

  @override
  String toString() => 'CacheHitEvent(key: $key, timestamp: $timestamp)';
}

/// Emitted when a lookup for [key] does not find a valid entry.
@immutable
final class CacheMissEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheMissEvent].
  const CacheMissEvent(this.key, {required super.timestamp});

  /// The cache key that missed.
  final K key;

  @override
  CacheEventType get type => CacheEventType.miss;

  @override
  String toString() => 'CacheMissEvent(key: $key, timestamp: $timestamp)';
}

/// Emitted when an entry for [key] is removed because its TTL elapsed.
@immutable
final class CacheExpiredEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheExpiredEvent].
  const CacheExpiredEvent(this.key, this.value, {required super.timestamp});

  /// The cache key that expired.
  final K key;

  /// The expired value that was removed.
  final V value;

  @override
  CacheEventType get type => CacheEventType.expired;

  @override
  String toString() => 'CacheExpiredEvent(key: $key, timestamp: $timestamp)';
}

/// Emitted when an entry for [key] is evicted due to `maxEntries` capacity.
@immutable
final class CacheEvictedEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheEvictedEvent].
  const CacheEvictedEvent(this.key, this.value, {required super.timestamp});

  /// The cache key that was evicted.
  final K key;

  /// The evicted value.
  final V value;

  @override
  CacheEventType get type => CacheEventType.evicted;

  @override
  String toString() => 'CacheEvictedEvent(key: $key, timestamp: $timestamp)';
}

/// Emitted when an entry for [key] is explicitly removed via `remove()`.
@immutable
final class CacheRemovedEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheRemovedEvent].
  const CacheRemovedEvent(this.key, this.value, {required super.timestamp});

  /// The cache key that was removed.
  final K key;

  /// The removed value.
  final V value;

  @override
  CacheEventType get type => CacheEventType.removed;

  @override
  String toString() => 'CacheRemovedEvent(key: $key, timestamp: $timestamp)';
}

/// Emitted when `clear()` empties the cache.
@immutable
final class CacheClearedEvent<K, V> extends CacheEvent<K, V> {
  /// Creates a [CacheClearedEvent].
  const CacheClearedEvent({
    required super.timestamp,
    required this.clearedCount,
  });

  /// Number of entries removed by the clear operation.
  final int clearedCount;

  @override
  CacheEventType get type => CacheEventType.cleared;

  @override
  String toString() =>
      'CacheClearedEvent(clearedCount: $clearedCount, timestamp: $timestamp)';
}
