import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'api.dart';

/// Persistent, bounded one-way revocation proofs. Never stores a bearer token.
class LogoutQueue {
  static const storageKey = 'pending_logout_revocations_v1';
  static const maxPending = 64;
  final ClubApi api;
  final SessionStore store;
  final Set<String> _pending = {};
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  Future<bool>? _draining;
  bool _storageFailed = false;
  bool _readFailed = false;

  LogoutQueue(this.api, this.store);
  static String proof(String bearer) {
    final h = sha256.convert(utf8.encode(bearer)).toString();
    return sha256.convert(utf8.encode('padel-sai-logout-v1:$h')).toString();
  }

  Future<void> load() => _loading ??= _load();
  Future<void> _load() async {
    try {
      await _writes;
      final raw = await store.read(storageKey);
      _readFailed = false;
      if (raw == null) return;
      final items = jsonDecode(raw);
      if (items is List) {
        _pending.addAll(
          items
              .whereType<String>()
              .where(
                (s) =>
                    RegExp(r'^[a-f0-9]{64}$').hasMatch(s) &&
                    !_pending.contains(s),
              )
              .take(maxPending - _pending.length),
        );
      }
    } catch (_) {
      _readFailed = true;
    }
  }

  bool get pending => _pending.isNotEmpty;
  bool containsBearer(String bearer) => _pending.contains(proof(bearer));
  bool get pushBlocked => pending || _storageFailed || _readFailed;
  Future<void> _persist() {
    final snapshot = _pending.isEmpty ? null : jsonEncode(_pending.toList());
    _writes = _writes.then((_) async {
      try {
        await store.write(storageKey, snapshot);
        _storageFailed = false;
      } catch (_) {
        _storageFailed = true;
      }
    });
    return _writes;
  }

  /// Stores before the local session is cleared. A full queue never evicts
  /// an unresolved proof: callers retry the current proof immediately.
  Future<bool> remember(String bearer) async {
    await load();
    await _load();
    final value = proof(bearer);
    if (_pending.length >= maxPending && !_pending.contains(value)) {
      try {
        final result = await api.post('auth/revoke-pending', {'proof': value});
        return result is Map && result['ok'] == true;
      } catch (_) {
        _storageFailed = true;
        return false;
      }
    }
    _pending.add(value);
    if (!_readFailed) await _persist();
    return !_storageFailed && !_readFailed;
  }

  Future<bool> drain() =>
      _draining ??= _drain().whenComplete(() => _draining = null);
  Future<bool> _drain() async {
    await load();
    await _load();
    for (final value in _pending.toList()) {
      try {
        final result = await api.post('auth/revoke-pending', {'proof': value});
        if (result is! Map || result['ok'] != true) break;
        // Web removes only the acknowledged proof key, never other tabs' entries.
        final target = store;
        if (target is RevocationProofStore) {
          await (target as RevocationProofStore).acknowledgeRevocation(value);
        }
        _pending.remove(value);
        if (!_readFailed) await _persist();
      } catch (_) {
        // Keep the exact unresolved proof for retry; never swap API bearer.
        break;
      }
    }
    if (!_readFailed && _storageFailed) await _persist();
    // More than one tab can have queued entries; load the next bounded batch.
    await _load();
    return !pushBlocked;
  }
}
