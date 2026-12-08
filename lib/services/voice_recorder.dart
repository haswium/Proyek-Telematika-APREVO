import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Satu rekaman pertanyaan suara yang siap dikirim ke backend.
class VoiceClip {
  const VoiceClip({
    required this.bytes,
    required this.fileName,
    required this.contentType,
  });

  final Uint8List bytes;
  final String fileName;
  final MediaType contentType;
}

/// Perekam pertanyaan suara untuk chat AI. Dipisah dari layar supaya tes
/// bisa memakai perekam tiruan tanpa mikrofon.
abstract class VoiceRecorder {
  /// Mulai merekam. `false` kalau izin mikrofon tidak diberikan.
  Future<bool> start();

  /// Berhenti dan mengembalikan rekamannya, atau `null` kalau kosong.
  Future<VoiceClip?> stop();

  Future<void> dispose();
}

/// Rekaman suara tersedia di HP dan di web, supaya tampilannya sama.
bool get voiceInputSupported => true;

VoiceRecorder createVoiceRecorder() => _RecordVoiceRecorder();

/// WAV mono 16 kHz: cukup untuk suara bicara dan kecil (sekitar 32 KB per
/// detik), jauh di bawah batas 10 MB backend untuk rekaman dua menit.
class _RecordVoiceRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();
  String? _path;

  @override
  Future<bool> start() async {
    // Izin mikrofon diminta saat siswa menekan tombol rekam, bukan saat
    // layar dibuka.
    if (!await _recorder.hasPermission()) return false;
    // Di web rekaman disimpan browser sebagai blob, jadi tanpa path.
    final path = kIsWeb
        ? ''
        : '${(await getTemporaryDirectory()).path}/pertanyaan_'
              '${DateTime.now().millisecondsSinceEpoch}.wav';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
    _path = path;
    return true;
  }

  @override
  Future<VoiceClip?> stop() async {
    final path = await _recorder.stop() ?? _path;
    _path = null;
    if (path == null || path.isEmpty) return null;
    final Uint8List bytes;
    if (kIsWeb) {
      // `stop` di web mengembalikan alamat blob rekaman.
      bytes = (await http.get(Uri.parse(path))).bodyBytes;
    } else {
      final file = File(path);
      if (!await file.exists()) return null;
      bytes = await file.readAsBytes();
      await file.delete();
    }
    if (bytes.isEmpty) return null;
    return VoiceClip(
      bytes: bytes,
      fileName: 'pertanyaan.wav',
      contentType: MediaType('audio', 'wav'),
    );
  }

  @override
  Future<void> dispose() async {
    final path = _path;
    await _recorder.dispose();
    if (path != null && path.isNotEmpty && !kIsWeb) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }
}
