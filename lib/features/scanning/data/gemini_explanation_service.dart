import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:http/http.dart' as http;

import '../domain/report_insights.dart';
import '../domain/report_insights_service.dart';
import 'gemini_model_config.dart';
import 'gemini_retry_runner.dart';
import 'lab_result_validator.dart';
import 'report_insights_context_analyzer.dart';

typedef ExplanationModelCaller = Future<String?> Function(
  String modelId,
  List<Content> prompt,
);

/// Generates structured BloodSenz Report Insights from user-confirmed,
/// deterministically validated blood-report data using a primary-first,
/// immediate-secondary-fallback strategy.
class GeminiExplanationService implements ReportInsightsService {
  GeminiExplanationService({
    GeminiModelConfig? config,
    GeminiRetryRunner? retryRunner,
    ReportInsightsContextAnalyzer? contextAnalyzer,
    this.modelCaller,
  })  : _retryRunner = retryRunner ??
            GeminiRetryRunner(config: config ?? const GeminiModelConfig()),
        _contextAnalyzer =
            contextAnalyzer ?? const ReportInsightsContextAnalyzer();

  final GeminiRetryRunner _retryRunner;
  final ReportInsightsContextAnalyzer _contextAnalyzer;
  final ExplanationModelCaller? modelCaller;

  static GenerativeModel _buildModelForRoute(
    AiModelRoute route,
    http.Client httpClient,
  ) {
    final ai = switch (route.backend) {
      AiBackendType.googleAI => FirebaseAI.googleAI(),
      AiBackendType.agentPlatform => FirebaseAI.agentPlatform(),
    };
    return ai.generativeModel(
      model: route.modelId,
      httpClient: httpClient,
      generationConfig: GenerationConfig(
        temperature: 0.2,
        responseMimeType: 'application/json',
        responseSchema: _insightsResponseSchema,
      ),
      systemInstruction: Content.system('''
You are BloodSenz Report Insights, an informational blood-report interpretation assistant.
Your goal is to explain relationships, patterns, and practical context rather than repeating every extracted parameter card.

Strict communication rules:
1. NEVER mention Gemini, Google, LLM, or any AI provider name. Speak strictly as BloodSenz.
2. Focus on multi-parameter patterns, relationships, and clinical context not obvious from individual cards. Do NOT list or repeat every parameter value one by one.
3. Never invent missing values, units, reference ranges, dates, or patient details.
4. Never diagnose diseases, prescribe medication, or recommend changing treatment.
5. Never assume a laboratory reference range applies universally to every individual (context like age, sex, lab method, fasting, or hydration matters).
6. When percentage-based and absolute counts appear together (e.g., Neutrophils % vs Absolute Neutrophil Count), explain clearly why a percentage shift alone differs from an absolute change.
7. Clearly distinguish laboratory-printed flags from BloodSenz's numeric range calculations.
8. If the report is historical, explicitly emphasize that findings reflect the testing date, not necessarily current health status.
9. If data is insufficient or contains missing/uncertain values, state that plainly rather than fabricating patterns.
10. Keep paragraphs short and clear. Provide 2 to 4 specific, pattern-grounded questions in points_to_discuss (never generic filler).
'''),
    );
  }

  static final Schema _insightsResponseSchema = Schema.object(
    description: 'Structured BloodSenz Report Insights output',
    properties: {
      'report_overview': Schema.string(
        description:
            'Concise overview mentioning report type, date, overall findings, and historical status if old, without repeating every parameter value.',
      ),
      'key_observations': Schema.array(
        description:
            'Prioritized observations highlighting multi-parameter patterns and distinguishing isolated vs combined findings.',
        items: Schema.object(
          properties: {
            'title': Schema.string(
              description: 'Short, plain-language observation heading.',
            ),
            'summary': Schema.string(
              description:
                  'Concise 1-3 sentence explanation of the pattern or finding.',
            ),
            'priority': Schema.enumString(
              enumValues: ['high', 'medium', 'low'],
              description: 'Relevance priority based on the report.',
            ),
            'related_parameters': Schema.array(
              description: 'Names of parameters involved in this observation.',
              items: Schema.string(),
            ),
          },
        ),
      ),
      'understanding_results': Schema.array(
        description:
            '2-4 short topics explaining relationships, percentage vs absolute differences, or non-obvious context.',
        items: Schema.object(
          properties: {
            'topic': Schema.string(
              description: 'Clear topic heading.',
            ),
            'explanation': Schema.string(
              description:
                  'Plain-language explanation without repeating raw parameter cards.',
            ),
          },
        ),
      ),
      'points_to_discuss': Schema.array(
        description:
            '2 to 4 specific, non-diagnostic questions grounded in this report for a doctor visit.',
        items: Schema.string(),
      ),
    },
  );

  @override
  Future<ReportInsights> generateInsights(
    ValidatedBloodReport report, {
    void Function()? onFallbackStarted,
  }) async {
    if (report.tests.isEmpty) {
      throw ArgumentError('There are no confirmed report rows to analyze.');
    }
    if (!report.allTestsConfirmed) {
      throw StateError(
        'Please review and confirm all extracted test rows before generating Report Insights.',
      );
    }

    final prep = _contextAnalyzer.analyze(report);

    final payload = {
      'report_type': report.extraction.reportType,
      'laboratory_name': report.extraction.laboratoryName,
      'report_date': report.extraction.reportDate,
      'patient_info': report.extraction.patientInfo?.toJson(),
      'deterministic_context': prep.toPromptContextJson(),
      'confirmed_tests':
          report.tests.map((t) => t.toConfirmedJson()).toList(),
    };

    final prompt = '''
Generate structured BloodSenz Report Insights from this confirmed report data.

Guidance:
- report_overview: 2-3 short sentences summarizing report type, testing date, and high-level takeaway (mention historical status clearly if is_historical_report is true). Do not list every parameter.
- key_observations: Group related parameters into meaningful patterns where present; prioritize notable combinations above isolated minor shifts. If has_sufficient_data_for_patterns is false or all parameters are within range, state that calmly without inventing issues.
- understanding_results: Explain relevant relationships and any percentage vs absolute count differences in plain language without repeating all card numbers.
- points_to_discuss: Provide 2 to 4 specific questions tailored to the confirmed findings and uncertainties in this report.

Confirmed report data (JSON):
${jsonEncode(payload)}
''';

    final result = await _retryRunner.executeWithRoute<String?>(
      (route, cancellation) async {
        final contents = [Content.text(prompt)];
        final caller = modelCaller;
        if (caller != null) {
          return caller(route.modelId, contents);
        }
        final httpClient = cancellation.attachHttpClient();
        final response = await _buildModelForRoute(route, httpClient)
            .generateContent(contents);
        return response.text;
      },
      onFallbackStarted: onFallbackStarted,
    );

    final rawText = result.value?.trim();
    if (rawText == null || rawText.isEmpty) {
      throw StateError(
        'Report Insights returned an empty response. Please try again.',
      );
    }

    final deterministicContext =
        prep.toReportInsightsContext(report.extraction);

    final decoded = _tryDecodeJson(rawText);
    if (decoded != null) {
      final parsed = ReportInsights.fromJson(decoded);
      return ReportInsights(
        reportOverview: _sanitizeProviderText(parsed.reportOverview),
        keyObservations: parsed.keyObservations
            .map(
              (o) => InsightObservation(
                title: _sanitizeProviderText(o.title),
                summary: _sanitizeProviderText(o.summary),
                priority: o.priority,
                relatedParameters: o.relatedParameters,
              ),
            )
            .toList(),
        understandingResults: parsed.understandingResults
            .map(
              (u) => InsightExplanationTopic(
                topic: _sanitizeProviderText(u.topic),
                explanation: _sanitizeProviderText(u.explanation),
              ),
            )
            .toList(),
        doctorQuestions: parsed.doctorQuestions
            .map(_sanitizeProviderText)
            .where((q) => q.isNotEmpty)
            .take(4)
            .toList(),
        reportContext: deterministicContext,
      );
    }

    throw StateError(
      'Report Insights returned an unexpected format. Please try again.',
    );
  }

  /// Backward-compatible wrapper returning the serialized JSON string stored in
  /// Firestore's `aiExplanation` field.
  Future<String> explainConfirmedReport(
    ValidatedBloodReport report, {
    void Function()? onFallbackStarted,
  }) async {
    final insights = await generateInsights(
      report,
      onFallbackStarted: onFallbackStarted,
    );
    return insights.toStorageString();
  }

  static Map<String, dynamic>? _tryDecodeJson(String rawText) {
    try {
      final decoded = jsonDecode(rawText);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Non-JSON response handled by caller.
    }
    return null;
  }

  static String _sanitizeProviderText(String text) {
    return text
        .replaceAll(RegExp(r'\bGoogle Gemini\b', caseSensitive: false), 'BloodSenz')
        .replaceAll(RegExp(r'\bGemini\b', caseSensitive: false), 'BloodSenz')
        .trim();
  }
}
