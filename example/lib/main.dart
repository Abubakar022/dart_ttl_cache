import 'dart:async';

import 'package:dart_ttl_cache/dart_ttl_cache.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const CacheExampleApp());
}

/// Example app showcasing [TtlCache] with live Hit/Miss/Eviction counters.
class CacheExampleApp extends StatelessWidget {
  /// Creates a [CacheExampleApp].
  const CacheExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dart_ttl_cache Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const CacheDemoPage(),
    );
  }
}

/// Interactive demo page for simulated API response caching.
class CacheDemoPage extends StatefulWidget {
  /// Creates a [CacheDemoPage].
  const CacheDemoPage({super.key});

  @override
  State<CacheDemoPage> createState() => _CacheDemoPageState();
}

class _CacheDemoPageState extends State<CacheDemoPage> {
  final TtlCache<String, String> _cache = TtlCache<String, String>(
    maxEntries: 3,
    defaultTtl: const Duration(seconds: 8),
  );

  final List<String> _logs = <String>[];
  late final StreamSubscription<CacheEvent<String, String>> _subscription;
  int _apiCallCount = 0;
  bool _isLoading = false;
  String? _lastResult;

  @override
  void initState() {
    super.initState();
    _subscription = _cache.events.listen((event) {
      if (!mounted) return;
      setState(() {
        _logs.insert(0, '${event.type.name.toUpperCase()}: $event');
        if (_logs.length > 15) {
          _logs.removeLast();
        }
      });
    });
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    unawaited(_cache.dispose());
    super.dispose();
  }

  Future<void> _fetchUser(String userId) async {
    setState(() => _isLoading = true);
    try {
      final value = await _cache.getOrFetch(userId, () async {
        _apiCallCount++;
        await Future<void>.delayed(const Duration(milliseconds: 350));
        return 'Profile for $userId (API call #$_apiCallCount)';
      });
      if (!mounted) return;
      setState(() => _lastResult = value);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _purgeExpired() {
    final purged = _cache.purgeExpired();
    setState(() {
      _lastResult = 'Purged $purged expired entries.';
    });
  }

  void _clearCache() {
    _cache.clear();
    setState(() {
      _lastResult = 'Cache cleared.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final stats = _cache.stats;

    return Scaffold(
      appBar: AppBar(title: const Text('dart_ttl_cache Demo')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cache Stats (maxEntries: 3, TTL: 8s)',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Chip(label: Text('Hits: ${stats.hits}')),
                        Chip(label: Text('Misses: ${stats.misses}')),
                        Chip(label: Text('Evictions: ${stats.evictions}')),
                        Chip(label: Text('Expirations: ${stats.expirations}')),
                        Chip(label: Text('Size: ${stats.size}/3')),
                        Chip(
                          label: Text(
                            'Hit Rate: ${stats.hitRate.toStringAsFixed(1)}%',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in const ['user_1', 'user_2', 'user_3', 'user_4'])
                  FilledButton(
                    onPressed: _isLoading ? null : () => _fetchUser(id),
                    child: Text('Fetch $id'),
                  ),
                OutlinedButton(
                  onPressed: _purgeExpired,
                  child: const Text('Force Expire / Purge'),
                ),
                OutlinedButton(
                  onPressed: _clearCache,
                  child: const Text('Clear All'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isLoading) const LinearProgressIndicator(),
            if (_lastResult != null) ...[
              const SizedBox(height: 8),
              Text(
                _lastResult!,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Event Stream',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Expanded(
              child: ListView.builder(
                itemCount: _logs.length,
                itemBuilder: (context, index) => Text(
                  _logs[index],
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
