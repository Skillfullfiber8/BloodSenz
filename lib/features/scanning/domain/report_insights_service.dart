import '../data/lab_result_validator.dart';
import 'report_insights.dart';

/// Provider-agnostic interface for generating BloodSenz Report Insights from
/// confirmed, deterministically validated blood report data.
abstract interface class ReportInsightsService {
  Future<ReportInsights> generateInsights(
    ValidatedBloodReport report, {
    void Function()? onFallbackStarted,
  });
}
