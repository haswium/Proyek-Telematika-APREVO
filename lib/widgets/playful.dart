import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Semua animasi di APREVO hanya hiasan. Kalau pengguna mematikan animasi di
/// pengaturan aksesibilitas HP ("Hapus animasi"), semuanya ikut berhenti.
bool reduceMotion(BuildContext context) =>
    MediaQuery.of(context).disableAnimations;

/// Animasi berulang. [builder] menerima nilai `t` dari 0 sampai 1.
class Loop extends StatefulWidget {
  const Loop({
    super.key,
    required this.builder,
    this.duration = const Duration(seconds: 3),
  });

  final Duration duration;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<Loop> createState() => _LoopState();
}

class _LoopState extends State<Loop> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => widget.builder(context, _controller.value),
    );
  }
}

/// Muncul sambil naik sedikit. Dipakai untuk kartu dan baris daftar.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  static const int _moveMs = 420;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.delay.inMilliseconds + _moveMs),
  );

  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMilliseconds / (widget.delay.inMilliseconds + _moveMs),
      1,
      curve: Curves.easeOutCubic,
    ),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _animation,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _animation.value,
        // Tetap terbaca screen reader walau masih transparan.
        alwaysIncludeSemantics: true,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - _animation.value)),
          child: child,
        ),
      ),
    );
  }
}

/// Mengecil sedikit saat ditekan, seperti tombol empuk.
class Bouncy extends StatefulWidget {
  const Bouncy({super.key, required this.child});

  final Widget child;

  @override
  State<Bouncy> createState() => _BouncyState();
}

class _BouncyState extends State<Bouncy> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed && !reduceMotion(context) ? 0.96 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Muncul dengan pantulan kecil: membesar dari 85% sampai sedikit lewat,
/// lalu kembali ke ukuran asli. Hiasan; kalau animasi dimatikan, langsung
/// tampil diam.
class BounceIn extends StatefulWidget {
  const BounceIn({super.key, required this.child, this.delay = Duration.zero});

  final Widget child;
  final Duration delay;

  @override
  State<BounceIn> createState() => _BounceInState();
}

class _BounceInState extends State<BounceIn>
    with SingleTickerProviderStateMixin {
  static const int _moveMs = 700;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.delay.inMilliseconds + _moveMs),
  );

  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMilliseconds / (widget.delay.inMilliseconds + _moveMs),
      1,
      curve: Curves.elasticOut,
    ),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _animation,
      child: widget.child,
      builder: (context, child) => Transform.scale(
        scale: 0.85 + 0.15 * _animation.value,
        child: Opacity(
          opacity: _controller.value == 0
              ? 0
              : (_animation.value * 2).clamp(0.0, 1.0),
          alwaysIncludeSemantics: true,
          child: child,
        ),
      ),
    );
  }
}

/// Latar layar awal (pembuka, sambutan, masuk, daftar, pilih peran):
/// gradasi ungu tua ke ungu, dengan dua bukit lembut ungu muda di bawah.
/// Diam dan hanya hiasan, jadi disembunyikan dari screen reader.
class WelcomeBackdrop extends StatelessWidget {
  const WelcomeBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: CustomPaint(painter: WelcomeBackdropPainter()),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Lukisan [WelcomeBackdrop]. Publik supaya tes bisa memastikan layar awal
/// memakainya.
class WelcomeBackdropPainter extends CustomPainter {
  const WelcomeBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.ink, AppColors.bgBottom, AppColors.primary],
          stops: [0, 0.45, 1],
        ).createShader(rect),
    );

    final w = size.width;
    final h = size.height;
    // Bukit belakang, lebih tinggi dan lebih samar.
    final back = Path()
      ..moveTo(0, h * 0.80)
      ..quadraticBezierTo(w * 0.30, h * 0.70, w * 0.62, h * 0.79)
      ..quadraticBezierTo(w * 0.85, h * 0.85, w, h * 0.76)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      back,
      Paint()..color = AppColors.lilac.withValues(alpha: 0.10),
    );
    // Bukit depan.
    final front = Path()
      ..moveTo(0, h * 0.90)
      ..quadraticBezierTo(w * 0.40, h * 0.82, w * 0.72, h * 0.90)
      ..quadraticBezierTo(w * 0.88, h * 0.94, w, h * 0.88)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      front,
      Paint()..color = AppColors.lilac.withValues(alpha: 0.16),
    );
  }

  @override
  bool shouldRepaint(WelcomeBackdropPainter oldDelegate) => false;
}

/// Skor bintang, 0 sampai 3. Bintang muncul satu per satu.
/// TalkBack membacanya sebagai satu kalimat, bukan tiga ikon.
class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.stars, this.size = 56});

  final int stars;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$stars dari 3 bintang',
      image: true,
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < 3; i++)
            FadeSlideIn(
              delay: Duration(milliseconds: 250 + i * 280),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Garis tepi gelap supaya bintang tetap terlihat jelas.
                  Icon(Icons.star_rounded, size: size, color: AppColors.ink),
                  Icon(
                    Icons.star_rounded,
                    size: size * 0.8,
                    color: i < stars ? AppColors.sun : AppColors.white,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Logo APREVO (`assets/logo_aprevo.png`) di atas lingkaran putih, supaya
/// gradasi ungunya tetap terlihat di latar ungu. Hanya hiasan; nama
/// aplikasinya dibacakan dari teks di sebelahnya.
class AprevoLogo extends StatelessWidget {
  const AprevoLogo({super.key, this.size = 96});

  /// Diameter lingkaran putih.
  final double size;

  static const String asset = 'assets/logo_aprevo.png';

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.16),
        decoration: const BoxDecoration(
          color: AppColors.white,
          shape: BoxShape.circle,
        ),
        child: Image.asset(asset, fit: BoxFit.contain),
      ),
    );
  }
}

/// Kerangka layar APREVO: latar ungu bergradasi dengan hiasan, dan isi
/// berwarna putih di atasnya. Dipakai sebagai pengganti `Scaffold`.
class PurpleScaffold extends StatelessWidget {
  const PurpleScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
    this.backgroundColor,
    this.floatingActionButton,
    this.welcome = false,
  });

  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;

  /// Diabaikan; latarnya selalu ungu. Ada supaya kode lama tetap cocok.
  final Color? backgroundColor;

  /// `true` di layar awal (sambutan, masuk, daftar, pilih peran): latar
  /// [WelcomeBackdropPainter] tanpa lengkung di pojok.
  final bool welcome;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgBottom,
      appBar: appBar,
      bottomNavigationBar: bottomNavigationBar,
      floatingActionButton: floatingActionButton,
      body: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: CustomPaint(
                painter: welcome
                    ? const WelcomeBackdropPainter()
                    : const _BackdropPainter(),
              ),
            ),
          ),
          Theme(
            data: aprevoOnPurpleTheme,
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: AppColors.white),
              // Di layar lebar (browser di laptop, tablet) isi berada di
              // tengah dengan lebar baca yang nyaman, tidak melar ke seluruh
              // layar.
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: kContentMaxWidth),
                  child: body,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hiasan latar: gradasi ungu dengan dua lengkung besar ungu muda.
/// Diam, supaya tidak mengganggu isi.
class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.bgTop, AppColors.bgBottom],
        ).createShader(rect),
    );

    final paint = Paint();
    final w = size.width;
    final h = size.height;

    // Dua lengkung besar di pojok.
    paint.color = const Color(0x1FCDBDFF);
    canvas.drawCircle(Offset(w * 1.05, h * 0.08), w * 0.42, paint);
    canvas.drawCircle(Offset(-w * 0.12, h * 0.78), w * 0.38, paint);
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) => false;
}

/// Lembar putih dengan gaya stiker, untuk membungkus form di latar ungu.
class Sheet extends StatelessWidget {
  const Sheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.fromBorderSide(kStickerSide),
        boxShadow: kStickerShadow,
      ),
      child: Theme(
        data: buildAprevoTheme(),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: AppColors.ink),
          child: child,
        ),
      ),
    );
  }
}
