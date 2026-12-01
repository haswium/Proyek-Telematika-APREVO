import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/bank.dart';
import '../../models/curriculum.dart';
import '../../models/models.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import '../../widgets/choice_row.dart';
import '../../widgets/common.dart';
import '../../widgets/disclosure.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';
import 'bank_entry_screen.dart';

/// Bank materi bersama: cari materi guru lain menurut mata pelajaran, kelas,
/// elemen CP, atau kata kunci, lalu buka untuk dibaca dan disalin ke
/// [subject].
///
/// Saringan memakai [Disclosure] berisi [ChoiceRow], dan setiap saringan
/// langsung mencari ulang. Jumlah hasil selalu diumumkan.
class BankScreen extends StatefulWidget {
  const BankScreen({super.key, required this.subject});

  final Subject subject;

  @override
  State<BankScreen> createState() => _BankScreenState();
}

class _BankScreenState extends State<BankScreen> {
  final _keyword = TextEditingController();
  BankFilter _filter = const BankFilter();
  List<String> _elements = const [];
  BankSearchResult? _result;
  String? _error;
  bool _searching = false;
  int _serial = 0;

  @override
  void initState() {
    super.initState();
    _search(announceCount: false);
  }

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  Future<void> _search({bool announceCount = true}) async {
    final serial = ++_serial;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final result = await store.bankSearch(_filter, keyword: _keyword.text);
      if (!mounted || serial != _serial) return;
      setState(() {
        _result = result;
        _searching = false;
      });
      if (announceCount) announce(_countText(result));
    } on ApiException catch (e) {
      if (!mounted || serial != _serial) return;
      setState(() {
        _searching = false;
        _error = 'Bank materi belum bisa dimuat. ${e.message}';
      });
    }
  }

  String _countText(BankSearchResult result) {
    if (result.total == 0) return 'Tidak ada materi yang cocok.';
    final shown = result.entries.length;
    return shown < result.total
        ? '${result.total} materi ditemukan, $shown teratas ditampilkan.'
        : '${result.total} materi ditemukan.';
  }

  Future<void> _setFilter(BankFilter filter) async {
    setState(() => _filter = filter);
    await _search();
  }

  Future<void> _chooseSubject(CurriculumSubject? subject) async {
    _elements = const [];
    await _setFilter(
      BankFilter(
        mapel: subject?.mapel,
        kelas: _filter.kelas,
        mine: _filter.mine,
      ),
    );
    if (subject == null) return;
    try {
      final cps = await store.curriculumCps(subject.mapel);
      if (!mounted || _filter.mapel != subject.mapel) return;
      setState(() => _elements = {for (final cp in cps) cp.element}.toList());
    } on ApiException catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Bank materi'),
      body: SafeArea(
        child: LoadView<List<CurriculumSubject>>(
          loadingMessage: 'Memuat bank materi.',
          load: store.curriculumSubjects,
          listenToStore: false,
          builder: (context, subjects, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              HeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: const Text(
                        'Bank materi',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Materi yang dibagikan guru lain. Buka untuk membaca, '
                      'lalu salin ke kelas ${widget.subject.name}. Salinan '
                      'bisa kamu ubah tanpa mengubah aslinya.',
                      style: const TextStyle(color: AppColors.white),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ..._filters(subjects),
              const SizedBox(height: 8),
              TextField(
                controller: _keyword,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: fieldDecoration('Kata kunci'),
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                label: _searching ? 'Mencari...' : 'Cari',
                icon: Icons.search,
                onPressed: _searching ? null : _search,
              ),
              const SizedBox(height: 16),
              ..._results(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _filters(List<CurriculumSubject> subjects) {
    final subject = subjects.where((s) => s.mapel == _filter.mapel).firstOrNull;
    final classes = subject?.kelas ?? [for (var k = 1; k <= 12; k++) k];
    return [
      Disclosure(
        title: 'Mata pelajaran: ${subject?.name ?? 'semua'}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceRow(
              title: 'Semua mata pelajaran',
              selected: _filter.mapel == null,
              onSelected: () => _chooseSubject(null),
            ),
            for (final s in subjects)
              ChoiceRow(
                title: s.name,
                selected: s.mapel == _filter.mapel,
                onSelected: () => _chooseSubject(s),
              ),
          ],
        ),
      ),
      Disclosure(
        title: 'Kelas: ${_filter.kelas ?? 'semua'}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceRow(
              title: 'Semua kelas',
              selected: _filter.kelas == null,
              onSelected: () => _setFilter(
                BankFilter(
                  mapel: _filter.mapel,
                  element: _filter.element,
                  mine: _filter.mine,
                ),
              ),
            ),
            for (final kelas in classes)
              ChoiceRow(
                title: 'Kelas $kelas',
                selected: kelas == _filter.kelas,
                onSelected: () => _setFilter(
                  BankFilter(
                    mapel: _filter.mapel,
                    kelas: kelas,
                    element: _filter.element,
                    mine: _filter.mine,
                  ),
                ),
              ),
          ],
        ),
      ),
      if (_elements.isNotEmpty)
        Disclosure(
          title: 'Elemen: ${_filter.element ?? 'semua'}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ChoiceRow(
                title: 'Semua elemen',
                selected: _filter.element == null,
                onSelected: () => _setFilter(
                  BankFilter(
                    mapel: _filter.mapel,
                    kelas: _filter.kelas,
                    mine: _filter.mine,
                  ),
                ),
              ),
              for (final element in _elements)
                ChoiceRow(
                  title: element,
                  selected: element == _filter.element,
                  onSelected: () => _setFilter(
                    BankFilter(
                      mapel: _filter.mapel,
                      kelas: _filter.kelas,
                      element: element,
                      mine: _filter.mine,
                    ),
                  ),
                ),
            ],
          ),
        ),
      Disclosure(
        title: 'Pembuat: ${_filter.mine ? 'materi saya' : 'semua guru'}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final mine in [false, true])
              ChoiceRow(
                title: mine ? 'Materi saya' : 'Semua guru',
                selected: _filter.mine == mine,
                onSelected: () => _setFilter(
                  BankFilter(
                    mapel: _filter.mapel,
                    kelas: _filter.kelas,
                    element: _filter.element,
                    mine: mine,
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _results() {
    final result = _result;
    if (_error != null) {
      return [
        ErrorCard(message: _error!),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Coba lagi'),
          onPressed: _search,
        ),
      ];
    }
    if (result == null) {
      return [
        Text(
          'Mencari materi.',
          style: AppType.bodyMedium.copyWith(color: AppColors.white),
        ),
      ];
    }
    return [
      // Jumlah hasil juga tampil sebagai judul, supaya bisa dibaca ulang.
      SectionTitle(_countText(result)),
      if (result.entries.isEmpty)
        const EmptyState(
          message:
              'Coba hapus sebagian saringan atau kata kunci. Kamu juga bisa '
              'membagikan materimu sendiri dari layar Kelola materi.',
        ),
      for (final entry in result.entries)
        ListRow(
          key: ValueKey(entry.id),
          icon: Icons.library_books_outlined,
          title: entry.title,
          subtitle: entry.summary,
          onTap: () async {
            final message = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => BankEntryScreen(
                  subject: widget.subject,
                  entryId: entry.id,
                  title: entry.title,
                ),
              ),
            );
            if (!mounted) return;
            if (message != null) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => announce(message),
              );
            }
            _search(announceCount: false);
          },
        ),
    ];
  }
}
