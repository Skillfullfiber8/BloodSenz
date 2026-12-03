import 'dart:convert';

import 'package:bloodsenz/core/theme/app_theme.dart';
import 'package:bloodsenz/features/scanning/data/gemini_explanation_service.dart';
import 'package:bloodsenz/features/scanning/data/gemini_retry_runner.dart';
import 'package:bloodsenz/features/scanning/data/lab_result_validator.dart';
import 'package:bloodsenz/features/scanning/data/report_insights_context_analyzer.dart';
import 'package:bloodsenz/features/scanning/domain/blood_report_extraction.dart';
import 'package:bloodsenz/features/scanning/domain/report_insights.dart';
import 'package:bloodsenz/features/scanning/domain/report_record.dart';
import 'package:bloodsenz/features/scanning/presentation/report_details_screen.dart';
import 'package:bloodsenz/features/scanning/presentation/widgets/report_insights_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const validator = LabResultValidator();
  final fixedClock = DateTime(2026, 11, 28);
  final analyzer = ReportInsightsContextAnalyzer(clock: () => fixedClock);

  ValidatedBloodReport confirmAll(BloodReportExtraction extraction) {
    final validated = validator.validate(extraction);
    return ValidatedBloodReport(
      extraction: extraction,
      tests: validated.tests
          .map((t) => t.copyWith(isConfirmedByUser: true))
          .toList(),
    );
  }

  String structuredResponseJson({
    required String overview,
    required List<Map<String, dynamic>> observations,
    required List<Map<String, dynamic>> understanding,
    required List<String> questions,
  }) {
    return jsonEncode({
      'report_overview': overview,
      'key_observations': observations,
      'understanding_results': understanding,
      'points_to_discuss': questions,
    });
  }

  group('ReportInsightsContextAnalyzer', () {
    test('handles all parameters within reference ranges', () {
      const extraction = BloodReportExtraction(
        reportType: 'Complete Blood Count',
        laboratoryName: 'Apex Lab',
        reportDate: '2026-11-25',
        tests: [
          ExtractedLabTest(
            testName: 'Hemoglobin',
            value: 14.2,
            unit: 'g/dL',
            referenceRange: ReferenceRange(low: 12.0, high: 16.0),
            reportedFlag: 'Normal',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'Platelet Count',
            value: 250,
            unit: '10^3/uL',
            referenceRange: ReferenceRange(low: 150, high: 450),
            reportedFlag: 'Normal',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );

      final prep = analyzer.analyze(confirmAll(extraction));
      expect(prep.isHistoricalReport, isFalse);
      expect(prep.hasSufficientData, isTrue);
      expect(prep.withinRangeCount, 2);
      expect(prep.outOfRangeCount, 0);
      expect(prep.uncertainties, isEmpty);
    });

    test('detects percentage vs absolute count differences', () {
      const extraction = BloodReportExtraction(
        reportType: 'CBC Differential',
        reportDate: '2026-11-20',
        tests: [
          ExtractedLabTest(
            testName: 'Neutrophils %',
            value: 76,
            unit: '%',
            referenceRange: ReferenceRange(low: 40, high: 70),
            reportedFlag: 'High',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'Absolute Neutrophil Count',
            value: 4.5,
            unit: '10^3/uL',
            referenceRange: ReferenceRange(low: 1.8, high: 7.7),
            reportedFlag: 'Normal',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );

      final prep = analyzer.analyze(confirmAll(extraction));
      expect(prep.percentageAbsolutePairs, hasLength(1));
      expect(prep.percentageAbsolutePairs.first, contains('Neutrophils'));
      expect(prep.percentageAbsolutePairs.first, contains('Above printed range'));
      expect(prep.percentageAbsolutePairs.first, contains('Within printed range'));
    });

    test('flags historical reports older than 30 days', () {
      const extraction = BloodReportExtraction(
        reportType: 'Lipid Panel',
        reportDate: '2025-05-10',
        tests: [
          ExtractedLabTest(
            testName: 'LDL Cholesterol',
            value: 130,
            unit: 'mg/dL',
            referenceRange: ReferenceRange(high: 100),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'HDL Cholesterol',
            value: 52,
            unit: 'mg/dL',
            referenceRange: ReferenceRange(low: 40),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );

      final prep = analyzer.analyze(confirmAll(extraction));
      expect(prep.isHistoricalReport, isTrue);
      expect(prep.historicalNotice, contains('2025-05-10'));
      expect(prep.historicalNotice, contains('over 1 year old'));
    });

    test('records missing/uncertain data and insufficient information', () {
      const extraction = BloodReportExtraction(
        tests: [
          ExtractedLabTest(
            testName: 'Ferritin',
            value: null,
            unit: null,
            referenceRange: null,
            confidence: ExtractionConfidence.low,
            needsVerification: true,
          ),
        ],
      );

      final prep = analyzer.analyze(confirmAll(extraction));
      expect(prep.hasSufficientData, isFalse);
      expect(prep.usableParameterCount, 0);
      expect(
        prep.uncertainties.any((u) => u.contains('Report testing date')),
        isTrue,
      );
      expect(
        prep.uncertainties.any((u) => u.contains('did not assume a universal range')),
        isTrue,
      );
    });
  });

  group('GeminiExplanationService (Report Insights)', () {
    test('generates structured ReportInsights for related abnormal patterns and strips provider names',
        () async {
      String? capturedPrompt;
      final service = GeminiExplanationService(
        retryRunner: GeminiRetryRunner(),
        contextAnalyzer: analyzer,
        modelCaller: (_, contents) async {
          capturedPrompt = contents.first.parts.whereType<dynamic>().first.text as String?;
          return structuredResponseJson(
            overview:
                'This Complete Blood Count from Nov 2026 shows mild red blood cell index shifts interpreted by Gemini.',
            observations: [
              {
                'title': 'Combined red blood cell pattern',
                'summary':
                    'Hemoglobin and MCV are both below the printed bounds, which are often reviewed together when evaluating oxygen-carrying red blood cells.',
                'priority': 'high',
                'related_parameters': ['Hemoglobin', 'MCV'],
              },
            ],
            understanding: [
              {
                'topic': 'Why red blood cell indices are viewed together',
                'explanation':
                    'MCV reflects average red blood cell size alongside total hemoglobin concentration.',
              },
            ],
            questions: [
              'Could these red blood cell values warrant follow-up iron or nutrition testing?',
              'How do these results compare with my previous baseline?',
            ],
          );
        },
      );

      const extraction = BloodReportExtraction(
        reportType: 'Complete Blood Count',
        laboratoryName: 'Central Lab',
        reportDate: '2026-11-22',
        tests: [
          ExtractedLabTest(
            testName: 'Hemoglobin',
            value: 10.8,
            unit: 'g/dL',
            referenceRange: ReferenceRange(low: 12.0, high: 16.0),
            reportedFlag: 'Low',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'MCV',
            value: 74,
            unit: 'fL',
            referenceRange: ReferenceRange(low: 80, high: 100),
            reportedFlag: 'Low',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );

      final insights = await service.generateInsights(confirmAll(extraction));
      expect(capturedPrompt, contains('Complete Blood Count'));
      expect(insights.reportOverview, isNot(contains('Gemini')));
      expect(insights.reportOverview, contains('BloodSenz'));
      expect(insights.keyObservations, hasLength(1));
      expect(insights.keyObservations.first.priority, InsightPriority.high);
      expect(insights.doctorQuestions, hasLength(2));
    });

    test('blocks unconfirmed reports from generating Report Insights', () async {
      final service = GeminiExplanationService(
        retryRunner: GeminiRetryRunner(),
        modelCaller: (_, _) async => '{}',
      );

      const extraction = BloodReportExtraction(
        tests: [
          ExtractedLabTest(
            testName: 'Hemoglobin',
            value: 13.5,
            unit: 'g/dL',
            referenceRange: ReferenceRange(low: 12.0, high: 16.0),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );

      final unconfirmed = validator.validate(extraction);
      expect(unconfirmed.allTestsConfirmed, isFalse);

      await expectLater(
        () => service.generateInsights(unconfirmed),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('ReportInsights storage & UI', () {
    test('remains backward compatible with legacy plain-text saved reports', () {
      const legacyText = 'Hemoglobin is within the printed laboratory range.';
      final parsed = ReportInsights.fromStored(legacyText);
      expect(parsed, isNotNull);
      expect(parsed!.isLegacyPlainText, isTrue);
      expect(parsed.legacyPlainText, legacyText);
    });

    testWidgets(
      'ReportDetailsScreen renders structured Report Insights without exposing provider names and blocks unconfirmed reports',
      (WidgetTester tester) async {
        final insights = ReportInsights(
          reportOverview:
              'This Lipid Panel from May 2025 is a historical snapshot showing elevated LDL alongside normal HDL.',
          keyObservations: const [
            InsightObservation(
              title: 'Cholesterol balance pattern',
              summary:
                  'LDL stands above the printed threshold while HDL remains within range.',
              priority: InsightPriority.high,
              relatedParameters: ['LDL Cholesterol', 'HDL Cholesterol'],
            ),
          ],
          understandingResults: const [
            InsightExplanationTopic(
              topic: 'Reading LDL alongside HDL',
              explanation:
                  'Clinicians evaluate cholesterol fractions together with personal cardiovascular risk factors rather than one number alone.',
            ),
          ],
          doctorQuestions: const [
            'Given this report is from May 2025, should we repeat a fasting lipid panel?',
            'What target range applies to my personal health profile?',
          ],
          reportContext: const ReportInsightsContext(
            reportDateText: '2025-05-10',
            laboratoryName: 'City Diagnostics',
            isHistoricalReport: true,
            historicalNotice:
                'Historical report (over 1 year old): results reflect measurements on 2025-05-10.',
            uncertainties: [],
            flagVsCalculatedNote:
                'Laboratory-printed flags reflect lab criteria; BloodSenz calculates status from printed numeric bounds.',
            disclaimer: ReportInsightsContext.defaultDisclaimer,
          ),
        );

        final savedRecord = ReportRecord(
          id: 'hist-1',
          ownerUid: 'uid-1',
          originalFileName: 'lipid_2025.jpg',
          localFileName: 'lipid_2025.jpg',
          contentType: 'image/jpeg',
          sizeBytes: 50000,
          status: 'explained',
          reportType: 'Lipid Panel',
          laboratoryName: 'City Diagnostics',
          reportDate: '2025-05-10',
          extractedTests: const [
            ExtractedLabTest(
              testName: 'LDL Cholesterol',
              value: 145,
              unit: 'mg/dL',
              referenceRange: ReferenceRange(high: 100),
              reportedFlag: 'High',
              confidence: ExtractionConfidence.high,
              needsVerification: false,
            ),
          ],
          confirmedTests: const [
            {
              'test_name': 'LDL Cholesterol',
              'value': 145,
              'unit': 'mg/dL',
              'reference_range': {'high': 100},
              'reported_flag': 'High',
              'confidence': 'high',
              'needs_verification': false,
              'confirmed_by_user': true,
            },
          ],
          aiExplanation: insights.toStorageString(),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: ReportDetailsScreen(
              record: savedRecord,
              skipFirestoreSync: true,
              imagePreviewBuilder: (_) => const Text('Preview stub'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ReportInsightsView), findsOneWidget);
        expect(find.text('Historical Report'), findsOneWidget);
        expect(find.text('Report Overview'), findsOneWidget);
        expect(find.text('Key Observations'), findsOneWidget);
        expect(find.text('Cholesterol balance pattern'), findsOneWidget);
        expect(find.textContaining('Gemini'), findsNothing);
        expect(find.textContaining('Google Gemini'), findsNothing);

        // Also verify unconfirmed reports lock Report Insights and show warning.
        final unconfirmedRecord = ReportRecord(
          id: 'unconf-1',
          ownerUid: 'uid-1',
          originalFileName: 'cbc.jpg',
          localFileName: 'cbc.jpg',
          contentType: 'image/jpeg',
          sizeBytes: 40000,
          status: 'extracted',
          reportType: 'Complete Blood Count',
          extractedTests: const [
            ExtractedLabTest(
              testName: 'Hemoglobin',
              value: 13.0,
              unit: 'g/dL',
              confidence: ExtractionConfidence.medium,
              needsVerification: true,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: ReportDetailsScreen(
              key: const Key('unconfirmed-details'),
              record: unconfirmedRecord,
              skipFirestoreSync: true,
              imagePreviewBuilder: (_) => const Text('Preview stub'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Needs verification'), findsOneWidget);
        expect(
          find.text('Confirm all rows to unlock Report Insights'),
          findsOneWidget,
        );
      },
    );
  });
}
