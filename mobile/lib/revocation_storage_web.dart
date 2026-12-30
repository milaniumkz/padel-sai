import 'dart:convert';
import 'package:web/web.dart' as web;

// Only one-way, revocation-only proofs are persisted in web storage. Bearer
// sessions remain in memory. One key per proof avoids clobbering other tabs.
const _prefix = 'padel_sai_logout_revocation_v1:';
final _valid = RegExp(r'^[a-f0-9]{64}$');

String? readRevocations() {
  final storage = web.window.localStorage;
  final found = <String>{};
  for (var i = 0; i < storage.length && found.length < 64; i++) {
    final key = storage.key(i);
    if (key == null || !key.startsWith(_prefix)) continue;
    final proof = key.substring(_prefix.length);
    if (_valid.hasMatch(proof)) found.add(proof);
  }
  return found.isEmpty ? null : jsonEncode(found.toList());
}

void writeRevocations(String? value) {
  if (value == null) return;
  final desired = (jsonDecode(value) as List).whereType<String>().where(
    _valid.hasMatch,
  );
  for (final proof in desired) {
    web.window.localStorage.setItem('$_prefix$proof', '1');
  }
}

void acknowledgeRevocation(String proof) {
  if (_valid.hasMatch(proof)) {
    web.window.localStorage.removeItem('$_prefix$proof');
  }
}
