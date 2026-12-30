// Run separately on macOS (not the default test suite):
// flutter test tool/visual_test.dart --update-goldens
// Synthetic app data only, no live API. Local system fonts are not redistributed.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:padel_sai/main.dart';
import '../test/widget_test.dart' show FakeApi, MemoryStore;

void main() {
  testWidgets('four-screen visual comparison capture', (tester) async {
    final loader = FontLoader('sans-serif');
    for (final p in [
      '/System/Library/Fonts/Supplemental/Arial.ttf',
      '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
    ]) {
      final file = File(p);
      if (file.existsSync())
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
    }
    await loader.load();
    final icons = FontLoader('MaterialIcons');
    await tester.runAsync(() async {
      icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    });
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      PadelApp(api: FakeApi(), store: MemoryStore({'token': 'synthetic'})),
    );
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
      matchesGoldenFile('visual_goldens/home.png'),
    );
    await tester.tap(find.text('Забронировать корт'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('19:00'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('visual_goldens/booking.png'),
    );
    await tester.tap(find.text('Карта'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Получить QR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('visual_goldens/membership.png'),
    );
    await tester.tap(find.text('Бонусы').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('visual_goldens/bonuses.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
