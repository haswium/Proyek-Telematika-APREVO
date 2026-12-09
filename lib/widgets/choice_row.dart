import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../services/pronunciation.dart';

/// Satu pilihan dari beberapa (seperti tombol radio), dengan label utuh.
///
/// TalkBack dan NVDA membaca label, status terpilih ("dicentang" atau
/// "checked"), dan bahwa pilihan ini satu kelompok dengan pilihan lain.
/// Ketuk sekali (atau Enter/Spasi dengan keyboard) untuk memilih. Tidak ada
/// gestur geser.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onSelected,
    this.subtitle,
    this.semanticLabel,
  });

  final String title;
  final String? subtitle;
  final bool selected;

  /// `null` membuat pilihan tidak aktif.
  final VoidCallback? onSelected;

  /// Label untuk screen reader kalau berbeda dari judul dan keterangannya.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final label = pronounce(
      semanticLabel ?? (subtitle == null ? title : '$title. $subtitle'),
    );
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: onSelected != null,
      label: label,
      onTap: onSelected,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: selected ? AppColors.highlight : AppColors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onSelected,
            borderRadius: BorderRadius.circular(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kTouchTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppType.titleMedium),
                          if (subtitle != null)
                            Text(subtitle!, style: AppType.bodySmall),
                        ],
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
}
