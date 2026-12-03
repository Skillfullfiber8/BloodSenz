import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:http/http.dart' as http;

import '../domain/blood_report_extraction.dart';
import 'gemini_model_config.dart';
import 'gemini_retry_runner.dart';
import 'image_report_validator.dart';

/// Thrown when report extraction fails or returns unusable output.
class VisionExtractionException implements Exception {
  const VisionExtractionException(
    this.message, {
    this.isTransient = false,
    this.errorCategory,
  });

  final String message;
  final bool isTransient;
  final AiErrorCategory? errorCategory;

  @override
  String toString() => message;
}

/// Outcome of a vision extraction request including retry/fallback telemetry.
class VisionExtractionOutcome {
  const VisionExtractionOutcome({
    required this.extraction,
    required this.modelIdUsed,
    required this.attemptsMade,
    required this.usedFallbackModel,
    this.attemptLogs = const [],
  });

  final BloodReportExtraction extraction;
  final String modelIdUsed;
  final int attemptsMade;
  final bool usedFallbackModel;
  final List<AiAttemptLog> attemptLogs;
}

typedef VisionModelCaller = Future<String?> Function(
  String modelId,
  List<Content> prompt,
);

/// Extracts structured blood-report JSON directly from image bytes using
/// a primary-first, immediate-secondary-fallback execution strategy.
class GeminiVisionExtractionService {
  GeminiVisionExtractionService({
    GeminiModelConfig? config,
    GeminiRetryRunner? retryRunner,
    this.modelCaller,
  }) : _retryRunner = retryRunner ??
            GeminiRetryRunner(config: config ?? const GeminiModelConfig());

  final GeminiRetryRunner _retryRunner;
  final VisionModelCaller? modelCaller;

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
        temperature: 0.1,
        responseMimeType: 'application/json',
        responseSchema: _extractionResponseSchema,
      ),
      systemInstruction: Content.system('''
You are a cautious medical-document data extraction engine.
Read the supplied blood test report image directly and extract structured JSON.

Strict accuracy rules:
1. Extract only values, units, reference ranges, and flags clearly visible on the image.
2. NEVER invent, guess, or assume missing values, units, or reference ranges. Use null when absent or unreadable.
3. Do not confuse test names, measured results, reference ranges, flags, or specimen codes.
4. Preserve original units and original test labels verbatim.
5. For non-numeric results (for example "Negative", "Reactive", "Trace"), set value to null and put the printed text in value_text.
6. Set needs_verification to true and confidence to "low" or "medium" whenever blur, glare, handwriting, cropping, multi-column alignment, or ambiguity could affect accuracy.
7. Privacy: do not extract full patient names, addresses, phone numbers, or ID numbers. Under patient_info, capture only age and sex if printed.
'''),
    );
  }

  static final Schema _extractionResponseSchema = Schema.object(
    description: 'Structured blood laboratory report extraction',
    optionalProperties: [
      'report_type',
      'laboratory_name',
      'report_date',
      'patient_info',
    ],
    properties: {
      'report_type': Schema.string(
        description:
            'Report category if printed (e.g., Complete Blood Count), else null.',
        nullable: true,
      ),
      'laboratory_name': Schema.string(
        description: 'Laboratory or diagnostic center name if readable, else null.',
        nullable: true,
      ),
      'report_date': Schema.string(
        description: 'Report or sample date as printed if readable, else null.',
        nullable: true,
      ),
      'patient_info': Schema.object(
        description: 'Minimal non-identifying demographics if printed.',
        nullable: true,
        optionalProperties: ['age', 'sex'],
        properties: {
          'age': Schema.string(
            description: 'Printed patient age if visible, else null.',
            nullable: true,
          ),
          'sex': Schema.string(
            description: 'Printed patient sex/gender if visible, else null.',
            nullable: true,
          ),
        },
      ),
      'tests': Schema.array(
        description: 'Ordered list of extracted blood test parameters.',
        items: Schema.object(
          optionalProperties: [
            'value',
            'value_text',
            'unit',
            'reference_range',
            'reported_flag',
            'source_text',
          ],
          properties: {
            'test_name': Schema.string(
              description: 'Exact test/analyte label from the report.',
            ),
            'value': Schema.number(
              description: 'Numeric measured result if present, else null.',
              nullable: true,
            ),
            'value_text': Schema.string(
              description:
                  'Non-numeric measured result if applicable, else null.',
              nullable: true,
            ),
            'unit': Schema.string(
              description:
                  'Original measurement unit exactly as printed, else null.',
              nullable: true,
            ),
            'reference_range': Schema.object(
              description:
                  'Printed laboratory reference interval, or null if absent.',
              nullable: true,
              optionalProperties: ['low', 'high', 'raw_text'],
              properties: {
                'low': Schema.number(
                  description:
                      'Lower numeric reference limit if given, else null.',
                  nullable: true,
                ),
                'high': Schema.number(
                  description:
                      'Upper numeric reference limit if given, else null.',
                  nullable: true,
                ),
                'raw_text': Schema.string(
                  description:
                      'Original printed range string (e.g. "12.0 - 16.0" or "< 200").',
                  nullable: true,
                ),
              },
            ),
            'reported_flag': Schema.string(
              description:
                  'Printed abnormality flag (e.g., High, Low, Normal, H, L), else null.',
              nullable: true,
            ),
            'source_text': Schema.string(
              description:
                  'Verbatim source row text from the image for verification.',
              nullable: true,
            ),
            'confidence': Schema.enumString(
              enumValues: ['high', 'medium', 'low'],
              description: 'Extraction certainty based on visual clarity.',
            ),
            'needs_verification': Schema.boolean(
              description:
                  'True if any field is uncertain, partially obscured, or missing.',
            ),
          },
        ),
      ),
    },
  );

  Future<BloodReportExtraction> extractFromImage(
    ValidatedImageReport image, {
    void Function()? onFallbackStarted,
  }) async {
    final outcome = await extractReport(
      image,
      onFallbackStarted: onFallbackStarted,
    );
    return outcome.extraction;
  }

  Future<VisionExtractionOutcome> extractReport(
    ValidatedImageReport image, {
    void Function()? onFallbackStarted,
  }) async {
    final prompt = TextPart(
      'Extract all blood test parameters and report metadata from this image. '
      'Return strictly valid JSON matching the schema. '
      'If a field is missing or unreadable, return null instead of guessing.',
    );
    final imagePart = InlineDataPart(image.mimeType, image.bytes);
    final contents = [
      Content.multi([prompt, imagePart]),
    ];

    try {
      final result = await _retryRunner.executeWithRoute<String?>(
        (route, cancellation) async {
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
        throw const VisionExtractionException(
          'Blood extraction returned an empty response. Your image is saved — please retry analysis.',
          isTransient: true,
        );
      }

      final decoded = jsonDecode(rawText);
      if (decoded is! Map<String, dynamic>) {
        throw const VisionExtractionException(
          'Blood extraction returned an unexpected format.',
        );
      }

      final extraction = BloodReportExtraction.fromJson(
        decoded,
        modelId: result.modelIdUsed,
      );
      return VisionExtractionOutcome(
        extraction: extraction,
        modelIdUsed: result.modelIdUsed,
        attemptsMade: result.attemptsMade,
        usedFallbackModel: result.usedFallbackModel,
        attemptLogs: result.attemptLogs,
      );
    } on VisionExtractionException {
      rethrow;
    } on FormatException {
      throw const VisionExtractionException(
        'Report extraction returned malformed data. Your image is still available — tap Retry Analysis or try a clearer photo.',
      );
    } catch (e) {
      final category = GeminiRetryRunner.classifyError(e);
      if (category.isTransientRetryable) {
        throw VisionExtractionException(
          'BloodSenz report analysis is temporarily unavailable right now. Your image is preserved — tap Retry Analysis in a moment.',
          isTransient: true,
          errorCategory: category,
        );
      }
      if (category == AiErrorCategory.quotaExceeded) {
        throw VisionExtractionException(
          'Report analysis capacity limit reached. Your image is preserved — please try again later.',
          errorCategory: category,
        );
      }
      throw VisionExtractionException(
        'Report analysis could not be completed (${category.name}). Check your internet connection and account setup, then retry.',
        errorCategory: category,
      );
    }
  }
}
