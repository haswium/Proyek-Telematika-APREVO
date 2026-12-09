/// Kamus pelafalan singkatan untuk screen reader.
///
/// TalkBack sering membaca singkatan dengan aneh, misalnya "IPS" dibaca
/// seperti kata atau dieja dengan nama huruf bahasa Inggris. Kamus ini
/// mengganti singkatan di label `Semantics` dan pengumuman dengan cara baca
/// bahasa Indonesia ("i pe es"). Teks di layar tidak berubah.
///
/// Hanya kata utuh yang ditulis persis seperti di kamus yang diganti (peka
/// huruf besar-kecil): "IPA" berubah, "ipa", "Ipa", "IPAS", dan "Tika" tidak.
///
/// Selain daftar bawaan [kDefaultPronunciations], guru bisa menambah atau
/// mengubah pelafalan per kelas (Pengaturan kelas > Pelafalan singkatan).
/// Pelafalan kelas dimuat bersama daftar kelas ([Pronunciations.setClass])
/// dan berlaku untuk semua label di aplikasi; kalau dua kelas punya
/// singkatan yang sama dengan cara baca berbeda, kelas yang dimuat terakhir
/// yang dipakai.
library;

import 'math_speech.dart';

/// Daftar bawaan singkatan pendidikan.
const Map<String, String> kDefaultPronunciations = {
  'IPA': 'ipa',
  'IPS': 'i pe es',
  'IPAS': 'ipas',
  'TIK': 'te i ka',
  'PPKn': 'pe pe ka en',
  'PKn': 'pe ka en',
  'PJOK': 'pe jok',
  'SBdP': 'es be de pe',
  'SD': 'es de',
  'SMP': 'es em pe',
  'SMA': 'es em a',
  'SMK': 'es em ka',
  'SLB': 'es el be',
  'MI': 'em i',
  'MTs': 'em te es',
  'MA': 'em a',
  'CP': 'ce pe',
  'TP': 'te pe',
  'KKM': 'ka ka em',
  'AI': 'a i',
  'PDF': 'pe de ef',
};

/// Singkatan yang boleh masuk kamus: 2 sampai 12 huruf atau angka, diawali
/// huruf besar, dan paling sedikit dua huruf besar (supaya kata biasa seperti
/// "Tika" tidak bisa menjadi singkatan).
bool isValidTerm(String term) =>
    RegExp(r'^[A-Z][A-Za-z0-9]{1,11}$').hasMatch(term) &&
    RegExp(r'[A-Z]').allMatches(term).length >= 2;

/// Cara baca: huruf, spasi, tanda petik, dan strip, 1 sampai 60 huruf.
bool isValidReading(String reading) {
  final clean = reading.trim();
  return clean.isNotEmpty &&
      clean.length <= 60 &&
      RegExp(r"^[A-Za-z' -]+$").hasMatch(clean);
}

/// Satu pelafalan kustom kelas.
class Pronunciation {
  const Pronunciation(this.term, this.reading);

  factory Pronunciation.fromJson(Map<String, dynamic> json) => Pronunciation(
    (json['term'] ?? '').toString(),
    (json['reading'] ?? '').toString(),
  );

  final String term;
  final String reading;

  /// `true` kalau [term] ada di daftar bawaan (pelafalan kelas mengubahnya).
  bool get overridesDefault => kDefaultPronunciations.containsKey(term);
}

/// Kamus yang sedang berlaku: bawaan ditambah pelafalan semua kelas yang
/// sudah dimuat.
class Pronunciations {
  Pronunciations._();

  static final Map<String, Map<String, String>> _byClass = {};
  static Map<String, String>? _merged;
  static RegExp? _pattern;

  /// Mengganti pelafalan kustom kelas [subjectId].
  static void setClass(String subjectId, Iterable<Pronunciation> entries) {
    _byClass[subjectId] = {
      for (final e in entries)
        if (isValidTerm(e.term) && isValidReading(e.reading))
          e.term: e.reading.trim(),
    };
    _merged = null;
    _pattern = null;
  }

  /// Menghapus semua pelafalan kelas, misalnya saat keluar akun. Di tes
  /// dipakai supaya kamus kembali ke bawaan.
  static void clear() {
    _byClass.clear();
    _merged = null;
    _pattern = null;
  }

  static Map<String, String> get active => _merged ??= {
    ...kDefaultPronunciations,
    for (final m in _byClass.values) ...m,
  };

  static RegExp get _regex => _pattern ??= _patternFor(active.keys);

  /// Kata utuh: tidak didahului atau diikuti huruf atau angka. Kunci yang
  /// lebih panjang dicoba dulu ("IPAS" sebelum "IPA").
  static RegExp _patternFor(Iterable<String> keys) {
    final sorted = keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      '(?<![A-Za-z0-9])(${sorted.map(RegExp.escape).join('|')})(?![A-Za-z0-9])',
    );
  }

  /// [text] dengan singkatan diganti cara bacanya, memakai [dictionary]
  /// kalau diberikan (misalnya pratinjau di layar pengaturan).
  static String apply(String text, [Map<String, String>? dictionary]) {
    final dict = dictionary ?? active;
    if (text.isEmpty || dict.isEmpty) return text;
    final regex = dictionary == null ? _regex : _patternFor(dict.keys);
    return text.replaceAllMapped(regex, (m) => dict[m[1]] ?? m[0]!);
  }
}

/// Singkatan di [text] diganti cara bacanya.
String pronounce(String text) => Pronunciations.apply(text);

/// Untuk label yang dibaca siswa: simbol matematika menjadi kata
/// ([mathSpeech]) lalu singkatan menjadi cara bacanya.
String readAloud(String text) => pronounce(mathSpeech(text));

/// Untuk `Text.semanticsLabel`: [readAloud] kalau berbeda dari teksnya,
/// `null` kalau sama (TalkBack lalu membaca teksnya sendiri).
String? readAloudLabel(String text) {
  final spoken = readAloud(text);
  return spoken == text ? null : spoken;
}
