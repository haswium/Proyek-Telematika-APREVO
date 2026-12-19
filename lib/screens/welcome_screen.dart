import 'package:flutter/material.dart';

import '../config/brand.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/mascot.dart';
import '../widgets/playful.dart';
import 'login_screen.dart';
import 'register_screen.dart';

/// Layar sambutan: logo pita dan nama APREVO, tagline, Odi besar yang
/// melambai di tengah, lalu tombol Masuk dan Daftar.
///
/// Latar ([WelcomeBackdrop]) dan Odi hanya hiasan, disembunyikan dari screen
/// reader. TalkBack membaca: APREVO (judul layar), tagline, penjelasan
/// singkat, Masuk, Daftar. Kalau animasi dimatikan, Odi tampil diam.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _push(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      welcome: true,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              children: [
                FadeSlideIn(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const AprevoLogo(size: 64),
                      const SizedBox(width: 12),
                      Semantics(
                        header: true,
                        // Layar ini tanpa AppBar: judul ini yang dibacakan
                        // TalkBack saat layar terbuka.
                        namesRoute: true,
                        child: const Text(
                          'APREVO',
                          style: TextStyle(
                            color: AppColors.white,
                            fontSize: 38,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 80),
                  child: Text(
                    kAppTagline,
                    textAlign: TextAlign.center,
                    style: AppType.titleMedium.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Odi menjadi pusat layar. Hiasan: tidak dibacakan.
                const ExcludeSemantics(
                  child: BounceIn(
                    delay: Duration(milliseconds: 150),
                    child: Mascot(size: 220, wave: true, decorative: true),
                  ),
                ),
                const SizedBox(height: 8),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 250),
                  child: AppCard(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      'Hai, aku Odi! APREVO adalah media belajar interaktif '
                      'yang dirancang untuk belajar dengan TalkBack.',
                      textAlign: TextAlign.center,
                      style: AppType.bodyMedium,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 350),
                  child: Column(
                    children: [
                      PrimaryButton(
                        label: 'Masuk',
                        onPressed: () => _push(context, const LoginScreen()),
                      ),
                      const SizedBox(height: 12),
                      Bouncy(
                        child: OutlinedButton(
                          onPressed: () =>
                              _push(context, const RegisterScreen()),
                          child: const Text('Daftar'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
