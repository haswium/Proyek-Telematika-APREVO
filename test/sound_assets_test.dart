// Efek bunyi jawaban: pendek, sama keras, dan tidak mengambil fokus audio.
// File dibuat dengan `python tool/sounds.py`.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Sampel PCM 16 bit mono dari file WAV, dalam -1..1.
(List<double>, int) _readWav(String path) {
  final bytes = File(path).readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  var offset = 12;
  int? rate;
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = data.getUint32(offset + 4, Endian.little);
    final body = offset + 8;
    if (id == 'fmt ') {
      expect(data.getUint16(body + 2, Endian.little), 1, reason: 'mono');
      rate = data.getUint32(body + 4, Endian.little);
      expect(data.getUint16(body + 14, Endian.little), 16, reason: '16 bit');
    } else if (id == 'data') {
      return (
        [
          for (var i = body; i + 1 < body + size; i += 2)
            data.getInt16(i, Endian.little) / 32768,
        ],
        rate!,
      );
    }
    offset = body + size + (size & 1);
  }
  fail('$path tidak punya data');
}

/// RMS setelah high-pass 500 Hz, sama dengan tool/sounds.py.
double _weightedDb(List<double> samples, int rate) {
  final rc = 1 / (2 * math.pi * 500);
  final alpha = rc / (rc + 1 / rate);
  var previousIn = 0.0;
  var previousOut = 0.0;
  var sum = 0.0;
  for (final value in samples) {
    previousOut = alpha * (previousOut + value - previousIn);
    previousIn = value;
    sum += previousOut * previousOut;
  }
  return 20 * math.log(math.sqrt(sum / samples.length)) / math.ln10;
}

void main() {
  test('bunyi benar dan salah pendek dan sama keras', () {
    final levels = <String, double>{};
    for (final name in ['correct', 'wrong']) {
      final (samples, rate) = _readWav('assets/sounds/$name.wav');
      expect(samples.length / rate, lessThan(0.4), reason: '$name pendek');
      final peak = samples.map((v) => v.abs()).reduce(math.max);
      expect(peak, lessThan(0.9), reason: '$name tanpa clipping');
      levels[name] = _weightedDb(samples, rate);
    }
    expect(
      (levels['wrong']! - levels['correct']!).abs(),
      lessThan(1),
      reason: 'kenyaringan $levels',
    );
    expect(levels['wrong'], greaterThan(-16), reason: 'cukup keras');
  });

  test('bunyi memeriksa pendek dan lebih pelan dari bunyi jawaban', () {
    final (samples, rate) = _readWav('assets/sounds/checking.wav');
    expect(samples.length / rate, lessThan(0.3));
    final peak = samples.map((v) => v.abs()).reduce(math.max);
    expect(peak, lessThan(0.9));
    final (correct, correctRate) = _readWav('assets/sounds/correct.wav');
    expect(
      _weightedDb(samples, rate),
      lessThan(_weightedDb(correct, correctRate) - 5),
      reason: 'lembut, tidak menutupi suara TalkBack',
    );
  });

  test('efek bunyi tidak mengambil fokus audio dari TalkBack', () {
    final code = File('lib/services/sound_effects.dart').readAsStringSync();
    expect(code, contains('audioFocus: AndroidAudioFocus.none'));
    expect(code, contains('AndroidUsageType.assistanceSonification'));
  });
}
