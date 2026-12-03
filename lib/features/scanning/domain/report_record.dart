import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/lab_result_validator.dart';
import '../data/report_insights_context_analyzer.dart';
import 'blood_report_extraction.dart';
import 'report_insights.dart';

/// Typed view of a report document stored under `users/{uid}/reports/{id}`.
///
/// Preserves the exact Firestore schema without modifying document keys.
class ReportRecord {
  const ReportRecord({
    required this.id,
    required this.ownerUid,
    required this.originalFileName,
    required this.localFileName,
    this.localRelativePath,
    required this.contentType,
    required this.sizeBytes,
    this.modelId,
    required this.status,
    this.reportType,
    this.laboratoryName,
    this.reportDate,
    this.patientInfo,
    required this.extractedTests,
    this.confirmedTests,
    this.aiExplanation,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String ownerUid;
  final String originalFileName;
  final String localFileName;
  final String? localRelativePath;
  final String contentType;
  final int sizeBytes;
  final String? modelId;
  final String status;
  final String? reportType;
  final String? laboratoryName;
  final String? reportDate;
  final PatientInfo? patientInfo;
  final List<ExtractedLabTest> extractedTests;
  final List<Map<String, dynamic>>? confirmedTests;
  final String? aiExplanation;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get displayTitle =>
      (reportType != null && reportType!.trim().isNotEmpty)
          ? reportType!.trim()
          : originalFileName;

  int get parameterCount => confirmedTests?.length ?? extractedTests.length;

  bool get isConfirmed =>
      status == 'confirmed' || status == 'explained' || confirmedTests != null;

  bool get hasExplanation =>
      aiExplanation != null && aiExplanation!.trim().isNotEmpty;

  ReportInsights? parseStoredInsights(LabResultValidator validator) {
    if (!hasExplanation) return null;
    final validated = toValidatedBloodReport(validator);
    final prep = const ReportInsightsContextAnalyzer().analyze(validated);
    return ReportInsights.fromStored(
      aiExplanation,
      fallbackContext: prep.toReportInsightsContext(validated.extraction),
    );
  }

  DateTime? get effectiveDate => createdAt ?? updatedAt;

  String get displayDateLabel {
    if (reportDate != null && reportDate!.trim().isNotEmpty) {
      return reportDate!.trim();
    }
    final dt = effectiveDate;
    if (dt == null) return 'Recently added';
    return _formatDate(dt);
  }

  factory ReportRecord.fromMap(String docId, Map<String, dynamic> data) {
    final rawExtracted = data['extractedTests'];
    final extracted = <ExtractedLabTest>[];
    if (rawExtracted is List) {
      for (final item in rawExtracted) {
        if (item is Map<String, dynamic>) {
          extracted.add(ExtractedLabTest.fromJson(item));
        } else if (item is Map) {
          extracted.add(
            ExtractedLabTest.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawConfirmed = data['confirmedTests'];
    List<Map<String, dynamic>>? confirmed;
    if (rawConfirmed is List) {
      confirmed = rawConfirmed
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }

    final rawPatient = data['patientInfo'];
    PatientInfo? patientInfo;
    if (rawPatient is Map) {
      final candidate = PatientInfo.fromJson(
        Map<String, dynamic>.from(rawPatient),
      );
      if (!candidate.isEmpty) {
        patientInfo = candidate;
      }
    }

    return ReportRecord(
      id: (data['id'] as String?) ?? docId,
      ownerUid: (data['ownerUid'] as String?) ?? '',
      originalFileName:
          (data['originalFileName'] as String?) ?? 'Blood report',
      localFileName: (data['localFileName'] as String?) ?? 'report.jpg',
      localRelativePath: data['localRelativePath'] as String?,
      contentType: (data['contentType'] as String?) ?? 'image/jpeg',
      sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? 0,
      modelId: data['modelId'] as String?,
      status: (data['status'] as String?) ?? 'extracted',
      reportType: data['reportType'] as String?,
      laboratoryName: data['laboratoryName'] as String?,
      reportDate: data['reportDate'] as String?,
      patientInfo: patientInfo,
      extractedTests: extracted,
      confirmedTests: confirmed,
      aiExplanation: data['aiExplanation'] as String?,
      createdAt: _parseDateTime(data['createdAt']),
      updatedAt: _parseDateTime(data['updatedAt']),
    );
  }

  ValidatedBloodReport toValidatedBloodReport(LabResultValidator validator) {
    final baseExtraction = BloodReportExtraction(
      reportType: reportType,
      laboratoryName: laboratoryName,
      reportDate: reportDate,
      patientInfo: patientInfo,
      tests: extractedTests,
      modelId: modelId,
    );

    if (confirmedTests != null && confirmedTests!.isNotEmpty) {
      final rawRows = confirmedTests!.map((raw) {
        final extracted = ExtractedLabTest.fromJson(raw);
        final confirmedFlag = raw['confirmed_by_user'] as bool? ?? false;
        return validator
            .validateSingleTest(extracted)
            .copyWith(isConfirmedByUser: confirmedFlag);
      }).toList();

      final revalidated = validator.revalidateTests(rawRows);

      return ValidatedBloodReport(
        extraction: BloodReportExtraction(
          reportType: reportType,
          laboratoryName: laboratoryName,
          reportDate: reportDate,
          patientInfo: patientInfo,
          tests: revalidated.map((t) => t.extracted).toList(),
          modelId: modelId,
        ),
        tests: revalidated,
      );
    }

    return validator.validate(baseExtraction);
  }

  static DateTime? _parseDateTime(Object? raw) {
    if (raw is Timestamp) return raw.toDate().toLocal();
    if (raw is DateTime) return raw.toLocal();
    if (raw is String) return DateTime.tryParse(raw)?.toLocal();
    return null;
  }

  static String _formatDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }
}
