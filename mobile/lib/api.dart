import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'revocation_storage_stub.dart'
    if (dart.library.js_interop) 'revocation_storage_web.dart'
    as logout_storage;

typedef Json = Map<String, dynamic>;

class ApiError implements Exception {
  final String code;
  final int status;
  const ApiError(this.code, this.status);
}

abstract class ClubApi {
  String? token;
  Future<dynamic> get(String path);
  Future<dynamic> post(String path, Json body);
}

class HttpClubApi implements ClubApi {
  @override
  String? token;
  final String base;
  final http.Client _client;
  HttpClubApi({String? base, http.Client? client})
    : base = base ?? const String.fromEnvironment('API_BASE_URL'),
      _client = client ?? http.Client();
  @override
  Future<dynamic> get(String path) => _request('GET', path, null);
  @override
  Future<dynamic> post(String path, Json body) => _request('POST', path, body);
  Future<dynamic> _request(String method, String path, Json? body) async {
    if (base.isEmpty) throw const ApiError('SERVER_NOT_CONFIGURED', 0);
    final uri = Uri.parse(
      '${base.replaceAll(RegExp(r'/+$'), '')}/api/v1/$path',
    );
    if (kReleaseMode && uri.scheme != 'https') {
      throw const ApiError('HTTPS_REQUIRED', 0);
    }
    try {
      final req = http.Request(method, uri)
        ..headers.addAll({
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        });
      if (body != null) req.body = jsonEncode(body);
      final response = await http.Response.fromStream(
        await _client.send(req).timeout(const Duration(seconds: 12)),
      ).timeout(const Duration(seconds: 15));
      dynamic data;
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        throw ApiError('SERVER_UNAVAILABLE', response.statusCode);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiError(
          (data is Map ? data['error']?.toString() : null) ?? 'REQUEST_FAILED',
          response.statusCode,
        );
      }
      return data;
    } on TimeoutException {
      throw const ApiError('NETWORK_TIMEOUT', 0);
    } on http.ClientException {
      throw const ApiError('NETWORK_UNAVAILABLE', 0);
    }
  }
}

abstract class SessionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

abstract class RevocationProofStore {
  Future<void> acknowledgeRevocation(String proof);
}

class SecureSessionStore implements SessionStore, RevocationProofStore {
  final FlutterSecureStorage _store = const FlutterSecureStorage();
  final Map<String, String> _web = {};
  static const _revocationKey = 'pending_logout_revocations_v1';
  @override
  Future<void> acknowledgeRevocation(String proof) async {
    if (kIsWeb) logout_storage.acknowledgeRevocation(proof);
  }

  @override
  Future<String?> read(String key) async {
    if (kIsWeb && key == _revocationKey) {
      return logout_storage.readRevocations();
    }
    return kIsWeb ? _web[key] : await _store.read(key: key);
  }

  @override
  Future<void> write(String key, String? value) async {
    if (kIsWeb) {
      if (key == _revocationKey) {
        logout_storage.writeRevocations(value);
        return;
      }
      if (value == null) {
        _web.remove(key);
      } else {
        _web[key] = value;
      }
      return;
    }
    if (value == null) {
      await _store.delete(key: key);
    } else {
      await _store.write(key: key, value: value);
    }
  }
}
