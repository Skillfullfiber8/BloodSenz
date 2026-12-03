import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'status_badge.dart';

/// Healthcare report summary card with subtle elevation, border, and clear badges.
class ReportCard extends StatelessWidget {
  const ReportCard({
    super.key,
    required this.title,
    required this.dateLabel,
    required this.parameterCount,
    required this.isConfirmed,
    required this.hasExplanation,
    required this.onTap,
    this.laboratoryName,
  });

  final String title;
  final String dateLabel;
  final String? laboratoryName;
  final int parameterCount;
  final bool isConfirmed;
  final bool hasExplanation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[
      if (laboratoryName != null && laboratoryName!.trim().isNotEmpty)
        laboratoryName!.trim(),
      dateLabel,
      '$parameterCount ${parameterCount == 1 ? 'parameter' : 'parameters'}',
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.primaryTealSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.description_outlined,
                        color: AppColors.primaryTeal,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: AppTextStyles.cardTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitleParts.join(' • '),
                            style: AppTextStyles.caption,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusBadge(
                      label: isConfirmed
                          ? 'Confirmed by you'
                          : 'Needs verification',
                      tone: isConfirmed
                          ? StatusBadgeTone.positive
                          : StatusBadgeTone.warning,
                      icon: isConfirmed
                          ? Icons.verified_outlined
                          : Icons.pending_actions_outlined,
                    ),
                    StatusBadge(
                      label: hasExplanation
                          ? 'Insights ready'
                          : 'No insights yet',
                      tone: hasExplanation
                          ? StatusBadgeTone.info
                          : StatusBadgeTone.neutral,
                      icon: hasExplanation
                          ? Icons.auto_awesome_outlined
                          : Icons.notes_outlined,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
