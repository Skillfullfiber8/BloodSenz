import '../domain/blood_report_extraction.dart';
import '../domain/normalized_parameter.dart';
import '../domain/parameter_catalog.dart';

/// Deterministic result of lexical unit cleanup + optional analyte-specific
/// mathematical conversion for both value and printed reference range.
class UnitNormalizationResult {
  const UnitNormalizationResult({
    required this.status,
    this.standardizedOriginalUnit,
    this.canonicalUnit,
    this.normalizedValue,
    this.normalizedReferenceLow,
    this.normalizedReferenceHigh,
    this.conversionRuleId,
    this.warningMessage,
  });

  final UnitNormalizationStatus status;
  final String? standardizedOriginalUnit;
  final String? canonicalUnit;
  final double? normalizedValue;
  final double? normalizedReferenceLow;
  final double? normalizedReferenceHigh;
  final String? conversionRuleId;
  final String? warningMessage;

  bool get requiresManualVerification =>
      status == UnitNormalizationStatus.incompatibleUnit ||
      status == UnitNormalizationStatus.unsupportedConversion ||
      warningMessage != null;
}

class _ConversionRule {
  const _ConversionRule({
    required this.ruleId,
    required this.factor,
  });

  final String ruleId;
  final double factor;

  double convert(double input) =>
      UnitNormalizationService._roundClinical(input * factor);
}

/// Deterministic two-stage unit engine:
/// 1. Lexical unit standardization (case, micro/mu symbols, spacing only).
/// 2. Explicit analyte-specific mathematical conversions to canonical units.
///
/// Unsupported units (e.g., `lakhs/cumm` vs `lakhs/uL`), ambiguous range units,
/// or incompatible parameter units are never guessed and flag manual review.
class UnitNormalizationService {
  const UnitNormalizationService();

  static const Map<String, String> _lexicalUnitMap = {
    'g/dl': 'g/dL',
    'gm/dl': 'g/dL',
    'gms/dl': 'g/dL',
    'g/100ml': 'g/dL',
    'gm/100ml': 'g/dL',
    'g/l': 'g/L',
    'gm/l': 'g/L',
    'mg/dl': 'mg/dL',
    'mg/100ml': 'mg/dL',
    'mg%': 'mg/dL',
    'ug/dl': 'ug/dL',
    'mcg/dl': 'ug/dL',
    'ug/l': 'ug/L',
    'ng/ml': 'ng/mL',
    'ng/dl': 'ng/dL',
    'mmol/l': 'mmol/L',
    'umol/l': 'umol/L',
    'mcmol/l': 'umol/L',
    'pmol/l': 'pmol/L',
    '10^3/ul': '10^3/uL',
    'x10^3/ul': '10^3/uL',
    '10*3/ul': '10^3/uL',
    'k/ul': '10^3/uL',
    'thou/ul': '10^3/uL',
    'thousand/ul': '10^3/uL',
    '10^9/l': '10^9/L',
    'x10^9/l': '10^9/L',
    '10*9/l': '10^9/L',
    '10^6/ul': '10^6/uL',
    'x10^6/ul': '10^6/uL',
    'm/ul': '10^6/uL',
    'mill/ul': '10^6/uL',
    'million/ul': '10^6/uL',
    '10^12/l': '10^12/L',
    'x10^12/l': '10^12/L',
    'cells/ul': 'cells/uL',
    '/ul': 'cells/uL',
    'cells/mm3': 'cells/mm3',
    'cells/mm^3': 'cells/mm3',
    'cells/cumm': 'cells/mm3',
    '/mm3': 'cells/mm3',
    '/mm^3': 'cells/mm3',
    '/cumm': 'cells/mm3',
    '/cmm': 'cells/mm3',
    'lakhs/cumm': 'lakhs/cumm',
    'lakh/cumm': 'lakhs/cumm',
    'lakhs/mm3': 'lakhs/cumm',
    'lakhs/ul': 'lakhs/uL',
    'lakh/ul': 'lakhs/uL',
    '%': '%',
    'percent': '%',
    'l/l': 'L/L',
    'fl': 'fL',
    'pg': 'pg',
    'u/l': 'U/L',
    'iu/l': 'U/L',
    'miu/l': 'mIU/L',
    'uiu/ml': 'uIU/mL',
  };

  /// Explicit analyte-specific conversion rules: `(canonicalParameterId, fromLexicalUnit) -> _ConversionRule`.
  static final Map<(String, String), _ConversionRule> _conversionRules = {
    // Hemoglobin: 1 g/L = 0.1 g/dL
    ('cbc_hemoglobin', 'g/L'): _ConversionRule(
      ruleId: 'hemoglobin_gL_to_gdL',
      factor: 0.1,
    ),
    // MCHC: 1 g/L = 0.1 g/dL
    ('cbc_mchc', 'g/L'): _ConversionRule(
      ruleId: 'mchc_gL_to_gdL',
      factor: 0.1,
    ),
    // Hematocrit: 1 L/L = 100 %
    ('cbc_hematocrit', 'L/L'): _ConversionRule(
      ruleId: 'hct_LL_to_pct',
      factor: 100.0,
    ),
    // RBC: 10^12/L == 10^6/uL (1 L = 10^6 uL)
    ('cbc_rbc', '10^12/L'): _ConversionRule(
      ruleId: 'rbc_10e12L_to_10e6uL',
      factor: 1.0,
    ),

    // Cell counts in 10^3/uL: 10^9/L == 10^3/uL; 1 cells/uL == 0.001 10^3/uL; 1 mm^3 == 1 uL
    for (final id in [
      'cbc_wbc_abs',
      'cbc_platelets',
      'cbc_neutrophils_abs',
      'cbc_lymphocytes_abs',
      'cbc_monocytes_abs',
      'cbc_eosinophils_abs',
      'cbc_basophils_abs',
    ]) ...{
      (id, '10^9/L'): _ConversionRule(
        ruleId: '${id}_10e9L_to_10e3uL',
        factor: 1.0,
      ),
      (id, 'cells/uL'): _ConversionRule(
        ruleId: '${id}_cellsuL_to_10e3uL',
        factor: 0.001,
      ),
      (id, 'cells/mm3'): _ConversionRule(
        ruleId: '${id}_cellsmm3_to_10e3uL',
        factor: 0.001,
      ),
    },

    // Glucose (MW 180.1559 g/mol): 1 mmol/L = 18.01559 mg/dL
    for (final id in [
      'glucose_fasting',
      'glucose_random',
      'glucose_postprandial',
    ])
      (id, 'mmol/L'): _ConversionRule(
        ruleId: '${id}_mmolL_to_mgdL',
        factor: 18.01559,
      ),

    // Cholesterol fractions (MW 386.6535 g/mol): 1 mmol/L = 38.66535 mg/dL
    for (final id in [
      'lipid_total_cholesterol',
      'lipid_ldl',
      'lipid_hdl',
      'lipid_vldl',
    ])
      (id, 'mmol/L'): _ConversionRule(
        ruleId: '${id}_mmolL_to_mgdL',
        factor: 38.66535,
      ),

    // Triglycerides (standard MW 885.7396 g/mol): 1 mmol/L = 88.57396 mg/dL
    ('lipid_triglycerides', 'mmol/L'): _ConversionRule(
      ruleId: 'triglycerides_mmolL_to_mgdL',
      factor: 88.57396,
    ),

    // Creatinine (MW 113.12 g/mol): 1 umol/L = 0.011312 mg/dL
    ('kidney_creatinine', 'umol/L'): _ConversionRule(
      ruleId: 'creatinine_umolL_to_mgdL',
      factor: 0.011312,
    ),

    // Urea (MW 60.06 g/mol): 1 mmol/L = 6.006 mg/dL
    ('kidney_urea', 'mmol/L'): _ConversionRule(
      ruleId: 'urea_mmolL_to_mgdL',
      factor: 6.006,
    ),

    // Bilirubin (MW 584.66 g/mol): 1 umol/L = 0.058467 mg/dL
    for (final id in [
      'liver_bilirubin_total',
      'liver_bilirubin_direct',
      'liver_bilirubin_indirect',
    ])
      (id, 'umol/L'): _ConversionRule(
        ruleId: '${id}_umolL_to_mgdL',
        factor: 0.058467,
      ),

    // TSH: 1 uIU/mL = 1 mIU/L
    ('thyroid_tsh', 'uIU/mL'): _ConversionRule(
      ruleId: 'tsh_uIUmL_to_mIUL',
      factor: 1.0,
    ),

    // Free T4 (MW 776.87 g/mol): 1 pmol/L = 0.077687 ng/dL
    ('thyroid_free_t4', 'pmol/L'): _ConversionRule(
      ruleId: 'ft4_pmolL_to_ngdL',
      factor: 0.077687,
    ),

    // Ferritin: 1 ug/L = 1 ng/mL
    ('iron_ferritin', 'ug/L'): _ConversionRule(
      ruleId: 'ferritin_ugL_to_ngmL',
      factor: 1.0,
    ),

    // Serum Iron (Fe MW 55.845 g/mol): 1 umol/L = 5.5845 ug/dL
    ('iron_serum', 'umol/L'): _ConversionRule(
      ruleId: 'iron_umolL_to_ugdL',
      factor: 5.5845,
    ),
  };

  /// Stage 1: lexical cleanup of a raw unit string without math conversion.
  String? standardizeLexicalUnit(String? rawUnit) {
    if (rawUnit == null) return null;
    final cleaned = rawUnit
        .trim()
        .replaceAll('µ', 'u')
        .replaceAll('μ', 'u')
        .replaceAll('×', 'x')
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();
    if (cleaned.isEmpty) return null;
    return _lexicalUnitMap[cleaned] ?? rawUnit.trim();
  }

  /// Stage 2: normalizes [value] and [referenceRange] using the exact same
  /// analyte-specific conversion rule when safe and dimensionally valid.
  UnitNormalizationResult normalize({
    required CanonicalParameterSpec? spec,
    required double? value,
    required String? rawUnit,
    required ReferenceRange? referenceRange,
  }) {
    final lexicalUnit = standardizeLexicalUnit(rawUnit);

    if (spec == null) {
      return UnitNormalizationResult(
        status: lexicalUnit == null
            ? UnitNormalizationStatus.missingUnit
            : UnitNormalizationStatus.unknownParameter,
        standardizedOriginalUnit: lexicalUnit,
      );
    }

    if (lexicalUnit == null) {
      return UnitNormalizationResult(
        status: UnitNormalizationStatus.missingUnit,
        canonicalUnit: spec.canonicalUnit,
      );
    }

    // Check if the printed reference range raw_text carries a conflicting explicit unit.
    final explicitRangeUnit = _extractTrailingUnitFromRawRange(
      referenceRange?.rawText,
    );
    final bool hasConflictingRangeUnit = explicitRangeUnit != null &&
        explicitRangeUnit != lexicalUnit;

    if (lexicalUnit == spec.canonicalUnit) {
      final rawTrimmed = rawUnit?.trim();
      final status = (rawTrimmed != null && rawTrimmed == spec.canonicalUnit)
          ? UnitNormalizationStatus.exactCanonical
          : UnitNormalizationStatus.lexicallyStandardized;

      return UnitNormalizationResult(
        status: status,
        standardizedOriginalUnit: lexicalUnit,
        canonicalUnit: spec.canonicalUnit,
        normalizedValue: value,
        normalizedReferenceLow:
            hasConflictingRangeUnit ? null : referenceRange?.low,
        normalizedReferenceHigh:
            hasConflictingRangeUnit ? null : referenceRange?.high,
        warningMessage: hasConflictingRangeUnit
            ? 'Reference range unit ("$explicitRangeUnit") differs from parameter unit ("$lexicalUnit"); normalized range omitted.'
            : null,
      );
    }

    final rule = _conversionRules[(spec.id, lexicalUnit)];
    if (rule != null) {
      return UnitNormalizationResult(
        status: UnitNormalizationStatus.mathematicallyConverted,
        standardizedOriginalUnit: lexicalUnit,
        canonicalUnit: spec.canonicalUnit,
        normalizedValue: value != null ? rule.convert(value) : null,
        normalizedReferenceLow: hasConflictingRangeUnit ||
                referenceRange?.low == null
            ? null
            : rule.convert(referenceRange!.low!),
        normalizedReferenceHigh: hasConflictingRangeUnit ||
                referenceRange?.high == null
            ? null
            : rule.convert(referenceRange!.high!),
        conversionRuleId: rule.ruleId,
        warningMessage: hasConflictingRangeUnit
            ? 'Reference range unit ("$explicitRangeUnit") differs from parameter unit ("$lexicalUnit"); normalized range omitted.'
            : null,
      );
    }

    // Known lexical unit without an explicitly supported conversion rule (e.g., lakhs/cumm, lakhs/uL)
    // vs incompatible unit (e.g., % for Hemoglobin).
    final isKnownLexicalToken = _lexicalUnitMap.values.contains(lexicalUnit);
    final isIncompatible = !spec.acceptedLexicalUnits.contains(lexicalUnit) &&
        isKnownLexicalToken &&
        lexicalUnit != 'lakhs/cumm' &&
        lexicalUnit != 'lakhs/uL';

    return UnitNormalizationResult(
      status: isIncompatible
          ? UnitNormalizationStatus.incompatibleUnit
          : UnitNormalizationStatus.unsupportedConversion,
      standardizedOriginalUnit: lexicalUnit,
      canonicalUnit: spec.canonicalUnit,
      warningMessage: isIncompatible
          ? 'Unit "$lexicalUnit" is incompatible with ${spec.displayName} (expected ${spec.canonicalUnit}).'
          : 'Unit "$lexicalUnit" cannot be safely converted to ${spec.canonicalUnit} automatically.',
    );
  }

  /// Extracts a known lexical unit only if explicitly appended at the end of
  /// `referenceRange.rawText` (e.g., `"70 - 99 mg/dL"`). Returns null if absent
  /// or unrecognized so no range unit is ever guessed.
  String? _extractTrailingUnitFromRawRange(String? rawText) {
    if (rawText == null || rawText.trim().isEmpty) return null;
    final match = RegExp(
      r'([a-zA-Z%µμ][a-zA-Z0-9/%^.*µμ]*)\s*$',
    ).firstMatch(rawText.trim());
    if (match == null) return null;
    final candidate = match.group(1)!
        .trim()
        .replaceAll('µ', 'u')
        .replaceAll('μ', 'u')
        .toLowerCase();
    return _lexicalUnitMap[candidate];
  }

  static double _roundClinical(double value) {
    return double.parse(value.toStringAsFixed(4));
  }
}

