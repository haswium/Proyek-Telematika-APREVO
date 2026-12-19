import 'package:flutter/material.dart';

import '../config/brand.dart';
import '../data/app_store.dart';
import '../theme/app_theme.dart';
import '../widgets/playful.dart';
import 'auth_flow.dart';
import 'welcome_screen.dart';

/// Layar pembuka: latar ungu bergradasi, logo pita, tagline, lalu pindah sendiri
/// ke layar sambutan. Bisa diketuk untuk langsung lanjut.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _goNext();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _goNext() {
    if (_left || !mounted) return;
    _left = true;
    // Kalau masih masuk dari sebelumnya, langsung ke beranda.
    final user = store.restoreSession();
    if (user != null) {
      goHome(context, user);
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const WelcomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _goNext,
        child: WelcomeBackdrop(
          child: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BounceIn(child: AprevoLogo(size: 130)),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: const Text(
                      'APREVO',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      kAppTagline,
                      textAlign: TextAlign.center,
                      style: AppType.titleMedium.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
