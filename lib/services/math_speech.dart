/// Mengubah simbol matematika menjadi kata bahasa Indonesia untuk label
/// TalkBack. Tampilan di layar tetap simbol; hanya label `Semantics` yang
/// memakai hasil [mathSpeech].
///
/// Simbol yang pasti matematika (× ÷ ± √ π ² ³ ≠ ≤ ≥ = + % ° ^ dan seterusnya)
/// selalu diubah. Simbol yang juga dipakai di tulisan biasa hanya diubah dalam
/// konteks matematika:
///
/// * `-` di dalam kata ("anak-anak", "e-mail") dan penanda butir di awal baris
///   ("- kemarau") tetap. Di antara dua operan menjadi "kurang", di depan
///   operan tanpa operan di kirinya menjadi "negatif".
/// * `/` di antara dua bilangan bulat tanpa spasi adalah pecahan ("1/2"
///   dibaca "satu per dua"); di antara operan lain menjadi "bagi".
///   "dan/atau", "km/jam", dan tanggal 17/08/1945 tetap.
/// * `*` dan `x` (dengan spasi, di antara dua angka) menjadi "kali" hanya di
///   antara dua operan.
/// * Kurung hanya dibaca kalau isinya matematika ("(x + 1)", "f(x)", "(5)"),
///   bukan kurung keterangan biasa ("(misalnya kemarau)").
///
/// Operan adalah angka, variabel satu huruf, pi, pangkat, persen, pecahan,
/// atau kurung matematika.
///
/// Prompt AI di backend (`ai_client.py`, MATH_FORMAT_RULES) menulis rumus
/// dengan simbol-simbol ini, jadi semuanya terbaca.
library;

/// Teks [text] dengan simbol matematika diganti kata. Baris tanpa simbol
/// dikembalikan persis.
String mathSpeech(String text) {
  if (!_maybeMath.hasMatch(text)) return text;
  return text.split('\n').map(_line).join('\n');
}

/// `true` kalau [mathSpeech] mengubah [text].
bool hasMathSymbols(String text) => mathSpeech(text) != text;

/// Untuk `Text.semanticsLabel`: teks lisan kalau ada simbol, `null` kalau
/// tidak (TalkBack lalu membaca teksnya sendiri).
String? mathLabel(String text) {
  final spoken = mathSpeech(text);
  return spoken == text ? null : spoken;
}

final RegExp _maybeMath = RegExp(
  r'[-+=<>≠≤≥×÷*/^²³¹⁰⁴⁵⁶⁷⁸⁹⁻√∛π%°±∓−()\[\]{}x·≈∞‰]',
);

const Map<String, String> _always = {
  '≠': 'tidak sama dengan',
  '≤': 'kurang dari atau sama dengan',
  '≥': 'lebih dari atau sama dengan',
  '×': 'kali',
  '·': 'kali',
  '÷': 'bagi',
  '±': 'plus minus',
  '∓': 'minus plus',
  '√': 'akar',
  '∛': 'akar pangkat tiga',
  'π': 'pi',
  '∞': 'tak hingga',
  '%': 'persen',
  '‰': 'per mil',
  '=': 'sama dengan',
  '≈': 'kira-kira sama dengan',
  '+': 'tambah',
  '<': 'kurang dari',
  '>': 'lebih dari',
  '^': 'pangkat',
};

const Map<String, String> _superscripts = {
  '⁰': '0',
  '¹': '1',
  '²': '2',
  '³': '3',
  '⁴': '4',
  '⁵': '5',
  '⁶': '6',
  '⁷': '7',
  '⁸': '8',
  '⁹': '9',
  '⁻': '-',
};

const Map<String, String> _openWords = {
  '(': 'buka kurung',
  '[': 'buka kurung siku',
  '{': 'buka kurung kurawal',
};

const Map<String, String> _pairs = {'(': ')', '[': ']', '{': '}'};

const Map<String, String> _closeWords = {
  ')': 'tutup kurung',
  ']': 'tutup kurung siku',
  '}': 'tutup kurung kurawal',
};

// Penanda sementara, dari Unicode Private Use Area supaya tidak bentrok
// dengan teks asli.
const String _dateMark = ''; // tanggal dan alamat web yang dilindungi
const String _fractionMark = ''; // pecahan yang sudah dikenali
const String _closeMark = ''; // kurung tutup matematika

bool _isDigit(String c) {
  final code = c.codeUnitAt(0);
  return code >= 48 && code <= 57;
}

final RegExp _letter = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]');

bool _isLetter(String c) => _letter.hasMatch(c);

/// Panjang kata huruf yang memuat posisi [index].
int _wordLength(String s, int index) {
  var start = index;
  var end = index;
  while (start > 0 && _isLetter(s[start - 1])) {
    start--;
  }
  while (end + 1 < s.length && _isLetter(s[end + 1])) {
    end++;
  }
  return end - start + 1;
}

/// Posisi karakter bukan spasi terdekat dari [from] ke arah [step], atau -1.
int _nearest(String s, int from, int step) {
  var i = from;
  while (i >= 0 && i < s.length && s[i] == ' ') {
    i += step;
  }
  return i >= 0 && i < s.length ? i : -1;
}

/// Operan matematika di posisi [index], dilihat dari arah [step]
/// (-1: operan di kiri tanda, 1: operan di kanan tanda).
bool _isOperand(String s, int index, int step) {
  if (index < 0) return false;
  final c = s[index];
  if (_isDigit(c) || c == _fractionMark || 'π%²³¹⁰⁴⁵⁶⁷⁸⁹'.contains(c)) {
    return true;
  }
  if (step < 0 && (c == _closeMark || ')]}'.contains(c))) return true;
  if (step > 0 && '([{√∛'.contains(c)) return true;
  return _isLetter(c) && _wordLength(s, index) == 1;
}

/// Tanda di kiri yang membuat `-` berikutnya berarti negatif.
bool _startsOperand(String s, int index) =>
    index < 0 || '=+×÷*/^<>≠≤≥±([{:,;'.contains(s[index]);

/// Posisi kurung tutup pasangan [open], atau -1.
int _closingOf(String s, int open) {
  final close = _pairs[s[open]]!;
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == s[open]) depth++;
    if (s[i] == close && --depth == 0) return i;
  }
  return -1;
}

final RegExp _mathInside = RegExp('[=+×÷*/^²³√π<>≠≤≥±$_fractionMark]');
final RegExp _simpleTerm = RegExp(r'^(\d+([.,]\d+)?|[A-Za-z])$');

/// Kurung di [open] berisi matematika.
bool _bracketIsMath(String s, int open, int close) {
  if (open > 0) {
    final before = s[open - 1];
    // f(x), 2(x + 1), √(x), x^(n + 1).
    if (_isDigit(before) || '√∛^'.contains(before)) return true;
    if (_isLetter(before) && _wordLength(s, open - 1) == 1) return true;
  }
  if (close < 0) return false;
  final inner = s.substring(open + 1, close).trim();
  if (inner.isEmpty) return false;
  if (_mathInside.hasMatch(inner)) return true;
  // "-" sebagai operator: (-3), (a - b).
  if (RegExp(r'(^|\s|\d)-').hasMatch(inner)) return true;
  // Hanya angka dan variabel satu huruf: (5), (x), (2, 3).
  final terms = inner.split(RegExp(r'[ ,;]+')).where((t) => t.isNotEmpty);
  return terms.every(_simpleTerm.hasMatch);
}

String _line(String line) {
  // Penanda butir daftar "- " di awal baris bukan tanda kurang.
  final bullet = RegExp(r'^\s*- ').firstMatch(line);
  if (bullet != null) {
    return bullet.group(0)! + _line(line.substring(bullet.end));
  }
  final (spoken, changed) = _convert(line);
  return changed ? spoken : line;
}

String _numberText(String digits) {
  final value = int.tryParse(digits);
  return value == null ? digits : numberWords(value);
}

(String, bool) _convert(String line) {
  var changed = false;
  var s = line;

  // Satuan suhu sebelum ° diubah.
  s = s.replaceAllMapped(RegExp(r'°\s?([CFK])(?![A-Za-z])'), (m) {
    final unit = switch (m[1]) {
      'C' => 'Celsius',
      'F' => 'Fahrenheit',
      _ => 'Kelvin',
    };
    return ' derajat $unit ';
  });
  s = s.replaceAll('°', ' derajat ');
  // Bentuk ASCII dari simbol yang sama.
  s = s
      .replaceAll('<=', '≤')
      .replaceAll('>=', '≥')
      .replaceAll('!=', '≠')
      .replaceAll('+/-', '±')
      .replaceAll('+-', '±')
      .replaceAll('−', '-');
  if (s != line) changed = true;

  // Tanggal dan alamat web tidak diubah.
  final protected = <String>[];
  s = s.replaceAllMapped(
    RegExp(r'(?<!\d)\d{1,2}/\d{1,2}/\d{2,4}(?!\d)|https?://\S+'),
    (m) {
      protected.add(m[0]!);
      return '$_dateMark${protected.length - 1}$_dateMark';
    },
  );

  // Pecahan bilangan bulat tanpa spasi. "6 / 3" dengan spasi tetap "bagi".
  final fractions = <String>[];
  s = s.replaceAllMapped(RegExp(r'(?<![\d.,/])(\d+)/(\d+)(?![\d.,/])'), (m) {
    fractions.add('${_numberText(m[1]!)} per ${_numberText(m[2]!)}');
    return '$_fractionMark${fractions.length - 1}$_fractionMark';
  });

  final out = StringBuffer();
  // Jenis kurung tutup per posisi penanda [_closeMark].
  final closedBy = <int, String>{};
  void word(String text) {
    out.write(' $text ');
    changed = true;
  }

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == _dateMark || c == _fractionMark) {
      final end = s.indexOf(c, i + 1);
      final index = int.parse(s.substring(i + 1, end));
      if (c == _dateMark) {
        out.write(protected[index]);
      } else {
        word(fractions[index]);
      }
      i = end;
      continue;
    }
    if (c == _closeMark) {
      word(_closeWords[closedBy[i] ?? ')']!);
      continue;
    }
    // Pangkat superskrip: x² "x pangkat dua", x¹⁰ "x pangkat sepuluh".
    if (_superscripts.containsKey(c)) {
      final digits = StringBuffer();
      var j = i;
      while (j < s.length && _superscripts.containsKey(s[j])) {
        digits.write(_superscripts[s[j]]);
        j++;
      }
      final power = digits.toString();
      word(
        power.startsWith('-')
            ? 'pangkat negatif ${_numberText(power.substring(1))}'
            : 'pangkat ${_numberText(power)}',
      );
      i = j - 1;
      continue;
    }
    if (_always.containsKey(c)) {
      word(_always[c]!);
      continue;
    }
    if (c == '-') {
      final left = i > 0 ? s[i - 1] : '';
      final right = i + 1 < s.length ? s[i + 1] : '';
      // Tanda hubung di dalam kata (anak-anak, e-mail), kecuali di antara
      // dua variabel satu huruf (a-b).
      if (left.isNotEmpty &&
          right.isNotEmpty &&
          _isLetter(left) &&
          _isLetter(right) &&
          !(_wordLength(s, i - 1) == 1 && _wordLength(s, i + 1) == 1)) {
        out.write(c);
        continue;
      }
      final li = _nearest(s, i - 1, -1);
      final ri = _nearest(s, i + 1, 1);
      if (!_isOperand(s, ri, 1)) {
        out.write(c);
      } else if (_isOperand(s, li, -1)) {
        word('kurang');
      } else if (_startsOperand(s, li)) {
        word('negatif');
      } else {
        // Tanda pisah di antara kata: "Jakarta - Bandung".
        out.write(c);
      }
      continue;
    }
    if (c == '/' || c == '*') {
      final li = _nearest(s, i - 1, -1);
      final ri = _nearest(s, i + 1, 1);
      if (_isOperand(s, li, -1) && _isOperand(s, ri, 1)) {
        word(c == '/' ? 'bagi' : 'kali');
      } else {
        out.write(c);
      }
      continue;
    }
    // "3 x 4": huruf x berspasi di antara dua angka.
    if (c == 'x' &&
        i >= 2 &&
        i + 2 < s.length &&
        s[i - 1] == ' ' &&
        s[i + 1] == ' ' &&
        _isDigit(s[i - 2]) &&
        _isDigit(s[i + 2])) {
      word('kali');
      continue;
    }
    if (_openWords.containsKey(c)) {
      final close = _closingOf(s, i);
      if (_bracketIsMath(s, i, close)) {
        word(_openWords[c]!);
        if (close >= 0) {
          closedBy[close] = _pairs[c]!;
          s = s.substring(0, close) + _closeMark + s.substring(close + 1);
        }
      } else {
        out.write(c);
      }
      continue;
    }
    out.write(c);
  }
  final cleaned = out
      .toString()
      .replaceAll(RegExp(r' {2,}'), ' ')
      .replaceAllMapped(RegExp(r' ([,.;:?!])'), (m) => m[1]!)
      .trim();
  return (cleaned, changed);
}

const List<String> _ones = [
  'nol',
  'satu',
  'dua',
  'tiga',
  'empat',
  'lima',
  'enam',
  'tujuh',
  'delapan',
  'sembilan',
  'sepuluh',
  'sebelas',
];

/// Bilangan bulat dalam kata bahasa Indonesia: 12 "dua belas", 105 "seratus
/// lima", 2500 "dua ribu lima ratus".
String numberWords(int n) {
  if (n < 0) return 'negatif ${numberWords(-n)}';
  if (n < 12) return _ones[n];
  if (n < 20) return '${_ones[n - 10]} belas';
  String join(String head, int rest) =>
      rest == 0 ? head : '$head ${numberWords(rest)}';
  if (n < 100) return join('${_ones[n ~/ 10]} puluh', n % 10);
  if (n < 200) return join('seratus', n - 100);
  if (n < 1000) return join('${_ones[n ~/ 100]} ratus', n % 100);
  if (n < 2000) return join('seribu', n - 1000);
  if (n < 1000000) return join('${numberWords(n ~/ 1000)} ribu', n % 1000);
  if (n < 1000000000) {
    return join('${numberWords(n ~/ 1000000)} juta', n % 1000000);
  }
  return '$n';
}
