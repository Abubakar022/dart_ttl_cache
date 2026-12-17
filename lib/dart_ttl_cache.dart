/// A lightweight, zero-dependency, type-safe in-memory cache for Dart and
/// Flutter with TTL expiration, LRU eviction, single-flight deduplication,
/// and Stale-While-Revalidate (SWR) support.
library;

export 'src/core/stale_while_revalidate_cache.dart';
export 'src/core/ttl_cache.dart';
export 'src/models/cache_entry.dart';
export 'src/models/cache_event.dart';
export 'src/models/cache_stats.dart';
