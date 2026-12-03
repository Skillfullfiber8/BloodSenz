import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Minimal clinical brand mark and wordmark for BloodSenz.
class BloodSenzLogo extends StatelessWidget {
  const BloodSenzLogo({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final iconSize = compact ? 32.0 : 40.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: iconSize,
          height: iconSize,
          decoration: BoxDecoration(
            color: AppColors.primaryTealSoft,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.primaryTealBorder),
          ),
          child: Icon(
            Icons.bloodtype_outlined,
            color: AppColors.primaryTeal,
            size: compact ? 18 : 22,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'BloodSenz',
          style: (compact ? AppTextStyles.sectionTitle : AppTextStyles.pageTitle)
              .copyWith(letterSpacing: -0.4),
        ),
      ],
    );
  }
}
