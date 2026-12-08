import 'package:flutter/material.dart';

import '../services/math_speech.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Satu gelembung chat. TalkBack membacanya sebagai satu label utuh:
/// "Kamu: ..." atau "AI: ...". [live]: jawaban terbaru, langsung dibacakan.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.isUser,
    this.live = false,
  });

  final String message;
  final bool isUser;
  final bool live;

  String get semanticLabel =>
      '${isUser ? 'Kamu' : 'AI'}: ${mathSpeech(message)}';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: 12,
        left: isUser ? 40 : 0,
        right: isUser ? 0 : 40,
      ),
      child: Semantics(
        container: true,
        liveRegion: live,
        label: semanticLabel,
        excludeSemantics: true,
        child: AppCard(
          color: isUser ? AppColors.highlight : AppColors.white,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isUser ? 'Kamu' : 'AI', style: AppType.bodySmall),
              const SizedBox(height: 4),
              Text(message, style: AppType.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}
