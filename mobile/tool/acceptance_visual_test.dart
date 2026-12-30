// Device-sized synthetic captures for supplementary screens (not original concept).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:padel_sai/main.dart';
import '../test/widget_test.dart' show FakeApi, MemoryStore;

Future<void> fonts(WidgetTester tester) async {
  final loader = FontLoader('sans-serif');
  for (final p in [
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
  ]) {
    final f = File(p);
    if (f.existsSync()) {
      loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
  }
  await loader.load();
  final icons = FontLoader('MaterialIcons');
  await tester.runAsync(() async {
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
}

void main() {
  testWidgets(
    'supplementary login/profile/inbox screens stay coherent at 390x844',
    (tester) async {
      await fonts(tester);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(PadelApp(api: FakeApi(), store: MemoryStore({})));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/court.png'),
          tester.element(find.byType(Scaffold)),
        );
      });
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('acceptance_goldens/login.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        PadelApp(api: FakeApi(), store: MemoryStore({'token': 'synthetic'})),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.account_circle_outlined));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile('acceptance_goldens/profile.png'),
      );
      Navigator.of(tester.element(find.text('Профиль'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.notifications_none).first);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile('acceptance_goldens/inbox.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
