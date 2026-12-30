import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:padel_sai/main.dart';
import 'package:padel_sai/api.dart';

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
}
