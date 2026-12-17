import 'package:flutter/foundation.dart';

/// An immutable snapshot of a cached value and its lifecycle timestamps.
///
/// ```dart
/// final entry = CacheEntry<String>(
///   value: 'hello',
///   createdAt: DateTime.now(),
///   expiresAt: DateTime.now().add(const Duration(minutes: 5)),
///   lastAccessedAt: DateTime.now(),
/// );
/// print(entry.isExpired); // false
/// ```
@immutable
class CacheEntry<V> {
  /// Creates an immutable [CacheEntry].
  const CacheEntry({
    required this.value,
    required this.createdAt,
    required this.expiresAt,
    required this.lastAccessedAt,
  });

  /// The cached value.
  final V value;

  /// The timestamp when this entry was originally inserted or overwritten.
  final DateTime createdAt;

  /// The timestamp when this entry expires, or `null` if it never expires.
  final DateTime? expiresAt;

  /// The timestamp when this entry was last read or inserted.
  final DateTime lastAccessedAt;

  /// Whether this entry is expired relative to `DateTime.now()`.
  bool get isExpired => isExpiredAt(DateTime.now());

  /// Whether this entry is expired at the given [timestamp].
  ///
  /// Returns `false` if [expiresAt] is `null`. Returns `true` when
  /// [timestamp] is at or after [expiresAt].
  bool isExpiredAt(DateTime timestamp) {
    final expiry = expiresAt;
    if (expiry == null) return false;
    return !timestamp.isBefore(expiry);
  }

  /// Returns a copy of this entry with updated fields.
  CacheEntry<V> copyWith({
    V? value,
    DateTime? createdAt,
    DateTime? expiresAt,
    DateTime? lastAccessedAt,
  }) {
    return CacheEntry<V>(
      value: value ?? this.value,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CacheEntry<V> &&
        other.value == value &&
        other.createdAt == createdAt &&
        other.expiresAt == expiresAt &&
        other.lastAccessedAt == lastAccessedAt;
  }

  @override
  int get hashCode => Object.hash(value, createdAt, expiresAt, lastAccessedAt);

  @override
  String toString() {
    return 'CacheEntry(value: $value, createdAt: $createdAt, '
        'expiresAt: $expiresAt, lastAccessedAt: $lastAccessedAt)';
  }
}
