import 'package:bloodsenz/core/theme/app_theme.dart';
import 'package:bloodsenz/features/scanning/data/lab_result_validator.dart';
import 'package:bloodsenz/features/scanning/data/report_insights_context_analyzer.dart';
import 'package:bloodsenz/features/scanning/data/unit_normalization_service.dart';
import 'package:bloodsenz/features/scanning/domain/blood_report_extraction.dart';
import 'package:bloodsenz/features/scanning/domain/normalized_parameter.dart';
import 'package:bloodsenz/features/scanning/domain/parameter_catalog.dart';
import 'package:bloodsenz/features/scanning/domain/report_record.dart';
import 'package:bloodsenz/features/scanning/presentation/report_details_screen.dart';
import 'package:bloodsenz/features/scanning/presentation/widgets/parameter_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const catalog = ParameterCatalog();
  const unitService = UnitNormalizationService();
  const validator = LabResultValidator();

  group('ParameterCatalog identity & non-merging guarantees', () {
    test('maps conservative exact aliases cleanly across panels', () {
      expect(catalog.matchName('Hb').spec?.id, 'cbc_hemoglobin');
      expect(catalog.matchName('Haemoglobin').spec?.id, 'cbc_hemoglobin');
      expect(catalog.matchName('  FBS ').spec?.id, 'glucose_fasting');
      expect(catalog.matchName('PPBS').spec?.id, 'glucose_postprandial');
      expect(catalog.matchName('RBS').spec?.id, 'glucose_random');
      expect(catalog.matchName('Glycated Hemoglobin').spec?.id, 'hba1c');
      expect(catalog.matchName('SGPT').spec?.id, 'liver_alt');
      expect(catalog.matchName('ANC').spec?.id, 'cbc_neutrophils_abs');
      expect(catalog.matchName('Neutrophils %').spec?.id, 'cbc_neutrophils_pct');
    });

    test('never merges clinically distinct parameters', () {
      final fbs = catalog.matchName('Fasting Blood Glucose').spec!.id;
      final rbs = catalog.matchName('Random Blood Glucose').spec!.id;
      final ppbs = catalog.matchName('Postprandial Blood Glucose').spec!.id;
      final hba1c = catalog.matchName('HbA1c').spec!.id;
      expect({fbs, rbs, ppbs, hba1c}, hasLength(4));

      final tc = catalog.matchName('Total Cholesterol').spec!.id;
      final hdl = catalog.matchName('HDL Cholesterol').spec!.id;
      final ldl = catalog.matchName('LDL Cholesterol').spec!.id;
      final vldl = catalog.matchName('VLDL Cholesterol').spec!.id;
      expect({tc, hdl, ldl, vldl}, hasLength(4));

      final neutPct = catalog.matchName('Neutrophils %').spec!.id;
      final neutAbs = catalog.matchName('Absolute Neutrophil Count').spec!.id;
      expect(neutPct, isNot(equals(neutAbs)));

      final bTotal = catalog.matchName('Total Bilirubin').spec!.id;
      final bDirect = catalog.matchName('Direct Bilirubin').spec!.id;
      final bIndirect = catalog.matchName('Indirect Bilirubin').spec!.id;
      expect({bTotal, bDirect, bIndirect}, hasLength(3));

      final tsh = catalog.matchName('TSH').spec!.id;
      final ft4 = catalog.matchName('Free T4').spec!.id;
      final tt4 = catalog.matchName('Total T4').spec!.id;
      expect({tsh, ft4, tt4}, hasLength(3));

      final urea = catalog.matchName('Serum Urea').spec!.id;
      final bun = catalog.matchName('BUN');
      expect(urea, 'kidney_urea');
      expect(bun.isMatched, isFalse);
    });

    test('leaves unknown or ambiguous labels unmapped', () {
      for (final label in [
        'Glucose',
        'Blood Sugar',
        'Cholesterol',
        'Bilirubin',
        'Custom Proprietary Marker X',
      ]) {
        final result = catalog.matchName(label);
        expect(result.isMatched, isFalse, reason: '$label must stay unmapped');
        expect(result.spec, isNull);
        expect(result.displayName, label);
      }
    });
  });

  group('UnitNormalizationService lexical vs mathematical conversions', () {
    test('separates lexical unit cleanup from math conversion', () {
      expect(unitService.standardizeLexicalUnit('gm/dl'), 'g/dL');
      expect(unitService.standardizeLexicalUnit('µmol/L'), 'umol/L');
      expect(unitService.standardizeLexicalUnit('×10^9/L'), '10^9/L');

      final res = unitService.normalize(
        spec: catalog.byId('cbc_hemoglobin'),
        value: 14.2,
        rawUnit: 'gm/dl',
        referenceRange: const ReferenceRange(low: 12.0, high: 16.0),
      );
      expect(res.status, UnitNormalizationStatus.lexicallyStandardized);
      expect(res.standardizedOriginalUnit, 'g/dL');
      expect(res.canonicalUnit, 'g/dL');
      expect(res.normalizedValue, 14.2);
      expect(res.normalizedReferenceLow, 12.0);
      expect(res.normalizedReferenceHigh, 16.0);
      expect(res.conversionRuleId, isNull);
    });

    test('applies dimensionally verified analyte-specific conversions and converts ranges identically', () {
      // Hemoglobin: g/L -> g/dL (* 0.1)
      final hb = unitService.normalize(
        spec: catalog.byId('cbc_hemoglobin'),
        value: 140.0,
        rawUnit: 'g/L',
        referenceRange: const ReferenceRange(low: 120.0, high: 160.0),
      );
      expect(hb.status, UnitNormalizationStatus.mathematicallyConverted);
      expect(hb.normalizedValue, closeTo(14.0, 0.001));
      expect(hb.normalizedReferenceLow, closeTo(12.0, 0.001));
      expect(hb.normalizedReferenceHigh, closeTo(16.0, 0.001));

      // Fasting Blood Glucose: mmol/L -> mg/dL (* 18.01559)
      final fbs = unitService.normalize(
        spec: catalog.byId('glucose_fasting'),
        value: 5.5,
        rawUnit: 'mmol/L',
        referenceRange: const ReferenceRange(low: 3.9, high: 5.5),
      );
      expect(fbs.normalizedValue, closeTo(99.0857, 0.01));
      expect(fbs.normalizedReferenceLow, closeTo(70.2608, 0.01));
      expect(fbs.normalizedReferenceHigh, closeTo(99.0857, 0.01));

      // Total Cholesterol: mmol/L -> mg/dL (* 38.66535)
      final tc = unitService.normalize(
        spec: catalog.byId('lipid_total_cholesterol'),
        value: 5.0,
        rawUnit: 'mmol/L',
        referenceRange: null,
      );
      expect(tc.normalizedValue, closeTo(193.3268, 0.01));

      // Triglycerides: mmol/L -> mg/dL (* 88.57396)
      final tg = unitService.normalize(
        spec: catalog.byId('lipid_triglycerides'),
        value: 2.0,
        rawUnit: 'mmol/L',
        referenceRange: null,
      );
      expect(tg.normalizedValue, closeTo(177.1479, 0.01));

      // Creatinine: umol/L -> mg/dL (* 0.011312)
      final cr = unitService.normalize(
        spec: catalog.byId('kidney_creatinine'),
        value: 88.4,
        rawUnit: 'umol/L',
        referenceRange: const ReferenceRange(low: 60.0, high: 110.0),
      );
      expect(cr.normalizedValue, closeTo(1.0, 0.01));
      expect(cr.normalizedReferenceLow, closeTo(0.6787, 0.01));
      expect(cr.normalizedReferenceHigh, closeTo(1.2443, 0.01));

      // Urea: mmol/L -> mg/dL (* 6.006)
      final urea = unitService.normalize(
        spec: catalog.byId('kidney_urea'),
        value: 5.0,
        rawUnit: 'mmol/L',
        referenceRange: null,
      );
      expect(urea.normalizedValue, closeTo(30.03, 0.01));

      // Total Bilirubin: umol/L -> mg/dL (* 0.058467)
      final bili = unitService.normalize(
        spec: catalog.byId('liver_bilirubin_total'),
        value: 17.1,
        rawUnit: 'umol/L',
        referenceRange: null,
      );
      expect(bili.normalizedValue, closeTo(1.0, 0.01));

      // WBC: cells/mm3 -> 10^3/uL (* 0.001) and 10^9/L -> 10^3/uL (* 1.0)
      final wbcCumm = unitService.normalize(
        spec: catalog.byId('cbc_wbc_abs'),
        value: 7500,
        rawUnit: '/cumm',
        referenceRange: const ReferenceRange(low: 4000, high: 11000),
      );
      expect(wbcCumm.standardizedOriginalUnit, 'cells/mm3');
      expect(wbcCumm.normalizedValue, closeTo(7.5, 0.001));
      expect(wbcCumm.normalizedReferenceLow, closeTo(4.0, 0.001));
      expect(wbcCumm.normalizedReferenceHigh, closeTo(11.0, 0.001));

      final wbcSi = unitService.normalize(
        spec: catalog.byId('cbc_wbc_abs'),
        value: 7.5,
        rawUnit: '10^9/L',
        referenceRange: null,
      );
      expect(wbcSi.normalizedValue, closeTo(7.5, 0.001));

      // Hematocrit: L/L -> % (* 100)
      final hct = unitService.normalize(
        spec: catalog.byId('cbc_hematocrit'),
        value: 0.42,
        rawUnit: 'L/L',
        referenceRange: const ReferenceRange(low: 0.36, high: 0.48),
      );
      expect(hct.normalizedValue, closeTo(42.0, 0.001));
      expect(hct.normalizedReferenceLow, closeTo(36.0, 0.001));

      // TSH, Free T4, Ferritin, Serum Iron
      expect(
        unitService
            .normalize(
              spec: catalog.byId('thyroid_tsh'),
              value: 2.4,
              rawUnit: 'uIU/mL',
              referenceRange: null,
            )
            .normalizedValue,
        closeTo(2.4, 0.001),
      );
      expect(
        unitService
            .normalize(
              spec: catalog.byId('thyroid_free_t4'),
              value: 15.0,
              rawUnit: 'pmol/L',
              referenceRange: null,
            )
            .normalizedValue,
        closeTo(1.1653, 0.01),
      );
      expect(
        unitService
            .normalize(
              spec: catalog.byId('iron_ferritin'),
              value: 45.0,
              rawUnit: 'ug/L',
              referenceRange: null,
            )
            .normalizedValue,
        closeTo(45.0, 0.001),
      );
      expect(
        unitService
            .normalize(
              spec: catalog.byId('iron_serum'),
              value: 18.0,
              rawUnit: 'umol/L',
              referenceRange: null,
            )
            .normalizedValue,
        closeTo(100.521, 0.01),
      );
    });

    test('refuses unsupported conversions (lakhs/cumm, lakhs/uL) and incompatible units', () {
      for (final unit in ['lakhs/cumm', 'lakhs/uL']) {
        final res = unitService.normalize(
          spec: catalog.byId('cbc_platelets'),
          value: 2.4,
          rawUnit: unit,
          referenceRange: const ReferenceRange(low: 1.5, high: 4.5),
        );
        expect(res.status, UnitNormalizationStatus.unsupportedConversion);
        expect(res.normalizedValue, isNull);
        expect(res.normalizedReferenceLow, isNull);
        expect(res.requiresManualVerification, isTrue);
      }

      final incompatible = unitService.normalize(
        spec: catalog.byId('cbc_hemoglobin'),
        value: 14.0,
        rawUnit: '%',
        referenceRange: null,
      );
      expect(incompatible.status, UnitNormalizationStatus.incompatibleUnit);
      expect(incompatible.normalizedValue, isNull);
      expect(incompatible.requiresManualVerification, isTrue);
    });

    test('omits normalized range bounds and flags manual verification when range unit differs', () {
      const test = ExtractedLabTest(
        testName: 'FBS',
        value: 5.5,
        unit: 'mmol/L',
        referenceRange: ReferenceRange(
          low: 70,
          high: 99,
          rawText: '70 - 99 mg/dL',
        ),
        confidence: ExtractionConfidence.high,
        needsVerification: false,
      );

      final validated = validator.validateSingleTest(test);
      expect(validated.normalization.normalizedValue, closeTo(99.0857, 0.01));
      expect(validated.normalization.normalizedReferenceLow, isNull);
      expect(validated.normalization.normalizedReferenceHigh, isNull);
      expect(validated.calculatedStatus, CalculatedRangeStatus.invalidPrintedRange);
      expect(validated.requiresManualVerification, isTrue);
      // Original extracted range stays untouched.
      expect(validated.extracted.referenceRange?.low, 70);
      expect(validated.extracted.referenceRange?.rawText, '70 - 99 mg/dL');
    });
  });

  group('LabResultValidator, insights context & backward compatibility', () {
    test('detects canonical duplicates without confusing distinct tests and preserves unchanged confirmations on revalidation', () {
      const extraction = BloodReportExtraction(
        tests: [
          ExtractedLabTest(
            testName: 'FBS',
            value: 5.2,
            unit: 'mmol/L',
            referenceRange: ReferenceRange(low: 3.9, high: 5.5),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'PPBS',
            value: 7.1,
            unit: 'mmol/L',
            referenceRange: ReferenceRange(low: 3.9, high: 7.8),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'Neutrophils %',
            value: 60,
            unit: '%',
            referenceRange: ReferenceRange(low: 40, high: 75),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
          ExtractedLabTest(
            testName: 'ANC',
            value: 4.5,
            unit: '10^3/uL',
            referenceRange: ReferenceRange(low: 1.8, high: 7.0),
            confidence: ExtractionConfidence.high,
            needsVerification: false,
          ),
        ],
      );

      final validated = validator.validate(extraction);
      expect(
        validated.tests.any(
          (t) => t.validationWarnings.any((w) => w.contains('Duplicate')),
        ),
        isFalse,
      );

      // Insights context analyzer pairs canonical pct + abs accurately.
      final prep = ReportInsightsContextAnalyzer(
        clock: () => DateTime(2026, 11, 30),
      ).analyze(validated);
      expect(prep.percentageAbsolutePairs, hasLength(1));
      expect(prep.percentageAbsolutePairs.first, contains('Neutrophils'));

      // Simulate confirming all rows, then editing row 0 into a duplicate.
      final confirmedRows = validated.tests
          .map((t) => t.copyWith(isConfirmedByUser: true))
          .toList();
      confirmedRows[0] = validator
          .validateSingleTest(
            const ExtractedLabTest(
              testName: 'PPBS',
              value: 6.9,
              unit: 'mmol/L',
              referenceRange: ReferenceRange(low: 3.9, high: 7.8),
              confidence: ExtractionConfidence.high,
              needsVerification: false,
            ),
          )
          .copyWith(isConfirmedByUser: false);

      final revalidated = validator.revalidateTests(confirmedRows);
      expect(revalidated[0].isConfirmedByUser, isFalse);
      expect(revalidated[1].isConfirmedByUser, isTrue);
      expect(
        revalidated[0].validationWarnings.any((w) => w.contains('Duplicate')),
        isTrue,
      );
      expect(
        revalidated[1].validationWarnings.any((w) => w.contains('Duplicate')),
        isTrue,
      );
    });

    test('loads legacy ReportRecord without normalization metadata and preserves confirmed flag + legacy explanation', () {
      final legacyRecord = ReportRecord.fromMap('legacy-1', {
        'ownerUid': 'uid-1',
        'originalFileName': 'old.jpg',
        'status': 'explained',
        'extractedTests': [
          {
            'test_name': 'Hb',
            'value': 13.5,
            'unit': 'g/dL',
            'reference_range': {'low': 12.0, 'high': 16.0},
            'confidence': 'high',
            'needs_verification': false,
          },
        ],
        'confirmedTests': [
          {
            'test_name': 'Hb',
            'value': 13.5,
            'unit': 'g/dL',
            'reference_range': {'low': 12.0, 'high': 16.0},
            'confidence': 'high',
            'needs_verification': false,
            'confirmed_by_user': true,
          },
        ],
        'aiExplanation': 'Legacy text summary preserved.',
      });

      final restored = legacyRecord.toValidatedBloodReport(validator);
      expect(restored.tests, hasLength(1));
      expect(restored.tests.first.isConfirmedByUser, isTrue);
      expect(
        restored.tests.first.normalization.canonicalParameterId,
        'cbc_hemoglobin',
      );
      expect(
        restored.tests.first.normalization.catalogVersion,
        ParameterCatalog.catalogVersion,
      );
      final parsedInsights = legacyRecord.parseStoredInsights(validator);
      expect(parsedInsights?.isLegacyPlainText, isTrue);
      expect(parsedInsights?.legacyPlainText, 'Legacy text summary preserved.');

      final json = restored.tests.first.toConfirmedJson();
      expect(json['catalog_version'], ParameterCatalog.catalogVersion);
      expect(json['canonical_parameter_id'], 'cbc_hemoglobin');
      expect(json['confirmed_by_user'], isTrue);
      expect(json['test_name'], 'Hb');
    });
  });

  group('UI confirmation reset behavior after parameter edit', () {
    testWidgets(
      'editing one parameter resets only its confirmation status and preserves other confirmed rows',
      (WidgetTester tester) async {
        final record = ReportRecord(
          id: 'rep-edit-1',
          ownerUid: 'uid-1',
          originalFileName: 'panel.jpg',
          localFileName: 'panel.jpg',
          contentType: 'image/jpeg',
          sizeBytes: 50000,
          status: 'confirmed',
          reportType: 'Metabolic Panel',
          laboratoryName: 'City Lab',
          reportDate: '2026-11-25',
          extractedTests: const [
            ExtractedLabTest(
              testName: 'FBS',
              value: 5.5,
              unit: 'mmol/L',
              referenceRange: ReferenceRange(low: 3.9, high: 5.5),
              confidence: ExtractionConfidence.high,
              needsVerification: false,
            ),
            ExtractedLabTest(
              testName: 'Hb',
              value: 14.2,
              unit: 'g/dL',
              referenceRange: ReferenceRange(low: 12.0, high: 16.0),
              confidence: ExtractionConfidence.high,
              needsVerification: false,
            ),
          ],
          confirmedTests: const [
            {
              'test_name': 'FBS',
              'value': 5.5,
              'unit': 'mmol/L',
              'reference_range': {'low': 3.9, 'high': 5.5},
              'confidence': 'high',
              'needs_verification': false,
              'confirmed_by_user': true,
            },
            {
              'test_name': 'Hb',
              'value': 14.2,
              'unit': 'g/dL',
              'reference_range': {'low': 12.0, 'high': 16.0},
              'confidence': 'high',
              'needs_verification': false,
              'confirmed_by_user': true,
            },
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: ReportDetailsScreen(
              record: record,
              skipFirestoreSync: true,
              imagePreviewBuilder: (_) => const Text('Preview'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Converted canonical glucose value should appear alongside preserved raw value.
        await tester.scrollUntilVisible(
          find.byType(ParameterCard).first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('5.5 mmol/L'), findsOneWidget);
        expect(find.text('99.086 mg/dL'), findsOneWidget);
        expect(find.text('70.261 - 99.086 mg/dL'), findsOneWidget);
        expect(find.text('Confirmed'), findsAtLeastNWidgets(1));

        // Open edit dialog on first ParameterCard (FBS) and save an edited value.
        await tester.scrollUntilVisible(
          find.text('Edit').first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Edit').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit').first);
        await tester.pumpAndSettle();

        expect(find.text('Save changes'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '5.8');
        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle();

        // Modified row is reset to unconfirmed, while the untouched Hb row remains confirmed.
        expect(find.text('5.8 mmol/L'), findsOneWidget);
        expect(find.text('Unconfirmed (high)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Hb'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Confirmed'), findsOneWidget);
      },
    );
  });
}
