import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/models.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../services/pronunciation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/disclosure.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';

/// Singkatan dieja per huruf untuk TalkBack ("T I K"), supaya label baris
/// tidak ikut diganti kamus pelafalan dan guru mendengar singkatannya.
String spellTerm(String term) => term.split('').join(' ');

/// Pengaturan kelas: kamus pelafalan singkatan. Guru menambah singkatan
/// khusus sekolahnya atau mengubah cara baca bawaan, lalu mencoba dengan
/// tombol "Dengar contoh" (pengumuman TalkBack, bukan TTS).
class PronunciationScreen extends StatefulWidget {
  const PronunciationScreen({super.key, required this.subject});

  final Subject subject;

  @override
  State<PronunciationScreen> createState() => _PronunciationScreenState();
}

class _PronunciationScreenState extends State<PronunciationScreen> {
  final _term = TextEditingController();
  final _reading = TextEditingController();
  final _readingFocus = FocusNode();
  final _readingKey = GlobalKey(debugLabel: 'kolom cara baca');
  final _listKey = GlobalKey(debugLabel: 'judul daftar pelafalan');
  final _noticeKey = GlobalKey(debugLabel: 'pesan pelafalan');

  bool _saving = false;
  String? _error;
  String? _notice;
  int _serial = 0;

  @override
  void dispose() {
    _term.dispose();
    _reading.dispose();
    _readingFocus.dispose();
    super.dispose();
  }

  String? _validate() {
    final term = _term.text.trim();
    if (!isValidTerm(term)) {
      return 'Singkatan harus 2 sampai 12 huruf atau angka, diawali huruf '
          'besar, dan punya paling sedikit dua huruf besar. Contoh: TIK atau '
          'PPKn.';
    }
    if (!isValidReading(_reading.text)) {
      return 'Cara baca hanya boleh berisi huruf, spasi, dan strip. Contoh: '
          'te i ka.';
    }
    return null;
  }

  void _showError(String message) => setState(() {
    _error = message;
    _notice = null;
    _serial++;
  });

  /// Mengumumkan cara baca persis seperti yang diketik guru, tanpa kamus.
  void _preview() {
    final reading = _reading.text.trim();
    if (reading.isEmpty) {
      _showError('Isi cara baca dulu, lalu tekan Dengar contoh.');
      return;
    }
    setState(() => _error = null);
    final term = _term.text.trim();
    announce(
      term.isEmpty
          ? 'Dibaca: $reading'
          : 'Singkatan ${spellTerm(term)} dibaca: $reading',
      raw: true,
    );
  }

  Future<void> _save() async {
    final problem = _validate();
    if (problem != null) {
      _showError(problem);
      return;
    }
    final term = _term.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await store.savePronunciation(widget.subject.id, term, _reading.text);
      if (!mounted) return;
      final reading = _reading.text.trim();
      _term.clear();
      _reading.clear();
      setState(() {
        _saving = false;
        _notice = 'Pelafalan ${spellTerm(term)} disimpan: dibaca $reading.';
        _serial++;
      });
      moveScreenReaderFocus(_noticeKey);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError('Pelafalan belum tersimpan. ${e.message}');
    }
  }

  Future<void> _delete(Pronunciation p) async {
    try {
      await store.deletePronunciation(widget.subject.id, p.term);
      if (!mounted) return;
      setState(() {
        _notice = p.overridesDefault
            ? 'Pelafalan ${spellTerm(p.term)} kembali ke bawaan: '
                  '${kDefaultPronunciations[p.term]}.'
            : 'Pelafalan ${spellTerm(p.term)} dihapus.';
        _error = null;
        _serial++;
      });
      // Tombol Hapus hilang; fokus pindah ke pesannya.
      moveScreenReaderFocus(_noticeKey);
    } on ApiException catch (e) {
      if (!mounted) return;
      _showError('Pelafalan belum terhapus. ${e.message}');
    }
  }

  /// Mengisi formulir untuk mengubah [term], lalu fokus ke kolom cara baca.
  void _edit(String term, String reading) {
    _term.text = term;
    _reading.text = reading;
    setState(() => _error = null);
    announce(
      'Mengubah ${spellTerm(term)}. Ubah cara baca, lalu tekan Simpan.',
      raw: true,
    );
    _readingFocus.requestFocus();
    moveScreenReaderFocus(_readingKey);
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Pengaturan kelas'),
      body: SafeArea(
        child: LoadView<List<Pronunciation>>(
          loadingMessage: 'Memuat pelafalan singkatan.',
          load: () => store.subjectPronunciations(widget.subject.id),
          builder: (context, custom, _) => _buildBody(custom),
        ),
      ),
    );
  }

  Widget _buildBody(List<Pronunciation> custom) {
    final overridden = {for (final p in custom) p.term};
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Semantics(
          header: true,
          child: Text('Pelafalan singkatan', style: AppType.headlineMedium),
        ),
        const SizedBox(height: 8),
        Text(
          'TalkBack membaca singkatan sesuai daftar ini di nama kelas, judul '
          'dan isi materi, soal, dan jawaban Odi. Hanya singkatan yang '
          'ditulis persis sama yang diganti: "IPA" dibaca "ipa", tetapi kata '
          '"Tika" tidak berubah. Teks di layar tetap.',
          style: AppType.bodyMedium,
        ),
        const SizedBox(height: 20),
        const SectionTitle('Tambah atau ubah'),
        TextField(
          controller: _term,
          enabled: !_saving,
          style: AppType.bodyLarge,
          textCapitalization: TextCapitalization.characters,
          decoration: fieldDecoration('Singkatan', hint: 'Contoh: TIK'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: _readingKey,
          controller: _reading,
          focusNode: _readingFocus,
          enabled: !_saving,
          style: AppType.bodyLarge,
          decoration: fieldDecoration('Cara baca', hint: 'Contoh: te i ka'),
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          ErrorCard(key: ErrorCard.keyFor(_serial), message: _error!),
          const SizedBox(height: 12),
        ],
        OutlinedButton.icon(
          icon: const Icon(Icons.hearing_outlined),
          label: const Text('Dengar contoh'),
          onPressed: _preview,
        ),
        const SizedBox(height: 12),
        PrimaryButton(
          label: _saving ? 'Menyimpan...' : 'Simpan pelafalan',
          icon: Icons.save_outlined,
          onPressed: _saving ? null : _save,
        ),
        const SizedBox(height: 20),
        if (_notice != null) ...[
          LiveNotice(
            key: ValueKey('pelafalan-$_serial'),
            focusKey: _noticeKey,
            message: _notice!,
          ),
          const SizedBox(height: 12),
        ],
        Semantics(
          key: _listKey,
          container: true,
          child: SectionTitle('Pelafalan kelas ini (${custom.length})'),
        ),
        if (custom.isEmpty)
          const EmptyState(message: 'Belum ada pelafalan khusus kelas ini.'),
        for (final p in custom)
          _PronunciationRow(
            key: ValueKey('kelas-${p.term}'),
            term: p.term,
            reading: p.reading,
            note: p.overridesDefault ? 'Mengubah bawaan' : null,
            onEdit: () => _edit(p.term, p.reading),
            onDelete: () => _delete(p),
            deleteLabel: p.overridesDefault ? 'Kembalikan ke bawaan' : 'Hapus',
          ),
        const SizedBox(height: 12),
        Disclosure(
          title: 'Daftar bawaan',
          summary: '${kDefaultPronunciations.length} singkatan',
          child: Column(
            children: [
              for (final e in kDefaultPronunciations.entries)
                _PronunciationRow(
                  key: ValueKey('bawaan-${e.key}'),
                  term: e.key,
                  reading: e.value,
                  note: overridden.contains(e.key)
                      ? 'Diubah di kelas ini'
                      : null,
                  onEdit: () => _edit(e.key, e.value),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Satu pelafalan: label "Singkatan T I K, dibaca te i ka", lalu tombol
/// Ubah dan (untuk pelafalan kelas) Hapus yang menyebut singkatannya.
class _PronunciationRow extends StatelessWidget {
  const _PronunciationRow({
    super.key,
    required this.term,
    required this.reading,
    required this.onEdit,
    this.note,
    this.onDelete,
    this.deleteLabel = 'Hapus',
  });

  final String term;
  final String reading;
  final String? note;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;
  final String deleteLabel;

  @override
  Widget build(BuildContext context) {
    final spelled = spellTerm(term);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              label:
                  'Singkatan $spelled, dibaca $reading'
                  '${note == null ? '' : '. $note'}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(term, style: AppType.titleMedium),
                  Text('Dibaca: $reading', style: AppType.bodyMedium),
                  if (note != null) Text(note!, style: AppType.bodySmall),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Ubah $spelled',
                    onTap: onEdit,
                    excludeSemantics: true,
                    child: OutlinedButton(
                      onPressed: onEdit,
                      child: const Text('Ubah'),
                    ),
                  ),
                ),
                if (onDelete != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: '$deleteLabel $spelled',
                      onTap: onDelete,
                      excludeSemantics: true,
                      child: OutlinedButton(
                        onPressed: onDelete,
                        child: Text(deleteLabel),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
