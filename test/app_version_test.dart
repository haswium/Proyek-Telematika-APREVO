import 'dart:io';

import 'package:aprevo/config/app_version.dart';
import 'package:aprevo/screens/server_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('versi di aplikasi sama dengan pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line, 'version: $kAppVersion+$kAppBuild');
    // Lebih besar dari APK sebelumnya (1.1.0+2), supaya bisa dipasang sebagai
    // update.
    expect(kAppBuild, greaterThan(2));
  });

  testWidgets('Tentang APREVO menampilkan dan membacakan nomor versi', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AboutAprevoRow())),
    );
    expect(find.text('Versi 1.3.7 (build 11)'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Tentang APREVO. Versi 1.3.7 (build 11)'),
      findsOneWidget,
    );
    handle.dispose();
  });
}
