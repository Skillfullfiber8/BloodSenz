import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../domain/report_insights.dart';

/// Structured BloodSenz Report Insights layout prioritizing pattern-level
/// observations while keeping lengthy detail organized and scannable.
class ReportInsightsView extends StatelessWidget {
  const ReportInsightsView({
    super.key,
    required this.insights,
  });

  final ReportInsights insights;

  @override
  Widget build(BuildContext context) {
    if (insights.isLegacyPlainText && insights.legacyPlainText != null) {
      return _buildLegacyView();
    }

    final ctx = insights.reportContext;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ctx.isHistoricalReport && ctx.historicalNotice != null) ...[
          _calloutBanner(
            icon: Icons.history_toggle_off_rounded,
            title: 'Historical Report',
            message: ctx.historicalNotice!,
            bg: AppColors.warningSurface,
            border: AppColors.warningBorder,
            fg: AppColors.warningText,
          ),
          const SizedBox(height: 12),
        ],
        _sectionCard(
          title: 'Report Overview',
          icon: Icons.summarize_outlined,
          child: Text(insights.reportOverview, style: AppTextStyles.body),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'Key Observations',
          icon: Icons.insights_outlined,
          child: insights.keyObservations.isEmpty
              ? const Text(
                  'No multi-parameter patterns or notable shifts were identified from the confirmed values.',
                  style: AppTextStyles.bodyMuted,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < insights.keyObservations.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _observationTile(insights.keyObservations[i]),
                    ],
                  ],
                ),
        ),
        if (insights.understandingResults.isNotEmpty) ...[
          const SizedBox(height: 12),
          _expandableCard(
            context: context,
            title: 'Understanding the Results',
            subtitle:
                '${insights.understandingResults.length} relationship & context notes',
            initiallyExpanded: insights.understandingResults.length <= 2,
            children: [
              for (var i = 0; i < insights.understandingResults.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _topicBlock(insights.understandingResults[i]),
              ],
            ],
          ),
        ],
        if (insights.doctorQuestions.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionCard(
            title: 'Points to Discuss with Your Doctor',
            icon: Icons.forum_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < insights.doctorQuestions.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppColors.primaryTeal,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          insights.doctorQuestions[i],
                          style: AppTextStyles.body,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _expandableCard(
          context: context,
          title: 'Report Context',
          subtitle: 'Date, laboratory details, and verification notes',
          initiallyExpanded: ctx.uncertainties.isNotEmpty,
          children: [
            _contextRow('Testing date', ctx.reportDateText),
            _contextRow(
              'Laboratory',
              ctx.laboratoryName ?? 'Not readable on report',
            ),
            const SizedBox(height: 8),
            Text(ctx.flagVsCalculatedNote, style: AppTextStyles.caption),
            if (ctx.uncertainties.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                'Missing or uncertain information',
                style: AppTextStyles.label,
              ),
              const SizedBox(height: 4),
              for (final note in ctx.uncertainties)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '• $note',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.warningText,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Text(ctx.disclaimer, style: AppTextStyles.caption),
          ],
        ),
      ],
    );
  }

  Widget _buildLegacyView() {
    final ctx = insights.reportContext;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ctx.isHistoricalReport && ctx.historicalNotice != null) ...[
          _calloutBanner(
            icon: Icons.history_toggle_off_rounded,
            title: 'Historical Report',
            message: ctx.historicalNotice!,
            bg: AppColors.warningSurface,
            border: AppColors.warningBorder,
            fg: AppColors.warningText,
          ),
          const SizedBox(height: 12),
        ],
        _calloutBanner(
          icon: Icons.info_outline_rounded,
          title: 'Saved Summary',
          message: insights.reportOverview,
          bg: AppColors.accentBlueSoft,
          border: AppColors.border,
          fg: AppColors.accentBlue,
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'Saved Report Summary',
          icon: Icons.notes_outlined,
          child: SelectableText(
            insights.legacyPlainText!,
            style: AppTextStyles.body,
          ),
        ),
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primaryTeal),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: AppTextStyles.sectionTitle)),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _observationTile(InsightObservation obs) {
    final (tone, bg) = switch (obs.priority) {
      InsightPriority.high => (StatusBadgeTone.warning, AppColors.warningSurface),
      InsightPriority.medium => (StatusBadgeTone.info, AppColors.accentBlueSoft),
      InsightPriority.low => (StatusBadgeTone.neutral, AppColors.background),
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  obs.title,
                  style: AppTextStyles.cardTitle,
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge(
                label: obs.priority.label,
                tone: tone,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(obs.summary, style: AppTextStyles.body),
          if (obs.relatedParameters.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: obs.relatedParameters
                  .map(
                    (param) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(param, style: AppTextStyles.caption),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _topicBlock(InsightExplanationTopic topic) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(topic.topic, style: AppTextStyles.cardTitle),
          const SizedBox(height: 4),
          Text(topic.explanation, style: AppTextStyles.body),
        ],
      ),
    );
  }

  Widget _expandableCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required bool initiallyExpanded,
    required List<Widget> children,
  }) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          title: Text(title, style: AppTextStyles.sectionTitle),
          subtitle: Text(subtitle, style: AppTextStyles.caption),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contextRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: Text(label, style: AppTextStyles.caption)),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTextStyles.label,
            ),
          ),
        ],
      ),
    );
  }

  Widget _calloutBanner({
    required IconData icon,
    required String title,
    required String message,
    required Color bg,
    required Color border,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.label.copyWith(color: fg)),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: AppTextStyles.caption.copyWith(color: fg),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
