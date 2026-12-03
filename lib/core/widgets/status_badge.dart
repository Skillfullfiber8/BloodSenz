import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

enum StatusBadgeTone {
  positive,
  warning,
  danger,
  info,
  neutral,
}

/// Accessible status indicator that always pairs color with an icon and label.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final StatusBadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg, defaultIcon) = switch (tone) {
      StatusBadgeTone.positive => (
          AppColors.successSurface,
          AppColors.successBorder,
          AppColors.successText,
          Icons.check_circle_outline,
        ),
      StatusBadgeTone.warning => (
          AppColors.warningSurface,
          AppColors.warningBorder,
          AppColors.warningText,
          Icons.warning_amber_rounded,
        ),
      StatusBadgeTone.danger => (
          AppColors.dangerSurface,
          AppColors.dangerBorder,
          AppColors.dangerText,
          Icons.error_outline,
        ),
      StatusBadgeTone.info => (
          AppColors.accentBlueSoft,
          AppColors.border,
          AppColors.accentBlue,
          Icons.info_outline,
        ),
      StatusBadgeTone.neutral => (
          AppColors.surfaceMuted,
          AppColors.border,
          AppColors.textSecondary,
          Icons.circle_outlined,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? defaultIcon, size: 13, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.badge.copyWith(color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
