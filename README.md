# dart_ttl_cache

Stop making redundant API calls, repeating slow lookups, and growing unbounded in-memory maps in your Dart and Flutter apps.
`dart_ttl_cache` gives you a zero-dependency, type-safe in-memory cache with **TTL expiration**, **LRU eviction**, **single-flight deduplication**, and **Stale-While-Revalidate (SWR)** support.

---

## 5-Minute Quick Start

Add `dart_ttl_cache` to your `pubspec.yaml`:

```yaml
dependencies:
  dart_ttl_cache: ^1.0.0
```

Then copy-paste and run:

```dart
import 'package:dart_ttl_cache/dart_ttl_cache.dart';

Future<void> main() async {
  final cache = TtlCache<String, String>(
    maxEntries: 100,
    defaultTtl: const Duration(minutes: 5),
  );

  // 1. Basic set & get
  cache.set('greeting', 'Hello, Flutter!');
  print(cache.get('greeting')); // Hello, Flutter!

  // 2. Single-flight async fetch (10 concurrent calls -> 1 loader execution)
  final results = await Future.wait(
    List.generate(
      10,
      (_) => cache.getOrFetch('user_42', () async {
        // Simulated API call
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return 'Ada Lovelace';
      }),
    ),
  );
  print(results.first); // Ada Lovelace

  // 3. Inspect live cache statistics
  print('Hits: ${cache.stats.hits}, Misses: ${cache.stats.misses}');
  print('Hit rate: ${cache.stats.hitRate.toStringAsFixed(1)}%');

  await cache.dispose();
}
```

---

## Which Caching Strategy Do You Need?

| Feature | What It Does | When to Use It |
| :--- | :--- | :--- |
| **TTL (Time-To-Live)** | Automatically expires entries after a fixed duration. | Data that goes stale over time (auth tokens, prices, weather). |
| **LRU (Least Recently Used)** | Evicts the oldest unused item when `maxEntries` is reached. | Bounding memory usage for large lists, images, or search results. |
| **Single-Flight (`getOrFetch`)** | Shares one in-flight `Future` across concurrent callers for the same key. | Preventing duplicate API calls when multiple widgets request the same data at once. |
| **Stale-While-Revalidate (`SwrCache`)** | Returns slightly stale data instantly while refreshing in the background. | Instant UI responsiveness for feeds, profiles, and dashboards. |

---

## Real-World Example: API Response Caching with Auto-Refresh

Use `SwrCache` when you want instant UI responses even after the fresh TTL expires, while quietly updating the cache in the background:

```dart
import 'package:dart_ttl_cache/dart_ttl_cache.dart';

class UserRepository {
  UserRepository()
      : _cache = SwrCache<String, Map<String, dynamic>>(
          ttl: const Duration(seconds: 30),
          staleGracePeriod: const Duration(minutes: 5),
          maxEntries: 200,
          onBackgroundError: (error, stackTrace) {
            // Log background refresh failures without crashing the UI
            print('Background refresh failed: $error');
          },
        );

  final SwrCache<String, Map<String, dynamic>> _cache;

  Future<Map<String, dynamic>> getUserProfile(String userId) {
    return _cache.get(
      'user:$userId',
      () async {
        // Replace with your HTTP client call
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return <String, dynamic>{'id': userId, 'name': 'Grace Hopper'};
      },
    );
  }

  Future<void> dispose() => _cache.dispose();
}
```

---

## Listening to Cache Events

Both `TtlCache` and `SwrCache` expose a broadcast `events` stream for logging, analytics, or debugging:

```dart
cache.events.listen((event) {
  switch (event) {
    case CacheHitEvent(:final key):
      print('HIT: $key');
    case CacheMissEvent(:final key):
      print('MISS: $key');
    case CacheEvictedEvent(:final key):
      print('EVICTED (LRU): $key');
    case CacheExpiredEvent(:final key):
      print('EXPIRED (TTL): $key');
    default:
      break;
  }
});
```

---

## Deterministic Testing

Pass a custom `clock` function to test TTL expiration without slow `Future.delayed` calls:

```dart
var now = DateTime(2026, 1, 1, 12, 0, 0);
final cache = TtlCache<String, int>(
  defaultTtl: const Duration(seconds: 10),
  clock: () => now,
);

cache.set('token', 123);
now = now.add(const Duration(seconds: 11));
print(cache.get('token')); // null (expired deterministically!)
```

---

## License

MIT License. See [LICENSE](LICENSE) for details.
