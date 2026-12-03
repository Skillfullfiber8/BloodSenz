import '../domain/blood_report_extraction.dart';
import '../domain/normalized_parameter.dart';
import '../domain/report_insights.dart';
import 'lab_result_validator.dart';

/// Deterministic summary of report recency, differential pairs, uncertainties,
/// and sufficiency before generating Report Insights.
class InsightsPreparationContext {
  const InsightsPreparationContext({
    required this.reportDateText,
    required this.isHistoricalReport,
    this.historicalNotice,
    required this.uncertainties,
    required this.percentageAbsolutePairs,
    required this.flagVsCalculatedDifferences,
    required this.hasSufficientData,
    required this.usableParameterCount,
    required this.outOfRangeCount,
    required this.withinRangeCount,
  });

  final String reportDateText;
  final bool isHistoricalReport;
  final String? historicalNotice;
  final List<String> uncertainties;
  final List<String> percentageAbsolutePairs;
  final List<String> flagVsCalculatedDifferences;
  final bool hasSufficientData;
  final int usableParameterCount;
  final int outOfRangeCount;
  final int withinRangeCount;

  Map<String, dynamic> toPromptContextJson() => {
        'report_date_text': reportDateText,
        'is_historical_report': isHistoricalReport,
        'historical_notice': historicalNotice,
        'has_sufficient_data_for_patterns': hasSufficientData,
        'usable_parameter_count': usableParameterCount,
        'within_range_count': withinRangeCount,
        'outside_printed_range_count': outOfRangeCount,
        'percentage_vs_absolute_pairs_detected': percentageAbsolutePairs,
        'flag_vs_calculated_differences': flagVsCalculatedDifferences,
        'uncertainties_and_missing_data': uncertainties,
      };

  ReportInsightsContext toReportInsightsContext(
    BloodReportExtraction extraction,
  ) {
    return ReportInsightsContext(
      reportDateText: reportDateText,
      laboratoryName: extraction.laboratoryName,
      isHistoricalReport: isHistoricalReport,
      historicalNotice: historicalNotice,
      uncertainties: uncertainties,
      flagVsCalculatedNote: flagVsCalculatedDifferences.isEmpty
          ? 'Laboratory-printed flags reflect the lab’s own criteria, whereas BloodSenz range status is calculated strictly from the printed numeric reference bounds.'
          : 'Note: Some parameters show a difference or missing comparison between the laboratory-printed flag and BloodSenz’s numeric range calculation (${flagVsCalculatedDifferences.join('; ')}).',
      disclaimer: ReportInsightsContext.defaultDisclaimer,
    );
  }
}

/// Inspects a confirmed [ValidatedBloodReport] deterministically to surface
/// historical age, % vs absolute count pairs, missing data, and comparability
/// caveats before generating Report Insights.
class ReportInsightsContextAnalyzer {
  const ReportInsightsContextAnalyzer({
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  static const Duration historicalThreshold = Duration(days: 30);

  InsightsPreparationContext analyze(ValidatedBloodReport report) {
    final now = _clock();
    final rawDate = report.extraction.reportDate?.trim();
    final parsedDate = parseReportDate(rawDate);

    final bool isHistorical;
    final String? historicalNotice;
    final String reportDateText;

    if (rawDate == null || rawDate.isEmpty) {
      reportDateText = 'Not readable on report';
      isHistorical = false;
      historicalNotice = null;
    } else {
      reportDateText = rawDate;
      if (parsedDate != null) {
        final age = now.difference(parsedDate);
        if (age > historicalThreshold) {
          isHistorical = true;
          final days = age.inDays;
          final ageLabel = days >= 365
              ? 'over ${(days / 365).floor()} ${(days / 365).floor() == 1 ? 'year' : 'years'} old'
              : days >= 60
                  ? 'about ${(days / 30).round()} months old'
                  : '$days days old';
          historicalNotice =
              'Historical report ($ageLabel): results reflect measurements on $rawDate and may not represent current status.';
        } else {
          isHistorical = false;
          historicalNotice = null;
        }
      } else {
        isHistorical = false;
        historicalNotice = null;
      }
    }

    final uncertainties = <String>[];
    if (rawDate == null || rawDate.isEmpty) {
      uncertainties.add('Report testing date was not readable.');
    }
    if (report.extraction.laboratoryName == null ||
        report.extraction.laboratoryName!.trim().isEmpty) {
      uncertainties.add('Laboratory name was not readable.');
    }

    var usableCount = 0;
    var withinCount = 0;
    var outCount = 0;
    final flagDiffs = <String>[];

    for (final item in report.tests) {
      final t = item.extracted;
      final hasVal = t.value != null ||
          (t.valueText != null && t.valueText!.trim().isNotEmpty);
      if (hasVal) usableCount++;

      if (item.calculatedStatus == CalculatedRangeStatus.withinPrintedRange) {
        withinCount++;
      } else if (item.calculatedStatus ==
              CalculatedRangeStatus.belowPrintedRange ||
          item.calculatedStatus == CalculatedRangeStatus.abovePrintedRange) {
        outCount++;
      }

      if (t.needsVerification) {
        uncertainties.add('${t.testName} was flagged as needing verification.');
      }
      if (t.value == null && t.valueText == null) {
        uncertainties.add('${t.testName} has no readable measured value.');
      }
      if (t.referenceRange == null || !t.referenceRange!.hasBounds) {
        uncertainties.add(
          '${t.testName} has no printed numeric reference range, so BloodSenz did not assume a universal range.',
        );
      }
      if (item.normalization.unitStatus ==
              UnitNormalizationStatus.incompatibleUnit ||
          item.normalization.unitStatus ==
              UnitNormalizationStatus.unsupportedConversion) {
        uncertainties.add(
          '${t.testName} uses unit "${t.unit ?? 'unknown'}" which requires manual review against the printed reference range.',
        );
      }
      if (item.validationWarnings.any((w) => w.contains('conflicts'))) {
        flagDiffs.add(
          '${t.testName}: printed flag "${t.reportedFlag}" vs ${item.calculatedStatusLabel}',
        );
      }
    }

    final pairs = _detectPercentageAbsolutePairs(report.tests);

    return InsightsPreparationContext(
      reportDateText: reportDateText,
      isHistoricalReport: isHistorical,
      historicalNotice: historicalNotice,
      uncertainties: uncertainties,
      percentageAbsolutePairs: pairs,
      flagVsCalculatedDifferences: flagDiffs,
      hasSufficientData: usableCount >= 2,
      usableParameterCount: usableCount,
      outOfRangeCount: outCount,
      withinRangeCount: withinCount,
    );
  }

  static List<String> _detectPercentageAbsolutePairs(
    List<ValidatedLabTest> tests,
  ) {
    const canonicalPairs = <({
      String familyLabel,
      String pctId,
      String absId,
    })>[
      (
        familyLabel: 'Neutrophils',
        pctId: 'cbc_neutrophils_pct',
        absId: 'cbc_neutrophils_abs',
      ),
      (
        familyLabel: 'Lymphocytes',
        pctId: 'cbc_lymphocytes_pct',
        absId: 'cbc_lymphocytes_abs',
      ),
      (
        familyLabel: 'Monocytes',
        pctId: 'cbc_monocytes_pct',
        absId: 'cbc_monocytes_abs',
      ),
      (
        familyLabel: 'Eosinophils',
        pctId: 'cbc_eosinophils_pct',
        absId: 'cbc_eosinophils_abs',
      ),
      (
        familyLabel: 'Basophils',
        pctId: 'cbc_basophils_pct',
        absId: 'cbc_basophils_abs',
      ),
    ];

    final descriptions = <String>[];
    for (final pair in canonicalPairs) {
      final percentItems = tests
          .where((t) => t.normalization.canonicalParameterId == pair.pctId)
          .toList();
      final absoluteItems = tests
          .where((t) => t.normalization.canonicalParameterId == pair.absId)
          .toList();

      if (percentItems.isNotEmpty && absoluteItems.isNotEmpty) {
        final p = percentItems.first;
        final a = absoluteItems.first;
        descriptions.add(
          '${pair.familyLabel}: percentage (${p.extracted.testName}: ${p.calculatedStatusLabel}) paired with absolute count (${a.extracted.testName}: ${a.calculatedStatusLabel})',
        );
      }
    }
    return descriptions;
  }

  /// Parses common ISO, slash, and month-name date formats without throwing.
  static DateTime? parseReportDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final text = raw.trim();

    final iso = DateTime.tryParse(text);
    if (iso != null) return iso;

    final slashMatch =
        RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})$').firstMatch(text);
    if (slashMatch != null) {
      final p1 = int.parse(slashMatch.group(1)!);
      final p2 = int.parse(slashMatch.group(2)!);
      var year = int.parse(slashMatch.group(3)!);
      if (year < 100) year += 2000;

      // Disambiguate DD/MM vs MM/DD conservatively.
      final int day;
      final int month;
      if (p1 > 12) {
        day = p1;
        month = p2;
      } else if (p2 > 12) {
        month = p1;
        day = p2;
      } else {
        day = p1;
        month = p2;
      }
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return DateTime(year, month, day);
      }
    }

    final yearFirstMatch =
        RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})').firstMatch(text);
    if (yearFirstMatch != null) {
      final y = int.parse(yearFirstMatch.group(1)!);
      final m = int.parse(yearFirstMatch.group(2)!);
      final d = int.parse(yearFirstMatch.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }

    return null;
  }
}
