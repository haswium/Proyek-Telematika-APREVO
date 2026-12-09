/// Versi aplikasi, sama dengan `version` di `pubspec.yaml`
/// (test/app_version_test.dart memastikan keduanya sama).
///
/// Ditampilkan di Profil > Tentang APREVO, supaya saat uji coba jelas HP
/// memakai APK yang mana. Naikkan keduanya bersamaan setiap membuat APK baru;
/// angka build (setelah `+`) harus selalu naik supaya APK bisa dipasang
/// sebagai update tanpa uninstall.
const String kAppVersion = '1.3.6';
const int kAppBuild = 10;

/// Teks versi untuk layar dan TalkBack, misalnya "Versi 1.1.0 (build 2)".
const String kAppVersionLabel = 'Versi $kAppVersion (build $kAppBuild)';
