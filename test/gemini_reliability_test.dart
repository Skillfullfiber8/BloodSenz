import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bloodsenz/core/widgets/loading_indicator.dart';
import 'package:bloodsenz/features/scanning/data/gemini_explanation_service.dart';
import 'package:bloodsenz/features/scanning/data/gemini_model_config.dart';
import 'package:bloodsenz/features/scanning/data/gemini_retry_runner.dart';
import 'package:bloodsenz/features/scanning/data/gemini_vision_extraction_service.dart';
import 'package:bloodsenz/features/scanning/data/image_report_validator.dart';
import 'package:bloodsenz/features/scanning/data/lab_result_validator.dart';
import 'package:bloodsenz/features/scanning/data/local_report_storage_service.dart';
import 'package:bloodsenz/features/scanning/data/report_firestore_service.dart';
import 'package:bloodsenz/features/scanning/domain/blood_report_extraction.dart';
import 'package:bloodsenz/features/scanning/domain/report_record.dart';
import 'package:bloodsenz/features/scanning/presentation/report_home_screen.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final validJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
  final validatedImage = const ImageReportValidator().validateBytes(
    bytes: validJpeg,
    fileName: 'cbc_report.jpg',
  );

  String validExtractionJson({bool includeMissing = false}) => jsonEncode({
        'report_type': 'Complete Blood Count',
        'laboratory_name': 'Central Diagnostics',
        'report_date': '2026-11-20',
        'patient_info': {'age': '34', 'sex': 'Female'},
        'tests': [
          {
            'test_name': 'Hemoglobin',
            'value': 13.5,
            'value_text': null,
            'unit': 'g/dL',
            'reference_range': {
              'low': 12.0,
              'high': 16.0,
              'raw_text': '12.0 - 16.0',
            },
            'reported_flag': 'Normal',
            'source_text': 'Hemoglobin 13.5 g/dL 12.0 - 16.0 Normal',
            'confidence': 'high',
            'needs_verification': false,
          },
          if (includeMissing)
            {
              'test_name': 'Ferritin',
              'value': null,
              'value_text': null,
              'unit': null,
              'reference_range': null,
              'reported_flag': null,
              'source_text': 'Ferritin [blurred]',
              'confidence': 'low',
              'needs_verification': true,
            },
        ],
      });

  group('GeminiRetryRunner (primary-first, immediate secondary fallback)', () {
    test('primary success never invokes secondary and logs 1 attempt', () async {
      final logs = <AiAttemptLog>[];
      final modelsCalled = <String>[];
      var fallbackStartedCalls = 0;

      final runner = GeminiRetryRunner(
        config: const GeminiModelConfig(),
        onAttemptLogged: logs.add,
      );

      final result = await runner.execute<String>(
        (modelId) async {
          modelsCalled.add(modelId);
          return 'ok:$modelId';
        },
        onFallbackStarted: () => fallbackStartedCalls++,
      );

      expect(result.value, 'ok:gemini-3.8-flash');
      expect(result.attemptsMade, 1);
      expect(result.usedFallbackModel, isFalse);
      expect(modelsCalled, ['gemini-3.8-flash']);
      expect(fallbackStartedCalls, 0);
      expect(logs, hasLength(1));
      expect(logs.single.succeeded, isTrue);
      expect(logs.single.fallbackActivated, isFalse);
      expect(logs.single.errorCategory, isNull);
    });

    test('primary transient failure immediately calls secondary once and succeeds',
        () async {
      final logs = <AiAttemptLog>[];
      final modelsCalled = <String>[];
      var fallbackStartedCalls = 0;

      final runner = GeminiRetryRunner(
        config: const GeminiModelConfig(),
        onAttemptLogged: logs.add,
      );

      final result = await runner.execute<String>(
        (modelId) async {
          modelsCalled.add(modelId);
          if (modelId == 'gemini-3.8-flash') {
            throw FirebaseAIException('Server Error [503]: UNAVAILABLE');
          }
          return 'secondary-ok';
        },
        onFallbackStarted: () => fallbackStartedCalls++,
      );

      expect(result.value, 'secondary-ok');
      expect(result.modelIdUsed, 'gemini-4-hydrogen');
      expect(result.attemptsMade, 2);
      expect(result.usedFallbackModel, isTrue);
      expect(modelsCalled, ['gemini-3.8-flash', 'gemini-4-hydrogen']);
      expect(fallbackStartedCalls, 1);
      expect(logs, hasLength(2));
      expect(logs[0].succeeded, isFalse);
      expect(logs[0].errorCategory, AiErrorCategory.serverError);
      expect(logs[0].fallbackActivated, isFalse);
      expect(logs[1].succeeded, isTrue);
      expect(logs[1].fallbackActivated, isTrue);
    });

    test('primary timeout cancels primary request and calls secondary immediately',
        () async {
      final logs = <AiAttemptLog>[];
      AiRequestCancellation? primaryCancellation;
      final modelsCalled = <String>[];

      final runner = GeminiRetryRunner(
        config: const GeminiModelConfig(
          requestTimeout: Duration(milliseconds: 25),
        ),
        onAttemptLogged: logs.add,
      );

      final result = await runner.executeWithRoute<String>(
        (route, cancellation) async {
          modelsCalled.add(route.modelId);
          if (route.modelId == 'gemini-3.8-flash') {
            primaryCancellation = cancellation;
            await Future<void>.delayed(const Duration(milliseconds: 120));
            return 'too-late';
          }
          return 'fallback-after-timeout';
        },
      );

      expect(result.value, 'fallback-after-timeout');
      expect(result.usedFallbackModel, isTrue);
      expect(primaryCancellation?.isCancelled, isTrue);
      expect(modelsCalled, ['gemini-3.8-flash', 'gemini-4-hydrogen']);
      expect(logs[0].errorCategory, AiErrorCategory.timeout);
      expect(logs[1].succeeded, isTrue);
    });

    test('permanent failures do not invoke secondary fallback', () async {
      final permanentErrors = <Object>[
        InvalidApiKey('API_KEY_INVALID'),
        ServiceApiNotEnabled('projects/demo'),
        UnsupportedUserLocation(),
        FirebaseAIException('Invalid argument [400]: bad request'),
        FirebaseAIException('Permission denied [403]'),
        FirebaseAIException('Model not found [404]: unsupported'),
      ];

      for (final err in permanentErrors) {
        var calls = 0;
        final runner = GeminiRetryRunner(config: const GeminiModelConfig());
        await expectLater(
          () => runner.execute<String>((_) async {
            calls++;
            throw err;
          }),
          throwsA(anything),
        );
        expect(calls, 1, reason: 'Expected no fallback for $err');
      }
    });

    test('quota errors skip shared-quota secondary but use independent secondary route',
        () async {
      // Shared quota (default Google AI route): skip secondary.
      var sharedCalls = 0;
      final sharedRunner = GeminiRetryRunner(config: const GeminiModelConfig());
      await expectLater(
        () => sharedRunner.execute<String>((_) async {
          sharedCalls++;
          throw QuotaExceeded('Quota exceeded');
        }),
        throwsA(isA<QuotaExceeded>()),
      );
      expect(sharedCalls, 1);

      // Independent quota secondary route: attempt secondary once.
      var independentCalls = 0;
      final independentRunner = GeminiRetryRunner(
        config: const GeminiModelConfig(
          secondaryRouteOverride: AiModelRoute(
            modelId: 'gemini-4-hydrogen',
            backend: AiBackendType.agentPlatform,
            sharesQuotaWithPrimary: false,
          ),
        ),
      );
      final res = await independentRunner.execute<String>((modelId) async {
        independentCalls++;
        if (independentCalls == 1) {
          throw QuotaExceeded('Primary quota exceeded');
        }
        return 'independent-ok:$modelId';
      });
      expect(independentCalls, 2);
      expect(res.value, 'independent-ok:gemini-4-hydrogen');
      expect(res.usedFallbackModel, isTrue);
    });
  });

  group('GeminiVisionExtractionService', () {
    test('succeeds on secondary after primary HTTP 500 and preserves structured fields',
        () async {
      var calls = 0;
      final service = GeminiVisionExtractionService(
        modelCaller: (modelId, _) async {
          calls++;
          if (modelId == 'gemini-3.8-flash') {
            throw FirebaseAIException('Server Error [500]: INTERNAL');
          }
          return validExtractionJson(includeMissing: true);
        },
      );

      final outcome = await service.extractReport(validatedImage);

      expect(calls, 2);
      expect(outcome.attemptsMade, 2);
      expect(outcome.usedFallbackModel, isTrue);
      expect(outcome.modelIdUsed, 'gemini-4-hydrogen');
      expect(outcome.extraction.reportType, 'Complete Blood Count');
      expect(outcome.extraction.tests, hasLength(2));
      expect(outcome.extraction.tests[0].value, 13.5);
      expect(outcome.extraction.tests[1].value, isNull);
      expect(outcome.extraction.tests[1].unit, isNull);
      expect(outcome.extraction.tests[1].referenceRange, isNull);
      expect(outcome.extraction.tests[1].needsVerification, isTrue);
    });

    test('throws clear VisionExtractionException on malformed secondary JSON',
        () async {
      final service = GeminiVisionExtractionService(
        modelCaller: (modelId, _) async {
          if (modelId == 'gemini-3.8-flash') {
            throw const SocketException('Temporary drop');
          }
          return '{not valid json';
        },
      );

      await expectLater(
        () => service.extractReport(validatedImage),
        throwsA(
          isA<VisionExtractionException>().having(
            (e) => e.message,
            'message',
            contains('malformed data'),
          ),
        ),
      );
    });

    test('throws clear application error without provider names when both routes fail',
        () async {
      var calls = 0;
      final service = GeminiVisionExtractionService(
        modelCaller: (_, _) async {
          calls++;
          throw FirebaseAIException('Server Error [502]: Bad Gateway');
        },
      );

      await expectLater(
        () => service.extractReport(validatedImage),
        throwsA(
          isA<VisionExtractionException>()
              .having((e) => e.isTransient, 'isTransient', isTrue)
              .having(
                (e) => e.message,
                'message',
                isNot(contains('Gemini')),
              ),
        ),
      );
      expect(calls, 2);
    });
  });

  group('LabResultValidator & GeminiExplanationService', () {
    const validator = LabResultValidator();

    test('flags missing values/ranges, flag conflicts, duplicates, and never auto-confirms',
        () {
      const extraction = BloodReportExtraction(
        tests: [
          ExtractedLabTest(
            testName: 'Hb',
            value: 14.0,
            unit: 'g/dL',
            referenceRange: ReferenceRange(low: 12.0, high: 16.0),
            reportedFlag: 'High',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'Hemoglobin',
            value: null,
            unit: null,
            referenceRange: null,
            confidence: ExtractionConfidence.medium,
            needsVerification: true,
          ),
        ],
      );

      final validated = validator.validate(extraction);
      expect(validated.allTestsConfirmed, isFalse);
      expect(validated.hasAnyVerificationRequired, isTrue);

      final first = validated.tests[0];
      expect(first.normalizedTestName, 'Hemoglobin');
      expect(first.extracted.testName, 'Hb');
      expect(first.calculatedStatus, CalculatedRangeStatus.withinPrintedRange);
      expect(first.extracted.reportedFlag, 'High');
      expect(
        first.validationWarnings.any((w) => w.contains('conflicts')),
        isTrue,
      );
      expect(
        first.validationWarnings.any((w) => w.contains('Duplicate')),
        isTrue,
      );
      expect(first.isConfirmedByUser, isFalse);

      final second = validated.tests[1];
      expect(second.calculatedStatus, CalculatedRangeStatus.noPrintedRange);
      expect(second.requiresManualVerification, isTrue);
    });

    test('explanation service rejects unconfirmed report and succeeds when confirmed',
        () async {
      const extraction = BloodReportExtraction(
        tests: [
          ExtractedLabTest(
            testName: 'Hemoglobin',
            value: 13.5,
            unit: 'g/dL',
            referenceRange: ReferenceRange(low: 12.0, high: 16.0),
            reportedFlag: 'Normal',
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );
      final unconfirmed = validator.validate(extraction);

      final explanationService = GeminiExplanationService(
        modelCaller: (_, _) async => jsonEncode({
          'report_overview':
              'Complete Blood Count summary from confirmed parameters.',
          'key_observations': [
            {
              'title': 'Values within printed bounds',
              'summary':
                  'Confirmed parameters fall within the supplied laboratory intervals.',
              'priority': 'low',
              'related_parameters': ['Hemoglobin'],
            },
          ],
          'understanding_results': [
            {
              'topic': 'Context on reference ranges',
              'explanation':
                  'Laboratory intervals vary by testing method and individual factors.',
            },
          ],
          'points_to_discuss': [
            'Do these baseline values align with my overall health history?',
          ],
        }),
      );

      await expectLater(
        () => explanationService.explainConfirmedReport(unconfirmed),
        throwsA(isA<StateError>()),
      );

      final confirmed = ValidatedBloodReport(
        extraction: unconfirmed.extraction,
        tests: unconfirmed.tests
            .map((t) => t.copyWith(isConfirmedByUser: true))
            .toList(),
      );
      final text = await explanationService.explainConfirmedReport(confirmed);
      expect(text, contains('Complete Blood Count summary'));
    });
  });

  group('ReportHomeScreen fallback UX, image preservation & no duplicate writes', () {
    testWidgets(
      'shows fallback loading status, preserves image on failure, avoids duplicate saves, and retries cleanly',
      (WidgetTester tester) async {
        var pickerCalls = 0;
        var visionCalls = 0;
        final storageFake = _CountingLocalStorage();
        final firestoreFake = _CountingFirestoreService();
        final pendingSecondary = Completer<String?>();

        final visionService = GeminiVisionExtractionService(
          modelCaller: (modelId, _) async {
            visionCalls++;
            // Run 1: both primary and secondary fail with 500.
            if (visionCalls <= 2) {
              throw FirebaseAIException('Server Error [500]: INTERNAL');
            }
            // Run 2 (manual retry): primary fails -> secondary waits so we can
            // assert the neutral fallback loading message!
            if (modelId == 'gemini-3.8-flash') {
              throw FirebaseAIException('Server Error [503]: UNAVAILABLE');
            }
            return pendingSecondary.future;
          },
        );

        final explanationService = GeminiExplanationService(
          modelCaller: (_, _) async => '{}',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ReportHomeScreen(
              visionExtractor: visionService,
              explanationService: explanationService,
              validator: _InMemoryImageValidator(validatedImage),
              localStorage: storageFake,
              firestoreService: firestoreFake,
              imagePathPicker: (_) async {
                pickerCalls++;
                return '/virtual/sample_report.jpg';
              },
              imagePreviewBuilder: (report) => SizedBox(
                key: const Key('preserved-report-preview'),
                height: 120,
                child: Text('Preview: ${report.localFileName}'),
              ),
              currentUidOverride: 'test-uid',
              userEmailOverride: 'tester@example.com',
            ),
          ),
        );

        await tester.tap(find.text('Choose JPG/PNG'));
        await tester.pumpAndSettle();

        expect(find.text('Analyze blood report image?'), findsOneWidget);
        await tester.tap(find.text('Agree & Analyze'));
        await tester.pumpAndSettle();

        // Both routes failed: image preserved, Retry Analysis shown, saved locally only once.
        await tester.scrollUntilVisible(
          find.text('Retry Analysis'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Retry Analysis'), findsOneWidget);
        expect(find.textContaining('Gemini'), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const Key('preserved-report-preview')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('preserved-report-preview')), findsOneWidget);
        expect(pickerCalls, 1);
        expect(storageFake.saveCalls, 1);
        expect(visionCalls, 2);
        expect(firestoreFake.createCalls, 0);

        // Tap Retry Analysis: primary fails -> secondary activates -> neutral message shown!
        await tester.scrollUntilVisible(
          find.text('Retry Analysis'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Retry Analysis'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Retry Analysis'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(LoadingIndicator), findsOneWidget);
        expect(
          find.text('Trying an alternative analysis route...'),
          findsOneWidget,
        );
        expect(storageFake.saveCalls, 1);
        expect(pickerCalls, 1);

        // Complete secondary attempt and verify extraction & confirmation gate.
        pendingSecondary.complete(validExtractionJson());
        await tester.pumpAndSettle();

        expect(visionCalls, 4);
        expect(storageFake.saveCalls, 1);
        expect(pickerCalls, 1);
        await tester.scrollUntilVisible(
          find.text('Hemoglobin'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Hemoglobin'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Confirm all rows above to enable Report Insights'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('Confirm all rows above to enable Report Insights'),
          findsOneWidget,
        );
      },
    );
  });
}

class _InMemoryImageValidator extends ImageReportValidator {
  const _InMemoryImageValidator(this.result);

  final ValidatedImageReport result;

  @override
  Future<ValidatedImageReport> validateFilePath(String filePath) async => result;
}

class _CountingLocalStorage extends LocalReportStorageService {
  int saveCalls = 0;

  @override
  Future<StoredLocalReport> saveOriginalImage({
    required String uid,
    required ValidatedImageReport image,
    String? temporarySourcePath,
  }) async {
    saveCalls++;
    return StoredLocalReport(
      reportId: 'report-$saveCalls',
      filePath: '/virtual/$uid/report-$saveCalls/${image.fileName}',
      relativePath: 'bloodsenz_reports/$uid/report-$saveCalls/${image.fileName}',
      localFileName: image.fileName,
      originalFileName: image.fileName,
      mimeType: image.mimeType,
      sizeBytes: image.sizeBytes,
    );
  }
}

class _CountingFirestoreService extends ReportFirestoreService {
  int createCalls = 0;

  @override
  Stream<List<ReportRecord>> watchReports() =>
      Stream.value(const <ReportRecord>[]);

  @override
  Future<String> saveExtractedReport({
    required StoredLocalReport localReport,
    required BloodReportExtraction extraction,
  }) async {
    createCalls++;
    return localReport.reportId;
  }
}
