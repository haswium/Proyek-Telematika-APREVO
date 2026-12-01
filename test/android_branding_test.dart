// Ikon, nama, dan splash Android memakai logo APREVO, bukan bawaan Flutter.
// Gambarnya dibuat `python tool/icons.py` lalu `dart run flutter_launcher_icons`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _res = 'android/app/src/main/res';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('nama aplikasi Android APREVO', () {
    expect(
      _read('android/app/src/main/AndroidManifest.xml'),
      contains('android:label="APREVO"'),
    );
  });

  test('adaptive icon punya foreground, latar ungu tua, dan monochrome', () {
    final xml = _read('$_res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(xml, contains('@drawable/ic_launcher_foreground'));
    expect(xml, contains('@drawable/ic_launcher_monochrome'));
    expect(_read('$_res/values/colors.xml'), contains('#2A1580'));
    for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(
        File('$_res/mipmap-$density/ic_launcher.png').existsSync(),
        isTrue,
      );
      expect(
        File('$_res/drawable-$density/ic_launcher_monochrome.png').existsSync(),
        isTrue,
      );
      expect(
        File('$_res/drawable-$density/splash_logo.png').existsSync(),
        isTrue,
      );
    }
  });

  test('splash Android 12 dan lama memakai logo APREVO di atas ungu tua', () {
    for (final folder in ['values-v31', 'values-night-v31']) {
      final styles = _read('$_res/$folder/styles.xml');
      expect(
        styles,
        contains('windowSplashScreenAnimatedIcon">@drawable/splash_logo'),
      );
      expect(
        styles,
        contains('windowSplashScreenBackground">@color/splash_background'),
      );
    }
    for (final folder in ['drawable', 'drawable-v21']) {
      final xml = _read('$_res/$folder/launch_background.xml');
      expect(xml, contains('@color/splash_background'));
      expect(xml, contains('@drawable/splash_logo'));
    }
  });
}
