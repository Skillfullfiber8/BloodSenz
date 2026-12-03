/// Outcome of lexical unit standardization and analyte-specific conversion.
enum UnitNormalizationStatus {
  /// Raw unit already matched the parameter's canonical unit (or required no conversion).
  exactCanonical,

  /// Raw unit only needed lexical standardization (e.g. `gm/dl` -> `g/dL`).
  lexicallyStandardized,

  /// Raw unit was mathematically converted to the parameter's canonical unit.
  mathematicallyConverted,

  /// No unit was extracted from the report.
  missingUnit,

  /// Unit is incompatible with the matched parameter (e.g. `%` for Hemoglobin).
  incompatibleUnit,

  /// Unit is recognized lexically (e.g. `lakhs/cumm`) but has no supported conversion.
  unsupportedConversion,

  /// Parameter is not in the catalog; only lexical unit standardization was attempted.
  unknownParameter,
}

/// Deterministic normalization metadata attached alongside original report data.
///
/// Original extracted strings and numbers remain untouched on `ExtractedLabTest`.
class NormalizedParameterData {
  const NormalizedParameterData({
    required this.catalogVersion,
    required this.isKnownParameter,
    this.canonicalParameterId,
    required this.canonicalDisplayName,
    required this.categoryName,
    this.standardizedOriginalUnit,
    this.canonicalUnit,
    this.normalizedValue,
    this.normalizedReferenceLow,
    this.normalizedReferenceHigh,
    required this.unitStatus,
    this.conversionRuleId,
  });

  final String catalogVersion;
  final bool isKnownParameter;
  final String? canonicalParameterId;
  final String canonicalDisplayName;
  final String categoryName;
  final String? standardizedOriginalUnit;
  final String? canonicalUnit;
  final double? normalizedValue;
  final double? normalizedReferenceLow;
  final double? normalizedReferenceHigh;
  final UnitNormalizationStatus unitStatus;
  final String? conversionRuleId;

  bool get wasMathematicallyConverted =>
      unitStatus == UnitNormalizationStatus.mathematicallyConverted;

  Map<String, dynamic> toJson() => {
        'catalog_version': catalogVersion,
        'is_known_parameter': isKnownParameter,
        'canonical_parameter_id': canonicalParameterId,
        'canonical_display_name': canonicalDisplayName,
        'parameter_category': categoryName,
        'standardized_original_unit': standardizedOriginalUnit,
        'canonical_unit': canonicalUnit,
        'normalized_value': normalizedValue,
        'normalized_reference_low': normalizedReferenceLow,
        'normalized_reference_high': normalizedReferenceHigh,
        'unit_normalization_status': unitStatus.name,
        if (conversionRuleId != null) 'conversion_rule_id': conversionRuleId,
      };
}
