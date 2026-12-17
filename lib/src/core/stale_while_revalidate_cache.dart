import 'dart:async';

import '../models/cache_event.dart';
import '../models/cache_stats.dart';
import 'ttl_cache.dart';

class _SwrRecord<V> {
  const _SwrRecord({
    required this.value,
    required this.freshUntil,
  });

  final V value;
  final DateTime freshUntil;
}

/// A Stale-While-Revalidate (SWR) in-memory cache built on top of [TtlCache].
///
/// When an entry is within its fresh [ttl], [get] returns it immediately.
/// When an entry is past [ttl] but within [staleGracePeriod], [get] returns
/// the stale value immediately while triggering a single deduplicated
/// background refresh. Once [staleGracePeriod] elapses, [get] awaits a fresh
/// fetch from the loader.
///
/// Example:
/// ```dart
/// final swr = SwrCache<String, String>(
///   ttl: const Duration(seconds: 30),
///   staleGracePeriod: const Duration(minutes: 2),
///   maxEntries: 50,
/// );
///
/// final profile = await swr.get('profile', () => api.fetchProfile());
/// await swr.dispose();
/// ```
class SwrCache<K, V> {
  /// Creates a [SwrCache] instance.
  ///
  /// - [ttl]: Duration during which an entry is considered fresh.
  /// - [staleGracePeriod]: Additional duration after [ttl] during which a
  ///   stale entry is still served immediately while refreshing in the
  ///   background.
  /// - [maxEntries]: Optional LRU capacity limit.
  /// - [clock]: Optional clock function for deterministic testing.
  /// - [onBackgroundError]: Optional callback invoked if a background
  ///   revalidation fails.
  SwrCache({
    required this.ttl,
    required this.staleGracePeriod,
    this.maxEntries,
    DateTime Function()? clock,
    this.onBackgroundError,
  }) : _clock = clock ?? DateTime.now {
    if (ttl.isNegative) {
      throw ArgumentError.value(ttl, 'ttl', 'Must be non-negative.');
    }
    if (staleGracePeriod.isNegative) {
      throw ArgumentError.value(
        staleGracePeriod,
        'staleGracePeriod',
        'Must be non-negative.',
      );
    }

    _cache = TtlCache<K, _SwrRecord<V>>(
      maxEntries: maxEntries,
      defaultTtl: ttl + staleGracePeriod,
      clock: _clock,
    );

    _eventSubscription = _cache.events.listen(_forwardEvent);
  }

  /// Duration for which a cached entry is considered fresh.
  final Duration ttl;

  /// Additional duration after [ttl] during which stale data is served
  /// immediately while a background refresh runs.
  final Duration staleGracePeriod;

  /// Maximum number of entries retained in the cache, or `null` for unbounded.
  final int? maxEntries;

  /// Optional error handler for failed background revalidations.
  final void Function(Object error, StackTrace stackTrace)? onBackgroundError;

  final DateTime Function() _clock;
  late final TtlCache<K, _SwrRecord<V>> _cache;
  late final StreamSubscription<CacheEvent<K, _SwrRecord<V>>>
      _eventSubscription;
  final Map<K, Future<V>> _inFlight = <K, Future<V>>{};
  final StreamController<CacheEvent<K, V>> _eventController =
      StreamController<CacheEvent<K, V>>.broadcast();
  int _generation = 0;
  bool _isDisposed = false;

  /// Broadcast stream of [CacheEvent]s emitted by this cache.
  Stream<CacheEvent<K, V>> get events => _eventController.stream;

  /// Current number of entries in the cache.
  int get length => _cache.length;

  /// Whether the cache is currently empty.
  bool get isEmpty => _cache.isEmpty;

  /// Whether the cache currently holds at least one entry.
  bool get isNotEmpty => _cache.isNotEmpty;

  /// Whether [dispose] has been called on this cache.
  bool get isDisposed => _isDisposed;

  /// Returns an immutable [CacheStats] snapshot.
  CacheStats get stats => _cache.stats;

  /// Inserts or updates [key] with [value].
  ///
  /// Optional [ttl] and [staleGracePeriod] override the cache defaults for
  /// this entry.
  void set(
    K key,
    V value, {
    Duration? ttl,
    Duration? staleGracePeriod,
  }) {
    if (_isDisposed) return;

    final effectiveTtl = ttl ?? this.ttl;
    final effectiveGrace = staleGracePeriod ?? this.staleGracePeriod;
    if (effectiveTtl.isNegative) {
      throw ArgumentError.value(ttl, 'ttl', 'Must be non-negative.');
    }
    if (effectiveGrace.isNegative) {
      throw ArgumentError.value(
        staleGracePeriod,
        'staleGracePeriod',
        'Must be non-negative.',
      );
    }

    final now = _clock();
    _cache.set(
      key,
      _SwrRecord<V>(
        value: value,
        freshUntil: now.add(effectiveTtl),
      ),
      ttl: effectiveTtl + effectiveGrace,
    );
  }

  /// Returns the cached value for [key] if present and within
  /// `ttl + staleGracePeriod`, without triggering a loader.
  V? getCached(K key) {
    if (_isDisposed) return null;
    return _cache.get(key)?.value;
  }

  /// Returns a value for [key] using stale-while-revalidate semantics:
  ///
  /// 1. **Fresh hit:** Returns the cached value immediately.
  /// 2. **Stale hit (within [staleGracePeriod]):** Returns the cached value
  ///    immediately and triggers a single deduplicated background refresh.
  /// 3. **Cache miss / expired past grace period:** Awaits [loader] (with
  ///    single-flight deduplication), caches the result, and returns it.
  Future<V> get(
    K key,
    Future<V> Function() loader, {
    Duration? ttl,
    Duration? staleGracePeriod,
  }) {
    if (_isDisposed) {
      return loader();
    }

    final entry = _cache.getEntry(key);
    if (entry != null) {
      final now = _clock();
      final isStale = !now.isBefore(entry.value.freshUntil);
      if (isStale) {
        _triggerBackgroundRefresh(
          key,
          loader,
          ttl: ttl,
          staleGracePeriod: staleGracePeriod,
        );
      }
      return Future<V>.value(entry.value.value);
    }

    return _getOrStartInFlight(
      key,
      loader,
      ttl: ttl,
      staleGracePeriod: staleGracePeriod,
    );
  }

  void _triggerBackgroundRefresh(
    K key,
    Future<V> Function() loader, {
    required Duration? ttl,
    required Duration? staleGracePeriod,
  }) {
    final future = _getOrStartInFlight(
      key,
      loader,
      ttl: ttl,
      staleGracePeriod: staleGracePeriod,
    );
    unawaited(
      future.then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          onBackgroundError?.call(error, stackTrace);
        },
      ),
    );
  }

  Future<V> _getOrStartInFlight(
    K key,
    Future<V> Function() loader, {
    required Duration? ttl,
    required Duration? staleGracePeriod,
  }) {
    final existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }

    final generation = _generation;
    late final Future<V> future;
    future = _executeLoader(
      key,
      loader,
      generation: generation,
      ttl: ttl,
      staleGracePeriod: staleGracePeriod,
      isCurrent: () => identical(_inFlight[key], future),
    );
    _inFlight[key] = future;
    return future;
  }

  Future<V> _executeLoader(
    K key,
    Future<V> Function() loader, {
    required int generation,
    required Duration? ttl,
    required Duration? staleGracePeriod,
    required bool Function() isCurrent,
  }) async {
    try {
      final value = await loader();
      if (!_isDisposed && generation == _generation) {
        set(key, value, ttl: ttl, staleGracePeriod: staleGracePeriod);
      }
      return value;
    } finally {
      if (isCurrent()) {
        unawaited(_inFlight.remove(key));
      }
    }
  }

  /// Returns `true` if [key] is in the cache and has not passed
  /// `ttl + staleGracePeriod`.
  bool containsKey(K key) => _cache.containsKey(key);

  /// Removes [key] from the cache and returns its value, or `null` if absent.
  V? remove(K key) => _cache.remove(key)?.value;

  /// Actively removes all entries whose `ttl + staleGracePeriod` has elapsed.
  int purgeExpired() => _cache.purgeExpired();

  /// Removes all entries from the cache.
  void clear() {
    if (_isDisposed) return;
    _generation++;
    _cache.clear();
  }

  /// Releases all resources and closes the [events] stream.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _generation++;
    _inFlight.clear();
    await _eventSubscription.cancel();
    await _cache.dispose();
    await _eventController.close();
  }

  void _forwardEvent(CacheEvent<K, _SwrRecord<V>> event) {
    if (_isDisposed ||
        _eventController.isClosed ||
        !_eventController.hasListener) {
      return;
    }

    final mapped = switch (event) {
      CacheSetEvent<K, _SwrRecord<V>>(
        :final key,
        :final value,
        :final timestamp,
        :final expiresAt,
      ) =>
        CacheSetEvent<K, V>(
          key,
          value.value,
          timestamp: timestamp,
          expiresAt: expiresAt,
        ),
      CacheHitEvent<K, _SwrRecord<V>>(
        :final key,
        :final value,
        :final timestamp,
      ) =>
        CacheHitEvent<K, V>(key, value.value, timestamp: timestamp),
      CacheMissEvent<K, _SwrRecord<V>>(:final key, :final timestamp) =>
        CacheMissEvent<K, V>(key, timestamp: timestamp),
      CacheExpiredEvent<K, _SwrRecord<V>>(
        :final key,
        :final value,
        :final timestamp,
      ) =>
        CacheExpiredEvent<K, V>(key, value.value, timestamp: timestamp),
      CacheEvictedEvent<K, _SwrRecord<V>>(
        :final key,
        :final value,
        :final timestamp,
      ) =>
        CacheEvictedEvent<K, V>(key, value.value, timestamp: timestamp),
      CacheRemovedEvent<K, _SwrRecord<V>>(
        :final key,
        :final value,
        :final timestamp,
      ) =>
        CacheRemovedEvent<K, V>(key, value.value, timestamp: timestamp),
      CacheClearedEvent<K, _SwrRecord<V>>(
        :final timestamp,
        :final clearedCount,
      ) =>
        CacheClearedEvent<K, V>(
          timestamp: timestamp,
          clearedCount: clearedCount,
        ),
    };

    _eventController.add(mapped);
  }
}
