import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/bank.dart';
import '../../models/curriculum.dart';
import '../../models/models.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/cp_picker.dart';
import '../../widgets/playful.dart';

/// Membagikan materi terbit ke bank materi, atau (kalau [entry] diisi)
/// mengubah info entri bank milik sendiri. Guru memilih mata pelajaran,
/// kelas, dan elemen CP, lalu boleh mengubah judul dan menulis deskripsi.
///
/// Layar menutup dengan pesan hasil (`String`) supaya layar sebelumnya
/// mengumumkannya.
class ShareToBankScreen extends StatefulWidget {
  const ShareToBankScreen({super.key, this.material, this.entry})
    : assert((material == null) != (entry == null));

  final LessonMaterial? material;
  final BankEntry? entry;

  @override
  State<ShareToBankScreen> createState() => _ShareToBankScreenState();
}

class _ShareToBankScreenState extends State<ShareToBankScreen> {
  late final _title = TextEditingController(
    text: widget.entry?.title ?? widget.material?.title ?? '',
  );
  late final _description = TextEditingController(
    text: widget.entry?.description ?? '',
  );
  final _errorKey = GlobalKey(debugLabel: 'error bank');
  CurriculumCp? _cp;
  int? _kelas;
  bool _saving = false;
  String? _error;
  int _errorSerial = 0;

  bool get _editing => widget.entry != null;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  void _showError(String message) {
    setState(() {
      _saving = false;
      _error = message;
      _errorSerial++;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => moveScreenReaderFocus(_errorKey),
    );
  }

  Future<void> _save() async {
    final cp = _cp;
    final kelas = _kelas;
    if (cp == null || kelas == null) {
      _showError(
        'Pilih mata pelajaran, kelas, dan elemen Capaian Pembelajaran dulu.',
      );
      return;
    }
    if (_title.text.trim().isEmpty) {
      _showError('Judul materi belum diisi.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    announce(_editing ? 'Menyimpan info.' : 'Membagikan ke bank materi.');
    try {
      final String message;
      if (_editing) {
        final entry = await store.updateBankEntry(
          widget.entry!.id,
          cp: cp,
          kelas: kelas,
          title: _title.text,
          description: _description.text,
        );
        message = 'Info ${entry.title} disimpan.';
      } else {
        final entry = await store.shareToBank(
          widget.material!.id,
          cp: cp,
          kelas: kelas,
          title: _title.text,
          description: _description.text,
        );
        message =
            '${entry.title} masuk bank materi. Guru lain sekarang bisa '
            'menyalinnya.';
      }
      if (!mounted) return;
      Navigator.pop(context, message);
    } on ApiException catch (e) {
      if (!mounted) return;
      _showError(
        '${_editing ? 'Info belum tersimpan' : 'Materi belum masuk bank'}. '
        '${e.message}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return PurpleScaffold(
      appBar: aprevoAppBar(_editing ? 'Ubah info bank' : 'Bagikan ke bank'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            HeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      _editing
                          ? 'Ubah info bank materi'
                          : 'Bagikan ke bank materi',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _editing
                        ? 'Perubahan info tidak mengubah salinan yang sudah '
                              'dibuat guru lain.'
                        : 'Isi materi disalin ke bank. Mengubah materi ini '
                              'nanti tidak mengubah isi bank, kecuali kamu '
                              'memperbaruinya. Guru lain melihat namamu, '
                              'tanpa email.',
                    style: const TextStyle(color: AppColors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              enabled: !_saving,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: fieldDecoration('Judul di bank materi'),
            ),
            TextField(
              controller: _description,
              enabled: !_saving,
              maxLength: 1000,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: fieldDecoration(
                'Deskripsi singkat (boleh dikosongkan)',
              ),
            ),
            CpPicker(
              initialCode: entry?.cpCode ?? widget.material?.curriculumCode,
              initialKelas: entry?.kelas,
              enabled: !_saving,
              onChanged: (cp, kelas) => setState(() {
                _cp = cp;
                _kelas = kelas;
              }),
            ),
            const SizedBox(height: 16),
            KeyedSubtree(
              key: _errorKey,
              child: _error == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ErrorCard(
                        key: ErrorCard.keyFor(_errorSerial),
                        message: _error!,
                      ),
                    ),
            ),
            PrimaryButton(
              label: _saving
                  ? 'Menyimpan...'
                  : _editing
                  ? 'Simpan info'
                  : 'Bagikan ke bank materi',
              icon: _editing ? Icons.save_outlined : Icons.share_outlined,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
