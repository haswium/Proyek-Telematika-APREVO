import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

/// Pengaturan yang disimpan di perangkat: alamat server, efek bunyi, akun
/// yang sudah melihat tur Odi, dan materi terakhir yang dibuka.
///
/// [load] dipanggil sekali di `main()`. Widget test tidak menjalankan
/// `main()`, jadi di tes nilainya bawaan dan tidak ada yang disimpan.
class Settings {
  Settings._();

  static const String _baseUrlKey = 'api_base_url';
  static const String _soundKey = 'sound_effects';
  static const String _tourKey = 'odi_tour_seen_emails';
  static const String _lastMaterialKey = 'last_material';

  static SharedPreferences? _prefs;

  static String? _savedBaseUrl;
  static bool _soundEffects = true;
  static final Set<String> _tourSeen = {};

  /// Materi terakhir yang dibuka siswa, per akun: "email|id materi".
  static final Map<String, String> _lastMaterial = {};

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _savedBaseUrl = prefs.getString(_baseUrlKey);
      if (_isRetired(_savedBaseUrl)) {
        // Alamat server lama yang sudah dimatikan: kembali ke bawaan.
        _savedBaseUrl = null;
        await prefs.remove(_baseUrlKey);
      }
      _soundEffects = prefs.getBool(_soundKey) ?? true;
      _tourSeen.addAll(prefs.getStringList(_tourKey) ?? const []);
      for (final entry in prefs.getStringList(_lastMaterialKey) ?? const []) {
        final split = entry.lastIndexOf('|');
        if (split > 0) {
          _lastMaterial[entry.substring(0, split)] = entry.substring(split + 1);
        }
      }
    } catch (_) {
      // Penyimpanan tidak tersedia: pakai nilai bawaan.
    }
  }

  static bool _isRetired(String? url) {
    if (url == null) return false;
    final clean = url.trim().replaceAll(RegExp(r'/+$'), '').toLowerCase();
    return ApiConfig.retiredBaseUrls.contains(clean);
  }

  /// Alamat backend yang dipakai sekarang.
  static String get baseUrl => _savedBaseUrl ?? ApiConfig.defaultBaseUrl;

  /// `true` kalau pengguna mengganti alamat bawaan.
  static bool get hasCustomBaseUrl => _savedBaseUrl != null;

  /// [url] `null` mengembalikan alamat bawaan.
  static Future<void> setBaseUrl(String? url) async {
    _savedBaseUrl = url;
    try {
      if (url == null) {
        await _prefs?.remove(_baseUrlKey);
      } else {
        await _prefs?.setString(_baseUrlKey, url);
      }
    } catch (_) {}
  }

  /// Bunyi pendek saat jawaban benar atau salah. Menyala secara bawaan,
  /// bisa dimatikan di Profil.
  static bool get soundEffects => _soundEffects;

  static Future<void> setSoundEffects(bool on) async {
    _soundEffects = on;
    try {
      await _prefs?.setBool(_soundKey, on);
    } catch (_) {}
  }

  /// `false` mematikan tur Odi otomatis. Tes mematikannya (lihat
  /// `test/flutter_test_config.dart`), kecuali tes tur sendiri.
  static bool offerTour = true;

  /// Tur Odi diputar otomatis sekali per akun di perangkat ini. Setelah itu
  /// hanya lewat tombol "Putar ulang panduan Odi" di Profil.
  static bool tourSeen(String email) => _tourSeen.contains(email);

  static Future<void> markTourSeen(String email) async {
    _tourSeen.add(email);
    try {
      await _prefs?.setStringList(_tourKey, _tourSeen.toList());
    } catch (_) {}
  }

  /// Materi terakhir yang dibaca akun [email], untuk tab Tanya AI.
  static String? lastMaterial(String email) => _lastMaterial[email];

  static Future<void> setLastMaterial(String email, String materialId) async {
    _lastMaterial[email] = materialId;
    try {
      await _prefs?.setStringList(_lastMaterialKey, [
        for (final e in _lastMaterial.entries) '${e.key}|${e.value}',
      ]);
    } catch (_) {}
  }

  /// Mengembalikan nilai bawaan di antara tes.
  @visibleForTesting
  static void reset() {
    _savedBaseUrl = null;
    _soundEffects = true;
    _tourSeen.clear();
    _lastMaterial.clear();
  }
}
