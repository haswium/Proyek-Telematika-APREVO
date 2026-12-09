import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/bank.dart';
import '../../models/models.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';
import '../student/section_reader_screen.dart';
import '../../services/pronunciation.dart';
import 'material_editor_screen.dart';
import 'share_to_bank_screen.dart';

/// Satu materi bank: info, baca isi, salin ke [subject]. Pembuat juga bisa
/// mengubah info, memperbarui isi, atau menarik materinya dari bank.
class BankEntryScreen extends StatefulWidget {
  const BankEntryScreen({
    super.key,
    required this.subject,
    required this.entryId,
    required this.title,
  });

  final Subject subject;
  final String entryId;
  final String title;

  @override
  State<BankEntryScreen> createState() => _BankEntryScreenState();
}

class _BankEntryScreenState extends State<BankEntryScreen> {
  bool _busy = false;
  LessonMaterial? _copy;
  String? _notice;
  int _noticeSerial = 0;
  String? _error;

  void _show({String? notice, String? error}) => setState(() {
    _busy = false;
    _notice = notice;
    _error = error;
    _noticeSerial++;
  });

  Future<void> _copyToClass(BankEntry entry) async {
    setState(() => _busy = true);
    announce('Menyalin ${entry.title} ke kelas ${widget.subject.name}.');
    try {
      final material = await store.copyBankEntry(entry.id, widget.subject);
      if (!mounted) return;
      _copy = material;
      _show(
        notice:
            '${entry.title} disalin ke kelas ${widget.subject.name} sebagai '
            'draf. Salinan ini bisa kamu ubah tanpa mengubah aslinya.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      _show(error: 'Materi belum tersalin. ${e.message}');
    }
  }

  Future<void> _refresh(BankEntry entry) async {
    setState(() => _busy = true);
    try {
      final updated = await store.refreshBankEntry(entry.id);
      if (!mounted) return;
      _show(notice: 'Isi ${updated.title} diperbarui dari materi asli.');
    } on ApiException catch (e) {
      if (!mounted) return;
      _show(error: 'Isi belum diperbarui. ${e.message}');
    }
  }

  Future<void> _withdraw(BankEntry entry) async {
    const title = 'Tarik dari bank?';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        semanticLabel: title,
        title: const Text(title),
        content: Text(
          '${entry.title} tidak bisa dicari lagi di bank materi. Materi '
          'aslimu dan salinan guru lain tidak berubah.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Tarik dari bank'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await store.withdrawBankEntry(entry.id);
      if (!mounted) return;
      Navigator.pop(context, 'Materi ${entry.title} ditarik dari bank.');
    } on ApiException catch (e) {
      if (!mounted) return;
      _show(error: 'Materi belum ditarik. ${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Materi bank'),
      body: SafeArea(
        child: LoadView<BankEntryDetail>(
          loadingMessage: 'Memuat ${widget.title}.',
          load: () => store.bankEntry(widget.entryId),
          builder: (context, detail, _) {
            final entry = detail.entry;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                HeroCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          entry.title,
                          semanticsLabel: readAloudLabel(entry.title),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: AppColors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        entry.summary,
                        style: const TextStyle(color: AppColors.white),
                      ),
                      if (entry.description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          entry.description,
                          style: const TextStyle(color: AppColors.white),
                        ),
                      ],
                    ],
                  ),
                ),
                if (entry.aiGenerated) ...[
                  const SizedBox(height: 16),
                  AiNoticeCard(
                    message:
                        'Dibuat AI berdasarkan CP ${entry.cpCode}, periksa '
                        'kembali sebelum terbit.',
                  ),
                ],
                const SizedBox(height: 16),
                ListRow(
                  icon: Icons.menu_book_outlined,
                  title: 'Baca isi',
                  subtitle: '${detail.sections.length} halaman',
                  semanticLabel:
                      'Baca isi ${entry.title}. ${detail.sections.length} '
                      'halaman',
                  onTap: detail.sections.isEmpty
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SectionReaderScreen(
                              materialTitle: entry.title,
                              sections: detail.sections,
                              images: detail.images,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                if (_notice != null)
                  LiveNotice(
                    key: ValueKey('notice-$_noticeSerial'),
                    message: _notice!,
                  ),
                if (_error != null)
                  ErrorCard(
                    key: ErrorCard.keyFor(_noticeSerial),
                    message: _error!,
                  ),
                const SizedBox(height: 12),
                if (_copy == null)
                  PrimaryButton(
                    label: 'Salin ke kelas ${widget.subject.name}',
                    icon: Icons.copy,
                    onPressed: _busy ? null : () => _copyToClass(entry),
                  )
                else
                  PrimaryButton(
                    label: 'Buka materi salinan',
                    icon: Icons.arrow_forward,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MaterialEditorScreen(
                          subject: widget.subject,
                          material: _copy!,
                        ),
                      ),
                    ),
                  ),
                if (entry.isMine) ...[
                  const SectionTitle('Materi milikmu'),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Ubah info'),
                    onPressed: _busy
                        ? null
                        : () async {
                            final message = await Navigator.push<String>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ShareToBankScreen(entry: entry),
                              ),
                            );
                            if (message != null && mounted) {
                              _show(notice: message);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.sync),
                    label: const Text('Perbarui isi dari materi asli'),
                    onPressed: _busy ? null : () => _refresh(entry),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.remove_circle_outline),
                    label: const Text('Tarik dari bank'),
                    onPressed: _busy ? null : () => _withdraw(entry),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
