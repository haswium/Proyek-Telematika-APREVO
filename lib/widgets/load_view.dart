import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../services/announce.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Memuat data dari backend dengan pesan yang dibacakan screen reader.
///
/// * Saat memuat: [loadingMessage] tampil dan diumumkan ke TalkBack.
/// * Kalau gagal: pesan error di [ErrorCard] (liveRegion) dan tombol
///   "Coba lagi". Kalau TalkBack mati, pesannya dibacakan dengan suara.
/// * Kalau [listenToStore] `true`, data dimuat ulang diam-diam setiap
///   [store] berubah (misalnya setelah siswa mengumpulkan kuis), sambil
///   tetap menampilkan data lama.
class LoadView<T> extends StatefulWidget {
  const LoadView({
    super.key,
    required this.load,
    required this.loadingMessage,
    required this.builder,
    this.initialData,
    this.listenToStore = true,
    this.scrollable = true,
    this.padding = const EdgeInsets.all(20),
    this.failuresBeforeError = 1,
    this.retryDelay = const Duration(seconds: 3),
    this.announceLoadingMessage = true,
  });

  final Future<T> Function() load;
  final String loadingMessage;
  final Widget Function(BuildContext context, T data, VoidCallback reload)
  builder;

  /// Data yang sudah ada (misalnya dari layar sebelumnya), supaya layar
  /// langsung tampil. Data terbaru tetap dimuat di belakang.
  final T? initialData;
  final bool listenToStore;

  /// `false` kalau LoadView berada di dalam daftar yang sudah bisa
  /// digulir: pesan memuat dan error lalu tampil sebagai Column biasa.
  final bool scrollable;
  final EdgeInsetsGeometry padding;

  /// Muat ulang di latar belakang (data sudah tampil) yang gagal dicoba lagi
  /// diam-diam setelah [retryDelay], sambil tetap menampilkan data lama.
  /// Error baru tampil kalau gagal sebanyak ini berturut-turut. Bawaan 1:
  /// error langsung tampil. Muat pertama selalu langsung menampilkan error.
  final int failuresBeforeError;
  final Duration retryDelay;

  /// `false` kalau layar sudah mengumumkan sendiri apa yang sedang terjadi,
  /// supaya [loadingMessage] tidak menumpuk dengan pengumuman itu. Pesan
  /// tetap tampil di layar, dan error tetap dibacakan.
  final bool announceLoadingMessage;

  @override
  State<LoadView<T>> createState() => _LoadViewState<T>();
}

class _LoadViewState<T> extends State<LoadView<T>> {
  T? _data;
  bool _hasData = false;
  bool _loading = false;

  /// Isi layar sudah tidak ada lagi (HTTP 410), misalnya kelas dihapus guru.
  String? _gone;

  /// Store berubah saat sedang memuat: muat sekali lagi setelahnya.
  bool _again = false;
  String? _error;
  int _serial = 0;
  int _failures = 0;
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initialData != null) {
      _data = widget.initialData;
      _hasData = true;
    }
    if (widget.listenToStore) store.addListener(_onStoreChanged);
    _load(announceLoading: !_hasData);
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    if (widget.listenToStore) store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() => _load(announceLoading: false);

  Future<void> _load({bool announceLoading = true}) async {
    if (_loading) {
      _again = true;
      return;
    }
    final serial = ++_serial;
    setState(() {
      _loading = true;
      if (!_hasData) _error = null;
    });
    if (announceLoading && !_hasData && widget.announceLoadingMessage) {
      // Diumumkan setelah frame ini supaya tidak tertimpa pembacaan judul
      // halaman oleh TalkBack.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _loading && serial == _serial) {
          announce(widget.loadingMessage);
        }
      });
    }
    try {
      final data = await widget.load();
      if (!mounted || serial != _serial) return;
      _failures = 0;
      setState(() {
        _data = data;
        _hasData = true;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || serial != _serial) return;
      if (e.statusCode == 410) {
        setState(() {
          _gone = e.message;
          _loading = false;
        });
      } else {
        _onFailure(e);
      }
    } catch (e) {
      if (!mounted || serial != _serial) return;
      _onFailure(e);
    }
    if (_again && mounted) {
      _again = false;
      _load(announceLoading: false);
    }
  }

  void _onFailure(Object e) {
    _failures++;
    if (_hasData && _failures < widget.failuresBeforeError) {
      // Gangguan sesaat: data lama tetap tampil, coba lagi diam-diam.
      setState(() => _loading = false);
      _retryTimer?.cancel();
      _retryTimer = Timer(widget.retryDelay, () {
        if (mounted) _load(announceLoading: false);
      });
    } else {
      final message = e.toString();
      setState(() {
        _error = message;
        _loading = false;
      });
    }
  }

  void _retry() {
    _failures = 0;
    setState(() {
      // Data lama dibuang supaya pesan memuat tampil lagi dan dibacakan.
      _hasData = false;
      _data = null;
    });
    _load();
  }

  Widget _wrap(List<Widget> children) {
    if (widget.scrollable) {
      return ListView(padding: widget.padding, children: children);
    }
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gone = _gone;
    if (gone != null) {
      return _wrap(goneNotice(context, gone));
    }
    if (_error != null) {
      return _wrap([
        ErrorCard(key: ErrorCard.keyFor(_serial), message: _error!),
        const SizedBox(height: 16),
        PrimaryButton(
          label: 'Coba lagi',
          icon: Icons.refresh,
          onPressed: _loading ? null : _retry,
        ),
      ]);
    }
    if (!_hasData) {
      return _wrap([LoadingMessage(message: widget.loadingMessage)]);
    }
    return widget.builder(
      context,
      _data as T,
      () => _load(announceLoading: false),
    );
  }
}

/// Isi layar yang sudah tidak ada, misalnya kelas dihapus guru. Bukan gangguan
/// yang bisa dicoba lagi, jadi tanpa tombol "Coba lagi".
List<Widget> goneNotice(BuildContext context, String message) => [
  Semantics(
    container: true,
    liveRegion: true,
    child: AppCard(
      color: AppColors.highlight,
      child: Text(message, style: AppType.titleMedium),
    ),
  ),
  const SizedBox(height: 16),
  PrimaryButton(
    label: 'Kembali ke beranda',
    icon: Icons.arrow_back,
    onPressed: () => Navigator.popUntil(context, (route) => route.isFirst),
  ),
];

/// Seberapa sering kelas diperiksa selama layar baca atau kuis terbuka.
const Duration kSubjectCheckInterval = Duration(seconds: 30);

/// Mengganti isi layar dengan pesan kalau kelas yang dibuka siswa dihapus guru.
/// Layar baca tidak meminta data lagi setelah halamannya termuat, jadi kelasnya
/// diperiksa berkala. Di layar guru tidak ada yang diperiksa.
class SubjectGoneGuard extends StatefulWidget {
  const SubjectGoneGuard({super.key, required this.child});

  final Widget child;

  @override
  State<SubjectGoneGuard> createState() => _SubjectGoneGuardState();
}

class _SubjectGoneGuardState extends State<SubjectGoneGuard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    store.addListener(_onStoreChanged);
    _timer = Timer.periodic(
      kSubjectCheckInterval,
      (_) => store.checkOpenSubject(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final gone = store.openSubjectGone;
    if (gone == null) return widget.child;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: goneNotice(context, gone),
    );
  }
}

/// Pesan "sedang memuat" dengan indikator yang berhenti berputar kalau
/// animasi dimatikan. Ikon dan indikator disembunyikan dari screen reader.
///
/// Bukan liveRegion: [LoadView] sudah mengumumkannya, jadi tidak dibaca
/// dua kali.
class LoadingMessage extends StatelessWidget {
  const LoadingMessage({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return Semantics(
      container: true,
      label: message,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: still
                  ? const Icon(Icons.hourglass_top, color: AppColors.white)
                  : const CircularProgressIndicator(strokeWidth: 4),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppType.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}
