import 'package:url_launcher/url_launcher.dart';

/// Membuka alamat web di browser HP (atau tab baru di versi web).
///
/// Variabel, bukan fungsi tetap, supaya tes bisa menggantinya tanpa membuka
/// browser sungguhan.
Future<bool> Function(Uri url) openExternalUrl = (url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);
