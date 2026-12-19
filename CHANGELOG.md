## 1.0.1

- Formatted `lib/src/core/stale_while_revalidate_cache.dart`, `lib/src/core/ttl_cache.dart`, and package files with `dart format` to satisfy pub.dev static analysis checks.

## 1.0.0

- Initial production release of `dart_ttl_cache`.
- Added `TtlCache<K, V>` with configurable `maxEntries`, `defaultTtl`, and injectable `clock`.
- Added automatic LRU (Least Recently Used) eviction when capacity is reached.
- Added single-flight async deduplication via `getOrFetch` so concurrent requests for the same key share a single loader execution.
- Added `SwrCache<K, V>` supporting stale-while-revalidate caching with `staleGracePeriod` and background refresh.
- Added `CacheEntry<V>`, `CacheStats`, and typed `CacheEvent<K, V>` broadcast events.
- Added `dispose()` for deterministic resource cleanup and leak-safe post-dispose behavior.
