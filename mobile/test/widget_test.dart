import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:padel_sai/main.dart';
import 'package:padel_sai/api.dart';
import 'package:padel_sai/logout_queue.dart';

class MemoryStore implements SessionStore {
  final Map<String, String> data;
  MemoryStore(this.data);
  @override
  Future<String?> read(String k) async => data[k];
  @override
  Future<void> write(String k, String? v) async {
    if (v == null) {
      data.remove(k);
    } else {
      data[k] = v;
    }
  }
}

class FakeApi implements ClubApi {
  @override
  String? token;
  final calls = <String>[];
  final Json me = {
    'user': {'name': 'Алексей', 'phone': '+77000000000', 'language': 'ru'},
    'upcoming': {'starts_at': '2026-12-30T13:00:00Z', 'court_name': 'Корт 2'},
    'membership': {
      'active': true,
      'remaining': 4,
      'allowance': 8,
      'limit_type': 'visits',
      'valid_until': '2027-01-28T10:00:00Z',
    },
    'bonusBalance': 1250,
    'club': {},
  };
  @override
  Future<dynamic> get(String path) async {
    calls.add(path);
    if (path == 'me') return me;
    if (path.startsWith('slots?')) {
      return [
        {
          'court_id': 'court-2',
          'name': 'Корт 2',
          'type': 'Double',
          'starts_at': '2026-12-30T12:00:00Z',
          'price_kzt': 10000,
        },
        {
          'court_id': 'court-2',
          'name': 'Корт 2',
          'type': 'Double',
          'starts_at': '2026-12-30T13:00:00Z',
          'price_kzt': 10000,
        },
        {
          'court_id': 'court-2',
          'name': 'Корт 2',
          'type': 'Double',
          'starts_at': '2026-12-30T14:00:00Z',
          'price_kzt': 10000,
        },
        {
          'court_id': 'court-2',
          'name': 'Корт 2',
          'type': 'Double',
          'starts_at': '2026-12-30T15:00:00Z',
          'price_kzt': 10000,
        },
      ];
    }
    if (path == 'bookings') return [];
    if (path == 'me/bonuses') {
      return {
        'balance': 1250,
        'history': [
          {
            'operation': 'earn',
            'delta': 250,
            'created_at': '2026-12-28T10:00:00Z',
          },
          {
            'operation': 'redeem',
            'delta': -500,
            'created_at': '2026-12-27T10:00:00Z',
          },
        ],
      };
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, Json body) async {
    calls.add(path);
    if (path == 'auth/request') return {'challengeId': 'synthetic'};
    if (path == 'auth/verify') return {'token': 'synthetic-token'};
    if (path == 'me/qr') {
      return {
        'qr': 'synthetic-qr-token',
        'expiresAt': DateTime.now()
            .add(const Duration(seconds: 90))
            .toIso8601String(),
      };
    }
    return {'ok': true};
  }
}

class SwitchingApi extends FakeApi {
  bool online = true;
  final revoked = <String>{};
  final revocationAuth = <String?>[];
  int loginCount = 0;
  @override
  Future<dynamic> post(String path, Json body) async {
    if (path == 'auth/revoke-pending') {
      revocationAuth.add(token);
      if (!online) throw const ApiError('NETWORK_UNAVAILABLE', 0);
      revoked.add(body['proof'] as String);
      return {'ok': true};
    }
    if (path == 'auth/verify') {
      loginCount++;
      return {'token': 'b' * 43};
    }
    return super.post(path, body);
  }

  @override
  Future<dynamic> get(String path) async {
    if (path == 'me') {
      final result = Map<String, dynamic>.from(me);
      result['user'] = {
        'name': token == 'a' * 43 ? 'Алексей' : 'Борис',
        'phone': '+77000000000',
        'language': 'ru',
      };
      return result;
    }
    if (path == 'me/inbox') {
      return [
        {
          'kind': token == 'a' * 43 ? 'booking_confirmed' : 'bonus_earned',
          'created_at': '2026-12-30T10:00:00Z',
        },
      ];
    }
    return super.get(path);
  }
}

class AcceptanceApi extends FakeApi {
  final saved = <Json>[];
  int submits = 0;
  bool dropFirst = true;
  @override
  Future<dynamic> get(String path) async {
    if (path == 'bookings') return saved;
    if (path == 'public/links') {
      return {
        'supportUrl': 'https://support.example.invalid',
        'privacyUrl': 'https://privacy.example.invalid',
        'termsUrl': 'https://terms.example.invalid',
      };
    }
    if (path.startsWith('slots?')) {
      final rows = List<dynamic>.from(await super.get(path));
      rows.add({
        'court_id': 'court-1',
        'name': 'Корт 1',
        'type': 'Single',
        'starts_at': '2026-12-30T14:30:00Z',
        'price_kzt': 12000,
      });
      return rows;
    }
    return super.get(path);
  }

  @override
  Future<dynamic> post(String path, Json body) async {
    if (path == 'bookings') {
      submits++;
      saved.add({
        'id': 'synthetic-confirmed',
        'request_key': body['requestKey'],
        'court_name': 'Корт 2',
        'starts_at': body['startsAt'],
        'price_kzt': body['priceKzt'],
        'status': 'confirmed',
        'paid_at': null,
      });
      if (dropFirst) {
        dropFirst = false;
        throw const ApiError('NETWORK_TIMEOUT', 0);
      }
      return saved.last;
    }
    if (path == 'me/profile') {
      me['user']['language'] = body['language'];
      me['user']['name'] = body['name'];
      return me;
    }
    return super.post(path, body);
  }
}

void main() {
  testWidgets('WhatsApp login follows phone, consent, code, then club', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi();
    await tester.pumpWidget(PadelApp(api: api, store: MemoryStore({})));
    await tester.pumpAndSettle();
    expect(find.text('Получить код в WhatsApp'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '+77000000000');
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.ensureVisible(find.text('Получить код в WhatsApp'));
    await tester.tap(find.text('Получить код в WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.text('Код из WhatsApp'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Войти'));
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Привет, Алексей!'), findsOneWidget);
    expect(
      api.calls,
      containsAllInOrder(['auth/request', 'auth/verify', 'me']),
    );
  });
  testWidgets('four tabs and booking request use server data', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi();
    await tester.pumpWidget(
      PadelApp(api: api, store: MemoryStore({'token': 'synthetic'})),
    );
    await tester.pumpAndSettle();
    expect(find.text('Привет, Алексей!'), findsOneWidget);
    await tester.tap(find.text('Забронировать корт'));
    await tester.pumpAndSettle();
    expect(find.text('Бронирование'), findsOneWidget);
    await tester.tap(find.text('19:00'));
    await tester.pumpAndSettle();
    expect(find.text('Итого: 10 000 тг'), findsOneWidget);
    await tester.tap(find.text('Подтвердить бронь'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('bookings'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Карта'));
    await tester.pumpAndSettle();
    expect(find.text('Мой абонемент'), findsOneWidget);
    await tester.tap(find.text('Бонусы').last);
    await tester.pumpAndSettle();
    expect(find.text('Мои бонусы'), findsOneWidget);
    expect(find.text('1 250'), findsWidgets);
  });
  testWidgets('offline logout, signed-out retry, B login and inbox isolation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = SwitchingApi();
    final store = MemoryStore({'token': 'a' * 43});
    await tester.pumpWidget(PadelApp(api: api, store: store));
    await tester.pumpAndSettle();
    expect(find.text('Привет, Алексей!'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.notifications_none).first);
    await tester.pumpAndSettle();
    expect(find.text('Бронь подтверждена'), findsOneWidget);
    Navigator.of(tester.element(find.text('Бронь подтверждена'))).pop();
    await tester.pumpAndSettle();
    api.online = false;
    await tester.tap(find.byIcon(Icons.account_circle_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Выйти'));
    await tester.tap(find.text('Выйти'));
    await tester.pumpAndSettle();
    expect(api.token, isNull);
    expect(store.data['token'], isNull);
    expect(find.text('Привет, Алексей!'), findsNothing);
    expect(
      store.data[LogoutQueue.storageKey],
      contains(LogoutQueue.proof('a' * 43)),
    );
    expect(api.revoked, isEmpty);
    api.online = true;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(api.revoked, contains(LogoutQueue.proof('a' * 43)));
    expect(api.token, isNull);
    expect(store.data[LogoutQueue.storageKey], isNull);
    await tester.enterText(find.byType(TextField), '+77000000000');
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.ensureVisible(find.text('Получить код в WhatsApp'));
    await tester.tap(find.text('Получить код в WhatsApp'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Войти'));
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Привет, Борис!'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.notifications_none).first);
    await tester.pumpAndSettle();
    expect(find.text('Начислены бонусы'), findsOneWidget);
    expect(find.text('Бронь подтверждена'), findsNothing);
    expect(api.revocationAuth, everyElement(isNull));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('restart during logout never reopens A and retries proof', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = SwitchingApi()..online = false;
    final a = 'a' * 43;
    final store = MemoryStore({'token': a});
    final queue = LogoutQueue(api, store);
    await queue.remember(a);
    await tester.pumpWidget(PadelApp(api: api, store: store));
    await tester.pumpAndSettle();
    expect(api.token, isNull);
    expect(find.text('Привет, Алексей!'), findsNothing);
    expect(find.text('Получить код в WhatsApp'), findsOneWidget);
    expect(store.data['token'], isNull);
    expect(store.data[LogoutQueue.storageKey], contains(LogoutQueue.proof(a)));
    api.online = true;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(api.revoked, contains(LogoutQueue.proof(a)));
    expect(store.data[LogoutQueue.storageKey], isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'acceptance: type filter and response loss reconcile original booking',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = AcceptanceApi(), store = MemoryStore({'token': 'synthetic'});
      await tester.pumpWidget(PadelApp(api: api, store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Забронировать корт'));
      await tester.pumpAndSettle();
      expect(find.text('Тип корта'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Double').last);
      await tester.pumpAndSettle();
      expect(find.text('Корт 1 · Single'), findsNothing);
      await tester.tap(find.text('19:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Подтвердить бронь'));
      await tester.pumpAndSettle();
      expect(api.submits, 1);
      expect(store.data['pending_booking'], isNotNull);
      expect(find.text('Проверить / повторить бронь'), findsOneWidget);
      await tester.tap(find.text('Проверить / повторить бронь'));
      await tester.pumpAndSettle();
      expect(api.submits, 1);
      expect(store.data['pending_booking'], isNull);
      await tester.ensureVisible(find.text('Не оплачено'));
      expect(find.text('Не оплачено'), findsOneWidget);
    },
  );
  testWidgets('acceptance: support policy links and Kazakh navigation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = AcceptanceApi();
    await tester.pumpWidget(
      PadelApp(api: api, store: MemoryStore({'token': 'synthetic'})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.account_circle_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Условия и политика'));
    await tester.tap(find.text('Условия и политика'));
    await tester.pumpAndSettle();
    expect(find.text('Политика конфиденциальности'), findsOneWidget);
    expect(find.text('Условия клуба'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Сәлем, Алексей!'), findsOneWidget);
  });
}
