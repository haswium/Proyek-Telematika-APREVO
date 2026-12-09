import 'package:flutter/material.dart';

import '../services/pronunciation.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'mascot.dart';

/// Label TalkBack satu gelembung: "Kamu: ..." atau "Odi: ...".
String chatBubbleLabel(String message, {required bool isUser}) =>
    '${isUser ? 'Kamu' : 'Odi'}: ${readAloud(message)}';

/// Satu gelembung chat. TalkBack membacanya sebagai satu label utuh. Jawaban
/// AI memakai avatar kecil Odi yang disembunyikan dari screen reader.
/// [live]: jawaban terbaru, langsung dibacakan. [focusKey] untuk
/// `moveScreenReaderFocus`.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.isUser,
    this.live = false,
    this.focusKey,
  });

  final String message;
  final bool isUser;
  final bool live;
  final GlobalKey? focusKey;

  @override
  Widget build(BuildContext context) {
    final bubble = Semantics(
      key: focusKey,
      container: true,
      liveRegion: live,
      label: chatBubbleLabel(message, isUser: isUser),
      excludeSemantics: true,
      child: AppCard(
        color: isUser ? AppColors.highlight : AppColors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Text(message, style: AppType.bodyLarge),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: isUser
          ? Padding(padding: const EdgeInsets.only(left: 48), child: bubble)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Mascot(size: 40, decorative: true),
                const SizedBox(width: 8),
                Expanded(child: bubble),
              ],
            ),
    );
  }
}
