import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/odi_tour.dart';
import '../models/models.dart';
import '../services/a11y_focus.dart';
import '../services/announce.dart';
import '../services/pronunciation.dart';
import '../services/settings.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'mascot.dart';
import 'odi_target.dart';
import 'playful.dart';

/// Pesan saat tur ditutup. Publik untuk tes.
const String kTourDoneMessage =
    'Panduan Odi selesai. Bisa diputar ulang dari Profil.';
const String kTourSkippedMessage =
    'Panduan Odi dilewati. Bisa diputar ulang dari Profil.';

/// Jeda setelah fokus dipindah ke ucapan Odi. Selama jeda ini, kabar
/// "fokus pindah" dianggap berasal dari perpindahan itu sendiri, bukan dari
/// siswa yang menggeser.
const Duration kTourFocusGrace = Duration(milliseconds: 800);

/// Pemasang tur Odi di kerangka guru/siswa. Tur diputar otomatis sekali per
/// akun di perangkat ini (setelah transisi layar selesai, supaya TalkBack
/// membaca ucapan Odi, bukan judul beranda), dan setiap kali tombol "Putar
/// ulang panduan Odi" di Profil ditekan ([odiTour]).
class OdiTourLayer extends StatefulWidget {
  const OdiTourLayer({
    super.key,
    required this.role,
    required this.onStart,
    required this.child,
  });

  final UserRole role;

  /// Dipanggil sebelum tur mulai: kerangka pindah ke tab pertama supaya
  /// elemen yang disorot terlihat.
  final VoidCallback onStart;
  final Widget child;

  @override
  State<OdiTourLayer> createState() => _OdiTourLayerState();
}

class _OdiTourLayerState extends State<OdiTourLayer> {
  bool _active = false;

  /// Bertambah setiap tur dimulai, supaya tur yang diputar ulang mulai dari
  /// langkah pertama.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    odiTour.addListener(_start);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null || animation.isCompleted) {
        _startOnce();
        return;
      }
      late final AnimationStatusListener listener;
      listener = (status) {
        if (!status.isCompleted) return;
        animation.removeStatusListener(listener);
        if (mounted) _startOnce();
      };
      animation.addStatusListener(listener);
    });
  }

  @override
  void dispose() {
    odiTour.removeListener(_start);
    super.dispose();
  }

  void _startOnce() {
    final account = store.currentUser;
    if (!Settings.offerTour || account == null) return;
    if (Settings.tourSeen(account.email)) return;
    _start();
  }

  void _start() {
    if (!mounted) return;
    final account = store.currentUser;
    if (account != null) Settings.markTourSeen(account.email);
    widget.onStart();
    setState(() {
      _active = true;
      _run++;
    });
  }

  void _close() {
    if (mounted) setState(() => _active = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (_active)
          Positioned.fill(
            child: OdiTourOverlay(
              key: ValueKey(_run),
              steps: tourFor(widget.role),
              onClose: _close,
            ),
          ),
      ],
    );
  }
}

/// Tur Odi di atas layar asli: lapisan ungu tua dengan lubang bercincin
/// kuning di elemen yang sedang dijelaskan, Odi dengan balon ucapan, dan
/// tombol Lanjut, Kembali, Lewati panduan.
///
/// Layar di bawahnya tidak bisa disentuh dan disembunyikan dari TalkBack
/// (`BlockSemantics`) selama tur. Setiap langkah, fokus TalkBack pindah ke
/// ucapan Odi (yang lalu dibacakan), dan setelah perkiraan waktu bacanya ke
/// tombol Lanjut, kecuali siswa sudah memindahkan fokus sendiri. Tanpa
/// geser; tombol kembali Android menutup tur.
class OdiTourOverlay extends StatefulWidget {
  const OdiTourOverlay({super.key, required this.steps, required this.onClose});

  final List<OdiTourStep> steps;
  final VoidCallback onClose;

  @override
  State<OdiTourOverlay> createState() => _OdiTourOverlayState();
}

class _OdiTourOverlayState extends State<OdiTourOverlay> {
  int _index = 0;
  Rect? _hole;

  final _bubbleKey = GlobalKey(debugLabel: 'ucapan Odi');
  final _nextKey = GlobalKey(debugLabel: 'tombol Lanjut');
  final _nextFocus = FocusNode(debugLabel: 'tombol Lanjut');

  Timer? _focusTimer;
  Timer? _graceTimer;
  bool _inGrace = false;

  OdiTourStep get _step => widget.steps[_index];
  bool get _last => _index == widget.steps.length - 1;

  @override
  void initState() {
    super.initState();
    _showStep();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ukuran layar berubah (diputar): ukur ulang sorotan.
    MediaQuery.sizeOf(context);
    _measureLater();
  }

  @override
  void dispose() {
    _cancelAutoFocus();
    _nextFocus.dispose();
    super.dispose();
  }

  String _label(int index) {
    final step = widget.steps[index];
    return 'Odi, langkah ${index + 1} dari ${widget.steps.length}: '
        '${step.title}. ${step.text}';
  }

  void _showStep() {
    _hole = null;
    final target = _step.target;
    if (target != null) {
      final targetContext = OdiTarget.contextOf(target);
      if (targetContext != null) {
        // Elemen di dalam daftar yang tergulir: gulir sampai terlihat.
        Scrollable.ensureVisible(targetContext, alignment: 0.25);
      }
    }
    _measureLater();
    moveScreenReaderFocus(_bubbleKey);
    _scheduleFocusOnNext();
  }

  void _measureLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _step.target;
      final box = context.findRenderObject();
      Rect? hole;
      if (target != null && box is RenderBox && box.hasSize) {
        final rect = OdiTarget.rectOf(target, box);
        // Elemen di luar layar (misalnya di tab lain) tidak disorot.
        if (rect != null && (Offset.zero & box.size).overlaps(rect)) {
          hole = rect;
        }
      }
      if (hole != _hole) setState(() => _hole = hole);
    });
  }

  /// Setelah ucapan Odi dibacakan, fokus pindah ke tombol Lanjut. Batal
  /// kalau siswa memindahkan fokus sendiri (geser TalkBack atau Tab).
  void _scheduleFocusOnNext() {
    _cancelAutoFocus();
    final index = _index;
    _inGrace = true;
    _graceTimer = Timer(kTourFocusGrace, () => _inGrace = false);
    ScreenReaderFocusWatch.addListener(_userMovedFocus);
    FocusManager.instance.addListener(_userMovedFocus);
    _focusTimer = Timer(screenReaderReadingTime(_label(index)), () {
      _cancelAutoFocus();
      if (!mounted || _index != index) return;
      _nextFocus.requestFocus();
      moveScreenReaderFocus(_nextKey);
    });
  }

  void _userMovedFocus() {
    if (_inGrace) return;
    _cancelAutoFocus();
  }

  void _cancelAutoFocus() {
    _focusTimer?.cancel();
    _focusTimer = null;
    _graceTimer?.cancel();
    _graceTimer = null;
    _inGrace = false;
    ScreenReaderFocusWatch.removeListener(_userMovedFocus);
    FocusManager.instance.removeListener(_userMovedFocus);
  }

  void _go(int index) {
    if (index < 0 || index >= widget.steps.length) return;
    setState(() => _index = index);
    _showStep();
  }

  void _close(String message) {
    _cancelAutoFocus();
    announce(message);
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final hole = _hole;
    final cardOnTop = hole != null && hole.center.dy > size.height / 2;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(kTourSkippedMessage);
      },
      child: BlockSemantics(
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: Material(
            type: MaterialType.transparency,
            child: Theme(
              data: aprevoOnPurpleTheme,
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: AppColors.white),
                child: Stack(
                  children: [
                    // Lapisan dan cincin sorotan: hiasan, menahan sentuhan
                    // ke layar di bawahnya.
                    Positioned.fill(
                      child: ExcludeSemantics(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: Loop(
                            duration: const Duration(milliseconds: 1600),
                            builder: (context, t) => CustomPaint(
                              painter: OdiSpotlightPainter(hole: hole, t: t),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: cardOnTop
                          ? Alignment.topCenter
                          : Alignment.bottomCenter,
                      child: SafeArea(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: kContentMaxWidth,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                            child: _card(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card() {
    final step = _step;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ExcludeSemantics(
              child: Mascot(
                size: 88,
                mood: step.mood,
                wave: _index == 0,
                decorative: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                key: _bubbleKey,
                container: true,
                label: readAloud(_label(_index)),
                excludeSemantics: true,
                child: AppCard(
                  color: AppColors.white,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Langkah ${_index + 1} dari ${widget.steps.length}',
                        style: AppType.bodySmall,
                      ),
                      const SizedBox(height: 2),
                      Text(step.title, style: AppType.titleMedium),
                      const SizedBox(height: 6),
                      Text(step.text, style: AppType.bodyLarge),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        PrimaryButton(
          label: _last ? 'Selesai' : 'Lanjut',
          icon: _last ? Icons.check : Icons.arrow_forward,
          labelKey: _nextKey,
          focusNode: _nextFocus,
          onPressed: _last
              ? () => _close(kTourDoneMessage)
              : () => _go(_index + 1),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: const Text('Kembali'),
                onPressed: _index == 0 ? null : () => _go(_index - 1),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.close),
                label: const Text('Lewati panduan'),
                onPressed: () => _close(kTourSkippedMessage),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lapisan ungu tua dengan lubang di [hole] dan cincin kuning yang berdenyut
/// pelan (diam kalau animasi dimatikan). Publik untuk tes.
class OdiSpotlightPainter extends CustomPainter {
  const OdiSpotlightPainter({required this.hole, this.t = 0});

  final Rect? hole;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final scrim = Paint()..color = AppColors.ink.withValues(alpha: 0.82);
    final rect = hole;
    if (rect == null) {
      canvas.drawRect(Offset.zero & size, scrim);
      return;
    }
    final ring = RRect.fromRectAndRadius(
      rect.inflate(6),
      const Radius.circular(18),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(ring),
      scrim,
    );
    // Denyut: cincin melebar sedikit lalu kembali.
    final pulse = (t < 0.5 ? t : 1 - t) * 2;
    canvas.drawRRect(
      ring.inflate(2 + pulse * 3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = AppColors.accent,
    );
  }

  @override
  bool shouldRepaint(OdiSpotlightPainter oldDelegate) =>
      oldDelegate.hole != hole || oldDelegate.t != t;
}
