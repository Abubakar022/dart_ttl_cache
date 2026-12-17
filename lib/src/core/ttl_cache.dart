import 'dart:async';
import 'dart:collection';

import '../models/cache_entry.dart';
import '../models/cache_event.dart';
import '../models/cache_stats.dart';

/// A type-safe, in-memory cache with TTL (Time-To-Live) expiration,
/// LRU (Least Recently Used) eviction, and single-flight async deduplication.
///
/// Example:
/// ```dart
/// final cache = TtlCache<String, String>(
///   maxEntries: 100,
///   defaultTtl: const Duration(minutes: 5),
/// );
///
/// cache.set('greeting', 'Hello, world!');
/// print(cache.get('greeting')); // Hello, world!
///
/// final user = await cache.getOrFetch('user_1', () async {
///   return 'Alice'; // Only called once even with concurrent callers.
/// });
///
/// print(cache.stats.hitRate);
/// await cache.dispose();
/// ```
class TtlCache<K, V> {
  /// Creates a [TtlCache] instance.
  ///
  /// - [maxEntries]: Optional maximum number of entries before the least
  ///   recently used entry is evicted. Must be greater than `0` if provided.
  /// - [defaultTtl]: Optional default time-to-live for entries when no
  ///   per-entry `ttl` is specified. Must be non-negative if provided.
  /// - [clock]: Optional clock function returning the current [DateTime],
  ///   useful for deterministic unit testing. Defaults to [DateTime.now].
  TtlCache({
    this.maxEntries,
    this.defaultTtl,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    if (maxEntries != null && maxEntries! <= 0) {
      throw ArgumentError.value(
        maxEntries,
        'maxEntries',
        'Must be greater than 0.',
      );
    }
    if (defaultTtl != null && defaultTtl!.isNegative) {
      throw ArgumentError.value(
        defaultTtl,
        'defaultTtl',
        'Must be non-negative.',
      );
    }
  }

  /// Maximum number of entries retained in the cache, or `null` for unbounded.
  final int? maxEntries;

  /// Default time-to-live applied when [set] or [getOrFetch] omits `ttl`.
  final Duration? defaultTtl;

  final DateTime Function() _clock;
  final LinkedHashMap<K, CacheEntry<V>> _entries =
      LinkedHashMap<K, CacheEntry<V>>();
  final Map<K, Future<V>> _inFlight = <K, Future<V>>{};
  final StreamController<CacheEvent<K, V>> _eventController =
      StreamController<CacheEvent<K, V>>.broadcast();

  int _hits = 0;
  int _misses = 0;
  int _evictions = 0;
  int _expirations = 0;
  int _generation = 0;
  bool _isDisposed = false;

  /// Broadcast stream of [CacheEvent]s for logging, metrics, and debugging.
  ///
  /// Closes automatically when [dispose] is called.
  Stream<CacheEvent<K, V>> get events => _eventController.stream;

  /// Current number of entries stored in the cache (including any not-yet-purged
  /// expired entries).
  int get length => _entries.length;

  /// Whether the cache currently holds no entries.
  bool get isEmpty => _entries.isEmpty;

  /// Whether the cache currently holds at least one entry.
  bool get isNotEmpty => _entries.isNotEmpty;

  /// Whether [dispose] has been called on this cache.
  bool get isDisposed => _isDisposed;

  /// Returns an immutable [CacheStats] snapshot of hits, misses, evictions,
  /// expirations, and current cache size.
  CacheStats get stats => CacheStats(
        hits: _hits,
        misses: _misses,
        evictions: _evictions,
        expirations: _expirations,
        size: _entries.length,
      );

  /// Inserts or updates [key] with [value].
  ///
  /// If [ttl] is provided, it overrides [defaultTtl] for this entry.
  /// Marks [key] as the most recently used entry and evicts the least recently
  /// used entry if [maxEntries] is exceeded.
  ///
  /// Safe no-op if the cache has been disposed.
  void set(K key, V value, {Duration? ttl}) {
    if (_isDisposed) return;

    final effectiveTtl = ttl ?? defaultTtl;
    if (effectiveTtl != null && effectiveTtl.isNegative) {
      throw ArgumentError.value(ttl, 'ttl', 'Must be non-negative.');
    }

    final now = _clock();
    final expiresAt = effectiveTtl != null ? now.add(effectiveTtl) : null;
    final entry = CacheEntry<V>(
      value: value,
      createdAt: now,
      expiresAt: expiresAt,
      lastAccessedAt: now,
    );

    // Remove first so re-insertion places the key at the tail (MRU).
    _entries.remove(key);
    _entries[key] = entry;

    _emit(CacheSetEvent<K, V>(key, value, timestamp: now, expiresAt: expiresAt));

    if (maxEntries != null && _entries.length > maxEntries!) {
      _evictLeastRecentlyUsed(now);
    }
  }

  /// Returns the cached value for [key], or `null` if missing or expired.
  ///
  /// Updates the entry's LRU position on a hit. Expired entries are lazily
  /// removed and recorded as expirations/misses.
  ///
  /// Returns `null` safely if the cache has been disposed.
  V? get(K key) {
    return getEntry(key)?.value;
  }

  /// Returns the immutable [CacheEntry] snapshot for [key], or `null` if
  /// missing or expired.
  ///
  /// Updates the entry's `lastAccessedAt` and LRU position on a hit.
  /// Returns `null` safely if the cache has been disposed.
  CacheEntry<V>? getEntry(K key) {
    if (_isDisposed) return null;

    final now = _clock();
    final entry = _entries[key];

    if (entry == null) {
      _misses++;
      _emit(CacheMissEvent<K, V>(key, timestamp: now));
      return null;
    }

    if (entry.isExpiredAt(now)) {
      _entries.remove(key);
      _expirations++;
      _misses++;
      _emit(CacheExpiredEvent<K, V>(key, entry.value, timestamp: now));
      _emit(CacheMissEvent<K, V>(key, timestamp: now));
      return null;
    }

    // Move to tail (most recently used) in O(1).
    final updated = entry.copyWith(lastAccessedAt: now);
    _entries.remove(key);
    _entries[key] = updated;

    _hits++;
    _emit(CacheHitEvent<K, V>(key, updated.value, timestamp: now));
    return updated;
  }

  /// Returns `true` if [key] exists in the cache and is not expired.
  ///
  /// Does not affect hit/miss statistics or LRU ordering, but lazily removes
  /// the entry if it has expired. Returns `false` if disposed.
  bool containsKey(K key) {
    if (_isDisposed) return false;

    final entry = _entries[key];
    if (entry == null) return false;

    final now = _clock();
    if (entry.isExpiredAt(now)) {
      _entries.remove(key);
      _expirations++;
      _emit(CacheExpiredEvent<K, V>(key, entry.value, timestamp: now));
      return false;
    }

    return true;
  }

  /// Removes [key] from the cache and returns its value, or `null` if absent.
  ///
  /// Returns `null` safely if the cache has been disposed.
  V? remove(K key) {
    if (_isDisposed) return null;

    final entry = _entries.remove(key);
    if (entry == null) return null;

    _emit(CacheRemovedEvent<K, V>(key, entry.value, timestamp: _clock()));
    return entry.value;
  }

  /// Actively removes all expired entries and returns the number purged.
  ///
  /// Returns `0` safely if the cache has been disposed.
  int purgeExpired() {
    if (_isDisposed || _entries.isEmpty) return 0;

    final now = _clock();
    final expiredKeys = <K>[];

    for (final entry in _entries.entries) {
      if (entry.value.isExpiredAt(now)) {
        expiredKeys.add(entry.key);
      }
    }

    for (final key in expiredKeys) {
      final removed = _entries.remove(key);
      if (removed != null) {
        _expirations++;
        _emit(CacheExpiredEvent<K, V>(key, removed.value, timestamp: now));
      }
    }

    return expiredKeys.length;
  }

  /// Removes all entries from the cache.
  ///
  /// Safe no-op if the cache has been disposed.
  void clear() {
    if (_isDisposed) return;

    _generation++;
    final count = _entries.length;
    _entries.clear();
    _emit(CacheClearedEvent<K, V>(timestamp: _clock(), clearedCount: count));
  }

  /// Returns the cached value for [key], or invokes [loader] to fetch and
  /// cache it.
  ///
  /// **Single-Flight Deduplication:** Multiple concurrent calls to
  /// `getOrFetch` with the same [key] share a single in-flight [loader]
  /// execution. If [loader] throws, the error propagates to all awaiting
  /// callers and the in-flight entry is cleaned up so subsequent calls retry.
  ///
  /// If the cache is disposed, [loader] is invoked directly without caching.
  Future<V> getOrFetch(
    K key,
    Future<V> Function() loader, {
    Duration? ttl,
  }) {
    if (_isDisposed) {
      return loader();
    }

    final existing = getEntry(key);
    if (existing != null) {
      return Future<V>.value(existing.value);
    }

    final pending = _inFlight[key];
    if (pending != null) {
      return pending;
    }

    final generation = _generation;
    late final Future<V> future;
    future = _runLoader(
      key,
      loader,
      generation: generation,
      ttl: ttl,
      isCurrent: () => identical(_inFlight[key], future),
    );
    _inFlight[key] = future;
    return future;
  }

  Future<V> _runLoader(
    K key,
    Future<V> Function() loader, {
    required int generation,
    required Duration? ttl,
    required bool Function() isCurrent,
  }) async {
    try {
      final value = await loader();
      if (!_isDisposed && generation == _generation) {
        set(key, value, ttl: ttl);
      }
      return value;
    } finally {
      if (isCurrent()) {
        unawaited(_inFlight.remove(key));
      }
    }
  }

  /// Releases all resources, clears stored entries and in-flight trackers, and
  /// closes the [events] stream.
  ///
  /// Calling [dispose] multiple times is safe and idempotent. Subsequent
  /// operations on a disposed cache become safe no-ops.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _generation++;
    _entries.clear();
    _inFlight.clear();
    await _eventController.close();
  }

  void _evictLeastRecentlyUsed(DateTime now) {
    if (_entries.isEmpty) return;
    final lruKey = _entries.keys.first;
    final lruEntry = _entries.remove(lruKey);
    if (lruEntry == null) return;

    if (lruEntry.isExpiredAt(now)) {
      _expirations++;
      _emit(CacheExpiredEvent<K, V>(lruKey, lruEntry.value, timestamp: now));
    } else {
      _evictions++;
      _emit(CacheEvictedEvent<K, V>(lruKey, lruEntry.value, timestamp: now));
    }
  }

  void _emit(CacheEvent<K, V> event) {
    if (!_isDisposed &&
        !_eventController.isClosed &&
        _eventController.hasListener) {
      _eventController.add(event);
    }
  }
}
