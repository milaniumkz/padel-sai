import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:padel_sai/api.dart';
import 'package:padel_sai/logout_queue.dart';
import 'widget_test.dart' show MemoryStore;

class RevocationApi implements ClubApi {
  @override
  String? token;
  bool online = true;
  Completer<void>? gate;
  final seen = <String>[];
  final authAtRequest = <String?>[];
  @override
  Future<dynamic> get(String path) async => {};
  @override
  Future<dynamic> post(String path, Json body) async {
    expect(path, 'auth/revoke-pending');
    seen.add(body['proof'] as String);
    authAtRequest.add(token);
    if (!online) throw const ApiError('NETWORK_UNAVAILABLE', 0);
    await gate?.future;
    return {'ok': true};
  }
}

void main() {
  final a = 'a' * 43, b = 'b' * 43;
  test(
    'offline proof survives restart; reconnect signed out never swaps bearer',
    () async {
      final store = MemoryStore({});
      final api = RevocationApi()..online = false;
      final first = LogoutQueue(api, store);
      expect(await first.remember(a), isTrue);
      expect(await first.drain(), isFalse);
      expect(store.data[LogoutQueue.storageKey], isNot(contains(a)));
      expect(jsonDecode(store.data[LogoutQueue.storageKey]!), [
        LogoutQueue.proof(a),
      ]);
      final restored = LogoutQueue(api, store);
      await restored.load();
      expect(restored.containsBearer(a), isTrue);
      expect(restored.pushBlocked, isTrue);
      api.online = true;
      expect(await restored.drain(), isTrue);
      expect(api.authAtRequest, everyElement(isNull));
      expect(store.data.containsKey(LogoutQueue.storageKey), isFalse);
    },
  );
  test(
    'account B bearer never replaced and concurrent enqueue is not lost',
    () async {
      final store = MemoryStore({});
      final api = RevocationApi()..token = b;
      final queue = LogoutQueue(api, store);
      await queue.remember(a);
      api.gate = Completer<void>();
      final first = queue.drain();
      await Future<void>.delayed(Duration.zero);
      await queue.remember(b);
      api.gate!.complete();
      expect(await first, isFalse);
      expect(queue.containsBearer(b), isTrue);
      expect(queue.containsBearer(a), isFalse);
      expect(await queue.drain(), isTrue);
      expect(api.authAtRequest, everyElement(b));
      expect(api.seen, [LogoutQueue.proof(a), LogoutQueue.proof(b)]);
    },
  );
  test(
    'online logout removes proof only after success; bad response kept',
    () async {
      final api = RevocationApi(), store = MemoryStore({});
      final queue = LogoutQueue(api, store);
      await queue.remember(a);
      expect(await queue.drain(), isTrue);
      expect(queue.pushBlocked, isFalse);
      expect(store.data.containsKey(LogoutQueue.storageKey), isFalse);
    },
  );
}
