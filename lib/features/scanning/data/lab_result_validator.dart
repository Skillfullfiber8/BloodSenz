import '../domain/blood_report_extraction.dart';
import '../domain/normalized_parameter.dart';
import '../domain/parameter_catalog.dart';
import 'unit_normalization_service.dart';

/// Deterministic comparison between an extracted numeric value and the
/// laboratory's own printed reference range.
enum CalculatedRangeStatus {
  withinPrintedRange,
  belowPrintedRange,
  abovePrintedRange,
  noPrintedRange,
  nonNumericResult,
  invalidPrintedRange,
}

/// Deterministically validated view of one extracted blood test row.
///
/// Preserves the original laboratory values, units, reference range, and
/// reported flag while computing independent range checks, canonical parameter
/// identity, and unit normalization metadata.
class ValidatedLabTest {
  const ValidatedLabTest({
    required this.extracted,
    required this.normalizedTestName,
    required this.normalization,
    required this.calculatedStatus,
    required this.validationWarnings,
    required this.requiresManualVerification,
    this.isConfirmedByUser = false,
  });

  final ExtractedLabTest extracted;
  final String normalizedTestName;
  final NormalizedParameterData normalization;
  final CalculatedRangeStatus calculatedStatus;
  final List<String> validationWarnings;
  final bool requiresManualVerification;
  final bool isConfirmedByUser;

  ValidatedLabTest copyWith({
    ExtractedLabTest? extracted,
    String? normalizedTestName,
    NormalizedParameterData? normalization,
    CalculatedRangeStatus? calculatedStatus,
    List<String>? validationWarnings,
    bool? requiresManualVerification,
    bool? isConfirmedByUser,
  }) {
    return ValidatedLabTest(
      extracted: extracted ?? this.extracted,
      normalizedTestName: normalizedTestName ?? this.normalizedTestName,
      normalization: normalization ?? this.normalization,
      calculatedStatus: calculatedStatus ?? this.calculatedStatus,
      validationWarnings: validationWarnings ?? this.validationWarnings,
      requiresManualVerification:
          requiresManualVerification ?? this.requiresManualVerification,
      isConfirmedByUser: isConfirmedByUser ?? this.isConfirmedByUser,
    );
  }

  String get calculatedStatusLabel => switch (calculatedStatus) {
        CalculatedRangeStatus.withinPrintedRange => 'Within printed range',
        CalculatedRangeStatus.belowPrintedRange => 'Below printed range',
        CalculatedRangeStatus.abovePrintedRange => 'Above printed range',
        CalculatedRangeStatus.noPrintedRange =>
          'No printed range (not classified)',
        CalculatedRangeStatus.nonNumericResult => 'Non-numeric result',
        CalculatedRangeStatus.invalidPrintedRange =>
          'Invalid printed range (review required)',
      };

  Map<String, dynamic> toConfirmedJson() => {
        ...extracted.toJson(),
        'normalized_test_name': normalizedTestName,
        'calculated_range_status': calculatedStatus.name,
        'validation_warnings': validationWarnings,
        'confirmed_by_user': isConfirmedByUser,
        ...normalization.toJson(),
      };
}

/// Complete deterministically validated report ready for user review and
/// confirmation.
class ValidatedBloodReport {
  const ValidatedBloodReport({
    required this.extraction,
    required this.tests,
  });

  final BloodReportExtraction extraction;
  final List<ValidatedLabTest> tests;

  bool get hasAnyVerificationRequired =>
      tests.any((t) => t.requiresManualVerification);

  bool get allTestsConfirmed =>
      tests.isNotEmpty && tests.every((t) => t.isConfirmedByUser);

  int get confirmedCount => tests.where((t) => t.isConfirmedByUser).length;
}

/// Independent deterministic validation layer for vision extractions.
///
/// Never invents reference ranges, never guesses unknown parameter aliases,
/// and never treats AI output as pre-confirmed.
class LabResultValidator {
  const LabResultValidator({
    this.catalog = const ParameterCatalog(),
    this.unitNormalizer = const UnitNormalizationService(),
  });

  final ParameterCatalog catalog;
  final UnitNormalizationService unitNormalizer;

  static const ParameterCatalog _defaultCatalog = ParameterCatalog();

  ValidatedBloodReport validate(BloodReportExtraction extraction) {
    final seenKeys = _countDuplicateKeys(extraction.tests);

    final validatedTests = extraction.tests.map((test) {
      final key = _duplicateKey(test);
      return validateSingleTest(
        test,
        isDuplicate: (seenKeys[key] ?? 0) > 1,
      );
    }).toList();

    return ValidatedBloodReport(
      extraction: extraction,
      tests: validatedTests,
    );
  }

  /// Revalidates all rows across a report while preserving `isConfirmedByUser`
  /// on unchanged rows.
  List<ValidatedLabTest> revalidateTests(List<ValidatedLabTest> tests) {
    final extractedList = tests.map((t) => t.extracted).toList();
    final seenKeys = _countDuplicateKeys(extractedList);

    return tests.map((row) {
      final key = _duplicateKey(row.extracted);
      return validateSingleTest(
        row.extracted,
        isDuplicate: (seenKeys[key] ?? 0) > 1,
      ).copyWith(isConfirmedByUser: row.isConfirmedByUser);
    }).toList();
  }

  ValidatedLabTest validateSingleTest(
    ExtractedLabTest test, {
    bool isDuplicate = false,
  }) {
    final warnings = <String>[];
    final match = catalog.matchName(test.testName);
    final spec = match.spec;
    final normalizedName = match.displayName;

    final unitResult = unitNormalizer.normalize(
      spec: spec,
      value: test.value,
      rawUnit: test.unit,
      referenceRange: test.referenceRange,
    );

    if (test.testName.trim().isEmpty || test.testName == 'Unknown test') {
      warnings.add('Test name is missing or unclear.');
    }

    if (test.value == null &&
        (test.valueText == null || test.valueText!.trim().isEmpty)) {
      warnings.add('Result value could not be read.');
    }

    if (test.value != null && test.value! < 0) {
      warnings.add('Negative numeric lab value looks suspicious.');
    }

    if (test.value != null &&
        (test.unit == null || test.unit!.trim().isEmpty)) {
      warnings.add('Measurement unit is missing.');
    }

    if (unitResult.warningMessage != null) {
      warnings.add(unitResult.warningMessage!);
    }

    if (spec != null && unitResult.normalizedValue != null) {
      final canonicalVal = unitResult.normalizedValue!;
      if ((spec.minPlausibleCanonical != null &&
              canonicalVal < spec.minPlausibleCanonical!) ||
          (spec.maxPlausibleCanonical != null &&
              canonicalVal > spec.maxPlausibleCanonical!)) {
        warnings.add(
          'Normalized value ($canonicalVal ${spec.canonicalUnit}) is outside typical plausible bounds and requires review.',
        );
      }
    }

    final range = test.referenceRange;
    final bool hasRangeUnitConflict = unitResult.warningMessage != null &&
        unitResult.warningMessage!.startsWith('Reference range unit');
    final CalculatedRangeStatus calculatedStatus;

    if (range == null || !range.hasBounds) {
      calculatedStatus = test.value == null && test.valueText != null
          ? CalculatedRangeStatus.nonNumericResult
          : CalculatedRangeStatus.noPrintedRange;
      if (test.value != null) {
        warnings.add('No numeric reference range printed on report.');
      }
    } else if (hasRangeUnitConflict) {
      calculatedStatus = CalculatedRangeStatus.invalidPrintedRange;
    } else if (range.low != null &&
        range.high != null &&
        range.low! >= range.high!) {
      calculatedStatus = CalculatedRangeStatus.invalidPrintedRange;
      warnings.add(
        'Printed reference range bounds are invalid (${range.low} to ${range.high}).',
      );
    } else if ((range.low != null && range.low! < 0) ||
        (range.high != null && range.high! < 0)) {
      calculatedStatus = CalculatedRangeStatus.invalidPrintedRange;
      warnings.add('Printed reference range contains negative bounds.');
    } else if (test.value == null) {
      calculatedStatus = test.valueText != null
          ? CalculatedRangeStatus.nonNumericResult
          : CalculatedRangeStatus.noPrintedRange;
    } else {
      final val = test.value!;
      if (range.low != null && val < range.low!) {
        calculatedStatus = CalculatedRangeStatus.belowPrintedRange;
      } else if (range.high != null && val > range.high!) {
        calculatedStatus = CalculatedRangeStatus.abovePrintedRange;
      } else {
        calculatedStatus = CalculatedRangeStatus.withinPrintedRange;
      }
    }

    if (_hasFlagConflict(test.reportedFlag, calculatedStatus)) {
      warnings.add(
        'Lab-reported flag ("${test.reportedFlag}") conflicts with calculated range comparison.',
      );
    }

    if (isDuplicate) {
      warnings.add('Duplicate test entry detected in this report.');
    }

    final normalization = NormalizedParameterData(
      catalogVersion: ParameterCatalog.catalogVersion,
      isKnownParameter: spec != null,
      canonicalParameterId: spec?.id,
      canonicalDisplayName: normalizedName,
      categoryName: spec?.category.name ?? ParameterCategory.other.name,
      standardizedOriginalUnit: unitResult.standardizedOriginalUnit,
      canonicalUnit: unitResult.canonicalUnit,
      normalizedValue: unitResult.normalizedValue,
      normalizedReferenceLow: unitResult.normalizedReferenceLow,
      normalizedReferenceHigh: unitResult.normalizedReferenceHigh,
      unitStatus: unitResult.status,
      conversionRuleId: unitResult.conversionRuleId,
    );

    final requiresVerification = test.needsVerification ||
        test.confidence != ExtractionConfidence.high ||
        unitResult.requiresManualVerification ||
        warnings.isNotEmpty;

    return ValidatedLabTest(
      extracted: test,
      normalizedTestName: normalizedName,
      normalization: normalization,
      calculatedStatus: calculatedStatus,
      validationWarnings: warnings,
      requiresManualVerification: requiresVerification,
      isConfirmedByUser: false,
    );
  }

  Map<String, int> _countDuplicateKeys(List<ExtractedLabTest> tests) {
    final counts = <String, int>{};
    for (final test in tests) {
      final key = _duplicateKey(test);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts;
  }

  String _duplicateKey(ExtractedLabTest test) {
    final match = catalog.matchName(test.testName);
    if (match.isMatched) {
      return 'id:${match.spec!.id}';
    }
    return 'raw:${ParameterCatalog.normalizeLabelForLookup(test.testName)}';
  }

  static String normalizeTestName(String rawName) {
    return _defaultCatalog.matchName(rawName).displayName;
  }

  static bool _hasFlagConflict(
    String? reportedFlag,
    CalculatedRangeStatus calculated,
  ) {
    if (reportedFlag == null || reportedFlag.trim().isEmpty) return false;
    final flag = reportedFlag.trim().toLowerCase();

    final isReportedNormal =
        flag == 'n' || flag.contains('normal') || flag.contains('within');
    final isReportedLow =
        flag == 'l' || flag == 'low' || flag.contains('below');
    final isReportedHigh =
        flag == 'h' || flag == 'high' || flag.contains('above');

    return switch (calculated) {
      CalculatedRangeStatus.withinPrintedRange =>
        isReportedLow || isReportedHigh,
      CalculatedRangeStatus.belowPrintedRange =>
        isReportedNormal || isReportedHigh,
      CalculatedRangeStatus.abovePrintedRange =>
        isReportedNormal || isReportedLow,
      _ => false,
    };
  }
}
