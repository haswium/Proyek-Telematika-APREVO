// Layar awal: Odi besar di tengah, latar gradasi tanpa gelembung, logo dan
// tagline baru, animasi yang berhenti kalau "Hapus animasi" aktif, dan
// tagline yang sama di web dan README.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/config/brand.dart';
import 'package:aprevo/screens/welcome_screen.dart';
import 'package:aprevo/widgets/mascot.dart';
import 'package:aprevo/widgets/playful.dart';

import 'fake_server.dart';

Widget _welcome({bool animations = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: !animations),
    child: child!,
  ),
  home: const WelcomeScreen(),
);

List<String> _traversal(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty) node.label,
];

void main() {
  testWidgets('sambutan: urutan TalkBack tanpa hiasan', (tester) async {
    tallScreen(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_welcome());
    // Animasi mati: semuanya diam, jadi pumpAndSettle selesai.
    await tester.pumpAndSettle();

    expect(_traversal(tester), [
      'APREVO',
      kAppTagline,
      'Hai, aku Odi! APREVO adalah media belajar interaktif yang dirancang '
          'untuk belajar dengan TalkBack.',
      'Masuk',
      'Daftar',
    ]);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.namesRoute == true &&
            w.properties.header == true,
      ),
      findsOneWidget,
    );

    // Odi besar dan melambai, tetapi hiasan.
    final odi = tester.widget<Mascot>(find.byType(Mascot));
    expect(odi.wave, isTrue);
    expect(odi.decorative, isTrue);
    expect(odi.size, greaterThanOrEqualTo(200));
    expect(find.bySemanticsLabel(RegExp('maskot')), findsNothing);

    // Latar gradasi baru, tanpa lengkung atau gelembung.
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is WelcomeBackdropPainter,
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('dengan animasi: tagline tetap terbaca selama Odi muncul', (
    tester,
  ) async {
    tallScreen(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_welcome(animations: true));
    await tester.pump(const Duration(milliseconds: 50));
    expect(_traversal(tester), contains(kAppTagline));
    expect(_traversal(tester), contains('Masuk'));
    // Odi terus melambai: tunggu sebentar saja, jangan pumpAndSettle.
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(BounceIn), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    handle.dispose();
  });

  test('tagline sama di web, manifest, dan README; tagline lama hilang', () {
    for (final path in ['web/index.html', 'web/manifest.json', 'README.md']) {
      expect(
        File(path).readAsStringSync(),
        contains(kAppTagline),
        reason: path,
      );
    }
    final old = RegExp(
      r'Belajar lebih mudah|Audio-first Inclusive|tanpa batas penglihatan',
    );
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      expect(file.readAsStringSync(), isNot(contains(old)), reason: file.path);
    }
  });
}
