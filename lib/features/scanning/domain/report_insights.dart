import 'dart:convert';

/// Priority level for an observation in Report Insights.
enum InsightPriority {
  high,
  medium,
  low;

  static InsightPriority fromString(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      'high' => InsightPriority.high,
      'medium' => InsightPriority.medium,
      _ => InsightPriority.low,
    };
  }

  String get label => switch (this) {
        InsightPriority.high => 'High relevance',
        InsightPriority.medium => 'Notable',
        InsightPriority.low => 'Note',
      };
}

/// Multi-parameter pattern or prioritized finding inside Key Observations.
class InsightObservation {
  const InsightObservation({
    required this.title,
    required this.summary,
    required this.priority,
    this.relatedParameters = const [],
  });

  final String title;
  final String summary;
  final InsightPriority priority;
  final List<String> relatedParameters;

  factory InsightObservation.fromJson(Map<String, dynamic> json) {
    final rawParams = json['related_parameters'];
    final params = rawParams is List
        ? rawParams
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    return InsightObservation(
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? (json['title'] as String).trim()
          : 'Observation',
      summary: (json['summary'] as String?)?.trim() ?? '',
      priority: InsightPriority.fromString(json['priority'] as String?),
      relatedParameters: params,
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'summary': summary,
        'priority': priority.name,
        'related_parameters': relatedParameters,
      };
}

/// Plain-language interpretation topic explaining relationships or concepts
/// (for example percentage vs absolute counts) without repeating raw cards.
class InsightExplanationTopic {
  const InsightExplanationTopic({
    required this.topic,
    required this.explanation,
  });

  final String topic;
  final String explanation;

  factory InsightExplanationTopic.fromJson(Map<String, dynamic> json) {
    return InsightExplanationTopic(
      topic: (json['topic'] as String?)?.trim().isNotEmpty == true
          ? (json['topic'] as String).trim()
          : 'Understanding your results',
      explanation: (json['explanation'] as String?)?.trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'topic': topic,
        'explanation': explanation,
      };
}

/// Metadata, uncertainty, and historical context accompanying Report Insights.
class ReportInsightsContext {
  const ReportInsightsContext({
    required this.reportDateText,
    this.laboratoryName,
    required this.isHistoricalReport,
    this.historicalNotice,
    this.uncertainties = const [],
    required this.flagVsCalculatedNote,
    required this.disclaimer,
  });

  final String reportDateText;
  final String? laboratoryName;
  final bool isHistoricalReport;
  final String? historicalNotice;
  final List<String> uncertainties;
  final String flagVsCalculatedNote;
  final String disclaimer;

  static const String defaultDisclaimer =
      'BloodSenz provides informational Report Insights only and is not a medical diagnosis. Reference ranges vary by laboratory, age, sex, and clinical context. Discuss these findings with a qualified healthcare professional.';

  factory ReportInsightsContext.fromJson(Map<String, dynamic> json) {
    final rawUncertainties = json['uncertainties'];
    final uncertainties = rawUncertainties is List
        ? rawUncertainties
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    final rawDate = (json['report_date'] as String?)?.trim();
    final rawLab = (json['laboratory_name'] as String?)?.trim();
    final rawHistNotice = (json['historical_notice'] as String?)?.trim();
    final rawFlagNote = (json['flag_vs_calculated_note'] as String?)?.trim();
    final rawDisclaimer = (json['disclaimer'] as String?)?.trim();

    return ReportInsightsContext(
      reportDateText:
          (rawDate != null && rawDate.isNotEmpty) ? rawDate : 'Not recorded',
      laboratoryName:
          (rawLab != null && rawLab.isNotEmpty) ? rawLab : null,
      isHistoricalReport: json['is_historical_report'] as bool? ?? false,
      historicalNotice:
          (rawHistNotice != null && rawHistNotice.isNotEmpty)
              ? rawHistNotice
              : null,
      uncertainties: uncertainties,
      flagVsCalculatedNote: (rawFlagNote != null && rawFlagNote.isNotEmpty)
          ? rawFlagNote
          : 'Laboratory-printed flags reflect the lab’s own reporting criteria, whereas BloodSenz range status is calculated strictly from the printed numeric bounds.',
      disclaimer: (rawDisclaimer != null && rawDisclaimer.isNotEmpty)
          ? rawDisclaimer
          : defaultDisclaimer,
    );
  }

  Map<String, dynamic> toJson() => {
        'report_date': reportDateText,
        'laboratory_name': laboratoryName,
        'is_historical_report': isHistoricalReport,
        'historical_notice': historicalNotice,
        'uncertainties': uncertainties,
        'flag_vs_calculated_note': flagVsCalculatedNote,
        'disclaimer': disclaimer,
      };
}

/// Structured, provider-agnostic BloodSenz Report Insights model.
///
/// Serializes cleanly to JSON for storage in the existing `aiExplanation`
/// Firestore field while remaining backward-compatible with legacy plain-text
/// saved reports.
class ReportInsights {
  const ReportInsights({
    required this.reportOverview,
    required this.keyObservations,
    required this.understandingResults,
    required this.doctorQuestions,
    required this.reportContext,
    this.isLegacyPlainText = false,
    this.legacyPlainText,
  });

  final String reportOverview;
  final List<InsightObservation> keyObservations;
  final List<InsightExplanationTopic> understandingResults;
  final List<String> doctorQuestions;
  final ReportInsightsContext reportContext;
  final bool isLegacyPlainText;
  final String? legacyPlainText;

  factory ReportInsights.fromJson(Map<String, dynamic> json) {
    final rawObservations = json['key_observations'];
    final observations = rawObservations is List
        ? rawObservations
            .whereType<Map>()
            .map((e) => InsightObservation.fromJson(Map<String, dynamic>.from(e)))
            .where((o) => o.summary.isNotEmpty)
            .toList()
        : const <InsightObservation>[];

    final rawUnderstanding = json['understanding_results'];
    final topics = rawUnderstanding is List
        ? rawUnderstanding
            .whereType<Map>()
            .map(
              (e) => InsightExplanationTopic.fromJson(
                Map<String, dynamic>.from(e),
              ),
            )
            .where((t) => t.explanation.isNotEmpty)
            .toList()
        : const <InsightExplanationTopic>[];

    final rawQuestions = json['points_to_discuss'];
    final questions = rawQuestions is List
        ? rawQuestions
            .map((e) => e.toString().trim())
            .where((q) => q.isNotEmpty)
            .toList()
        : const <String>[];

    final rawContext = json['report_context'];
    final context = rawContext is Map
        ? ReportInsightsContext.fromJson(Map<String, dynamic>.from(rawContext))
        : const ReportInsightsContext(
            reportDateText: 'Not recorded',
            isHistoricalReport: false,
            flagVsCalculatedNote:
                'Laboratory-printed flags reflect the lab’s own criteria, whereas BloodSenz status is calculated from printed numeric bounds.',
            disclaimer: ReportInsightsContext.defaultDisclaimer,
          );

    return ReportInsights(
      reportOverview:
          (json['report_overview'] as String?)?.trim().isNotEmpty == true
              ? (json['report_overview'] as String).trim()
              : 'Summary generated from your confirmed report parameters.',
      keyObservations: observations,
      understandingResults: topics,
      doctorQuestions: questions,
      reportContext: context,
    );
  }

  Map<String, dynamic> toJson() => {
        'schema_version': 2,
        'report_overview': reportOverview,
        'key_observations': keyObservations.map((o) => o.toJson()).toList(),
        'understanding_results':
            understandingResults.map((t) => t.toJson()).toList(),
        'points_to_discuss': doctorQuestions,
        'report_context': reportContext.toJson(),
      };

  String toStorageString() {
    if (isLegacyPlainText && legacyPlainText != null) {
      return legacyPlainText!;
    }
    return jsonEncode(toJson());
  }

  /// Parses either a v2 structured JSON payload or a legacy plain-text string
  /// stored previously in Firestore's `aiExplanation` field.
  static ReportInsights? fromStored(
    String? raw, {
    ReportInsightsContext? fallbackContext,
  }) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();

    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic> &&
            decoded.containsKey('report_overview')) {
          return ReportInsights.fromJson(decoded);
        }
      } catch (_) {
        // Fall through to legacy plain-text representation.
      }
    }

    return ReportInsights(
      reportOverview:
          'Saved summary from an earlier version of BloodSenz. Refresh Report Insights to view structured pattern analysis.',
      keyObservations: const [],
      understandingResults: const [],
      doctorQuestions: const [],
      reportContext: fallbackContext ??
          const ReportInsightsContext(
            reportDateText: 'See report details',
            isHistoricalReport: false,
            flagVsCalculatedNote:
                'Laboratory-printed flags reflect the lab’s own criteria, whereas BloodSenz status is calculated from printed numeric bounds.',
            disclaimer: ReportInsightsContext.defaultDisclaimer,
          ),
      isLegacyPlainText: true,
      legacyPlainText: trimmed,
    );
  }
}
