/// Extraction confidence reported by Gemini Vision for an extracted row.
enum ExtractionConfidence {
  high,
  medium,
  low;

  static ExtractionConfidence fromString(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'high' => ExtractionConfidence.high,
      'medium' => ExtractionConfidence.medium,
      _ => ExtractionConfidence.low,
    };
  }
}

/// Optional reference interval printed on the laboratory report.
class ReferenceRange {
  const ReferenceRange({
    this.low,
    this.high,
    this.rawText,
  });

  final double? low;
  final double? high;
  final String? rawText;

  bool get hasBounds => low != null || high != null;

  factory ReferenceRange.fromJson(Map<String, dynamic> json) {
    return ReferenceRange(
      low: _parseNullableDouble(json['low']),
      high: _parseNullableDouble(json['high']),
      rawText: _parseNullableString(json['raw_text']),
    );
  }

  Map<String, dynamic> toJson() => {
        'low': low,
        'high': high,
        'raw_text': rawText,
      };

  String formatDisplay({String? unit}) {
    final suffix = (unit != null && unit.trim().isNotEmpty) ? ' ${unit.trim()}' : '';
    if (low != null && high != null) {
      return '${_formatNum(low!)}–${_formatNum(high!)}$suffix';
    }
    if (low != null) {
      return '≥ ${_formatNum(low!)}$suffix';
    }
    if (high != null) {
      return '≤ ${_formatNum(high!)}$suffix';
    }
    if (rawText != null && rawText!.isNotEmpty) {
      return rawText!;
    }
    return 'Not provided';
  }
}

/// Minimal patient demographics when printed and clinically relevant for ranges.
class PatientInfo {
  const PatientInfo({
    this.age,
    this.sex,
  });

  final String? age;
  final String? sex;

  bool get isEmpty =>
      (age == null || age!.isEmpty) && (sex == null || sex!.isEmpty);

  factory PatientInfo.fromJson(Map<String, dynamic> json) {
    return PatientInfo(
      age: _parseNullableString(json['age']),
      sex: _parseNullableString(json['sex']),
    );
  }

  Map<String, dynamic> toJson() => {
        'age': age,
        'sex': sex,
      };
}

/// Single blood-test parameter extracted directly from the report image.
class ExtractedLabTest {
  const ExtractedLabTest({
    required this.testName,
    this.value,
    this.valueText,
    this.unit,
    this.referenceRange,
    this.reportedFlag,
    this.sourceText,
    required this.confidence,
    required this.needsVerification,
  });

  final String testName;
  final double? value;
  final String? valueText;
  final String? unit;
  final ReferenceRange? referenceRange;
  final String? reportedFlag;
  final String? sourceText;
  final ExtractionConfidence confidence;
  final bool needsVerification;

  factory ExtractedLabTest.fromJson(Map<String, dynamic> json) {
    final rangeRaw = json['reference_range'];
    final parsedRange = rangeRaw is Map<String, dynamic>
        ? ReferenceRange.fromJson(rangeRaw)
        : rangeRaw is Map
            ? ReferenceRange.fromJson(Map<String, dynamic>.from(rangeRaw))
            : null;
    final parsedConfidence =
        ExtractionConfidence.fromString(json['confidence'] as String?);
    final rawNeedsVerification = json['needs_verification'];
    final parsedValue = _parseNullableDouble(json['value']);
    final parsedValueText = _parseNullableString(json['value_text']);
    final missingBothValues = parsedValue == null && parsedValueText == null;

    return ExtractedLabTest(
      testName: (_parseNullableString(json['test_name']) ?? 'Unknown test'),
      value: parsedValue,
      valueText: parsedValueText,
      unit: _parseNullableString(json['unit']),
      referenceRange:
          parsedRange != null && (parsedRange.hasBounds || parsedRange.rawText != null)
              ? parsedRange
              : null,
      reportedFlag: _parseNullableString(json['reported_flag']),
      sourceText: _parseNullableString(json['source_text']),
      confidence: parsedConfidence,
      needsVerification: (rawNeedsVerification is bool ? rawNeedsVerification : true) ||
          parsedConfidence != ExtractionConfidence.high ||
          missingBothValues,
    );
  }

  Map<String, dynamic> toJson() => {
        'test_name': testName,
        'value': value,
        'value_text': valueText,
        'unit': unit,
        'reference_range': referenceRange?.toJson(),
        'reported_flag': reportedFlag,
        'source_text': sourceText,
        'confidence': confidence.name,
        'needs_verification': needsVerification,
      };

  String formatValue() {
    final suffix = (unit != null && unit!.isNotEmpty) ? ' $unit' : '';
    if (value != null) {
      return '${_formatNum(value!)}$suffix';
    }
    if (valueText != null && valueText!.isNotEmpty) {
      return '$valueText$suffix';
    }
    return 'Not readable';
  }
}

/// Complete structured blood report returned by Gemini Vision.
class BloodReportExtraction {
  const BloodReportExtraction({
    this.reportType,
    this.laboratoryName,
    this.reportDate,
    this.patientInfo,
    required this.tests,
    this.modelId,
  });

  final String? reportType;
  final String? laboratoryName;
  final String? reportDate;
  final PatientInfo? patientInfo;
  final List<ExtractedLabTest> tests;
  final String? modelId;

  bool get hasAnyUncertainTest => tests.any((t) => t.needsVerification);

  factory BloodReportExtraction.fromJson(
    Map<String, dynamic> json, {
    String? modelId,
  }) {
    final rawTests = json['tests'];
    final parsedTests = <ExtractedLabTest>[];
    if (rawTests is List) {
      for (final item in rawTests) {
        if (item is Map<String, dynamic>) {
          parsedTests.add(ExtractedLabTest.fromJson(item));
        } else if (item is Map) {
          parsedTests.add(
            ExtractedLabTest.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawPatient = json['patient_info'];
    PatientInfo? parsedPatient;
    if (rawPatient is Map<String, dynamic>) {
      final candidate = PatientInfo.fromJson(rawPatient);
      if (!candidate.isEmpty) {
        parsedPatient = candidate;
      }
    } else if (rawPatient is Map) {
      final candidate =
          PatientInfo.fromJson(Map<String, dynamic>.from(rawPatient));
      if (!candidate.isEmpty) {
        parsedPatient = candidate;
      }
    }

    return BloodReportExtraction(
      reportType: _parseNullableString(json['report_type']),
      laboratoryName: _parseNullableString(json['laboratory_name']),
      reportDate: _parseNullableString(json['report_date']),
      patientInfo: parsedPatient,
      tests: parsedTests,
      modelId: modelId,
    );
  }

  Map<String, dynamic> toJson() => {
        'report_type': reportType,
        'laboratory_name': laboratoryName,
        'report_date': reportDate,
        'patient_info': patientInfo?.toJson(),
        'tests': tests.map((t) => t.toJson()).toList(),
        if (modelId != null) 'model_id': modelId,
      };
}

double? _parseNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    final val = raw.toDouble();
    return val.isFinite ? val : null;
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed.replaceAll(',', '.'));
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

String? _parseNullableString(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return null;
  return text;
}

String _formatNum(double value) {
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}
