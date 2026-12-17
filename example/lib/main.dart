import 'dart:async';

import 'package:dart_ttl_cache/dart_ttl_cache.dart';
import 'package:flutter/widgets.dart';

void main() {
  runApp(const CacheExampleApp());
}

/// Example app showcasing [TtlCache] with live Hit/Miss/Eviction counters.
class CacheExampleApp extends StatelessWidget {
  /// Creates a [CacheExampleApp].
  const CacheExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'dart_ttl_cache Demo',
      color: const Color(0xFF3F51B5),
      builder: (context, child) => const CacheDemoPage(),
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

    return Container(
      color: const Color(0xFFF5F7FA),
      padding: const EdgeInsets.all(20),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'dart_ttl_cache Demo (maxEntries: 3, TTL: 8s)',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFDADCE0)),
              ),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  _StatBadge(label: 'Hits', value: '${stats.hits}'),
                  _StatBadge(label: 'Misses', value: '${stats.misses}'),
                  _StatBadge(label: 'Evictions', value: '${stats.evictions}'),
                  _StatBadge(
                    label: 'Expirations',
                    value: '${stats.expirations}',
                  ),
                  _StatBadge(label: 'Size', value: '${stats.size}/3'),
                  _StatBadge(
                    label: 'Hit Rate',
                    value: '${stats.hitRate.toStringAsFixed(1)}%',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in const ['user_1', 'user_2', 'user_3', 'user_4'])
                  _ActionButton(
                    label: 'Fetch $id',
                    onTap: _isLoading ? null : () => _fetchUser(id),
                  ),
                _ActionButton(
                  label: 'Force Expire / Purge',
                  onTap: _purgeExpired,
                ),
                _ActionButton(
                  label: 'Clear All',
                  onTap: _clearCache,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_lastResult != null)
              Text(
                _lastResult!,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color(0xFF202124),
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'Event Stream',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF3C4043),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView.builder(
                itemCount: _logs.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    _logs[index],
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF5F6368),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$label: $value',
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Color(0xFF3F51B5),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: onTap == null
              ? const Color(0xFFBDBDBD)
              : const Color(0xFF3F51B5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFFFFFFFF),
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
