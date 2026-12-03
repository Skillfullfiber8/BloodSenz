import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_indicator.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/gemini_explanation_service.dart';
import '../data/lab_result_validator.dart';
import '../data/local_report_storage_service.dart';
import '../data/report_firestore_service.dart';
import '../domain/blood_report_extraction.dart';
import '../domain/report_insights.dart';
import '../domain/report_insights_service.dart';
import '../domain/report_record.dart';
import 'widgets/parameter_card.dart';
import 'widgets/report_insights_view.dart';

/// Detailed clinical view of a single blood report: metadata, Report Insights,
/// extracted parameters, confirmation controls, and original report preview.
class ReportDetailsScreen extends StatefulWidget {
  const ReportDetailsScreen({
    super.key,
    required this.record,
    this.firestoreService,
    this.explanationService,
    this.localStorage,
    this.validator = const LabResultValidator(),
    this.imagePreviewBuilder,
    this.skipFirestoreSync = false,
  });

  final ReportRecord record;
  final ReportFirestoreService? firestoreService;
  final ReportInsightsService? explanationService;
  final LocalReportStorageService? localStorage;
  final LabResultValidator validator;
  final Widget Function(String? resolvedPath)? imagePreviewBuilder;
  final bool skipFirestoreSync;

  @override
  State<ReportDetailsScreen> createState() => _ReportDetailsScreenState();
}

class _ReportDetailsScreenState extends State<ReportDetailsScreen> {
  late final ReportFirestoreService _firestoreService =
      widget.firestoreService ?? ReportFirestoreService();
  late final ReportInsightsService _insightsService =
      widget.explanationService ?? GeminiExplanationService();
  late final LocalReportStorageService _localStorage =
      widget.localStorage ?? LocalReportStorageService();

  late ValidatedBloodReport _validatedReport;
  ReportInsights? _insights;
  String? _resolvedLocalPath;
  bool _loadingPreview = true;
  bool _insightsBusy = false;
  String? _insightsStatusMessage;
  bool _savingConfirm = false;
  String? _insightsError;
  String? _syncNotice;

  @override
  void initState() {
    super.initState();
    _validatedReport = widget.record.toValidatedBloodReport(widget.validator);
    _insights = widget.record.parseStoredInsights(widget.validator);
    _loadLocalPreview();
  }

  Future<void> _loadLocalPreview() async {
    if (widget.imagePreviewBuilder != null) {
      if (mounted) {
        setState(() => _loadingPreview = false);
      }
      return;
    }

    try {
      final path = await _localStorage.resolveExistingFilePath(
        widget.record.localRelativePath,
      );
      if (mounted) {
        setState(() {
          _resolvedLocalPath = path;
          _loadingPreview = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingPreview = false);
      }
    }
  }

  Future<void> _toggleRowConfirmation(int index, bool confirmed) async {
    final updated = List<ValidatedLabTest>.from(_validatedReport.tests);
    updated[index] = updated[index].copyWith(isConfirmedByUser: confirmed);
    final nextReport = ValidatedBloodReport(
      extraction: _validatedReport.extraction,
      tests: updated,
    );
    setState(() {
      _validatedReport = nextReport;
      _insightsError = null;
    });
    if (nextReport.allTestsConfirmed) {
      await _persistConfirmation(nextReport);
    }
  }

  Future<void> _confirmAllRows() async {
    if (_validatedReport.tests.isEmpty) return;
    final nextReport = ValidatedBloodReport(
      extraction: _validatedReport.extraction,
      tests: _validatedReport.tests
          .map((t) => t.copyWith(isConfirmedByUser: true))
          .toList(),
    );
    setState(() => _validatedReport = nextReport);
    await _persistConfirmation(nextReport);
  }

  Future<void> _editRow(int index) async {
    final current = _validatedReport.tests[index];
    final edited = await showEditParameterDialog(context, current.extracted);
    if (edited == null || !mounted) return;

    final updated = List<ValidatedLabTest>.from(_validatedReport.tests);
    // Reset confirmation on the edited parameter and preserve all other rows.
    updated[index] = widget.validator
        .validateSingleTest(edited)
        .copyWith(isConfirmedByUser: false);

    final revalidated = widget.validator.revalidateTests(updated);

    final nextReport = ValidatedBloodReport(
      extraction: BloodReportExtraction(
        reportType: _validatedReport.extraction.reportType,
        laboratoryName: _validatedReport.extraction.laboratoryName,
        reportDate: _validatedReport.extraction.reportDate,
        patientInfo: _validatedReport.extraction.patientInfo,
        tests: revalidated.map((t) => t.extracted).toList(),
        modelId: _validatedReport.extraction.modelId,
      ),
      tests: revalidated,
    );
    setState(() {
      _validatedReport = nextReport;
      _insights = null;
    });
    if (nextReport.allTestsConfirmed) {
      await _persistConfirmation(nextReport);
    }
  }

  Future<void> _persistConfirmation(ValidatedBloodReport report) async {
    if (widget.skipFirestoreSync) return;
    setState(() {
      _savingConfirm = true;
      _syncNotice = null;
    });
    try {
      await _firestoreService.saveConfirmedReport(
        reportId: widget.record.id,
        report: report,
      );
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() {
          _syncNotice =
              'Confirmed locally, but Cloud Firestore sync failed (${e.code}).';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _savingConfirm = false);
      }
    }
  }

  Future<void> _generateInsights() async {
    if (!_validatedReport.allTestsConfirmed) return;

    final consented = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Generate Report Insights?'),
        content: const Text(
          'BloodSenz will analyze your confirmed test names, values, units, and laboratory reference ranges to highlight patterns and doctor-discussion points. This is informational only and not a medical diagnosis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (consented != true || !mounted) return;

    setState(() {
      _insightsBusy = true;
      _insightsStatusMessage = 'Generating Report Insights…';
      _insightsError = null;
    });

    try {
      final insights = await _insightsService.generateInsights(
        _validatedReport,
        onFallbackStarted: () {
          if (mounted) {
            setState(() {
              _insightsStatusMessage =
                  'Trying an alternative analysis route...';
            });
          }
        },
      );
      if (!widget.skipFirestoreSync) {
        try {
          await _firestoreService.saveConfirmedReport(
            reportId: widget.record.id,
            report: _validatedReport,
          );
          await _firestoreService.saveExplanation(
            reportId: widget.record.id,
            explanation: insights.toStorageString(),
          );
        } on FirebaseException catch (e) {
          if (mounted) {
            setState(() {
              _syncNotice =
                  'Report Insights generated, but Firestore sync failed (${e.code}).';
            });
          }
        }
      }
      if (mounted) {
        setState(() => _insights = insights);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _insightsError =
              'Could not generate Report Insights right now. Check your internet connection and try again. ($e)';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _insightsBusy = false);
      }
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete report?'),
        content: Text(
          'Remove "${widget.record.displayTitle}" from your BloodSenz history and delete its local copy on this device?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      if (!widget.skipFirestoreSync) {
        await _firestoreService.deleteReport(widget.record.id);
      }
      if (_resolvedLocalPath != null) {
        await _localStorage.deleteLocalReport(_resolvedLocalPath!);
      }
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _syncNotice = 'Delete failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final allConfirmed = _validatedReport.allTestsConfirmed;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Report Details'),
        actions: [
          IconButton(
            tooltip: 'Delete report',
            onPressed: _confirmDelete,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                _buildReportInfoCard(record, allConfirmed),
                if (_syncNotice != null) ...[
                  const SizedBox(height: 12),
                  _bannerCard(
                    icon: Icons.cloud_off_outlined,
                    message: _syncNotice!,
                    bg: AppColors.warningSurface,
                    border: AppColors.warningBorder,
                    fg: AppColors.warningText,
                  ),
                ],
                const SizedBox(height: 22),
                const SectionHeader(
                  title: 'Report Insights',
                  subtitle: 'Pattern interpretation for confirmed results only',
                ),
                const SizedBox(height: 10),
                _buildInsightsSection(allConfirmed),
                const SizedBox(height: 22),
                SectionHeader(
                  title: 'Extracted Parameters',
                  subtitle:
                      'Confirmed ${_validatedReport.confirmedCount} of ${_validatedReport.tests.length}',
                  actionLabel:
                      _validatedReport.tests.isNotEmpty && !allConfirmed
                          ? 'Confirm all'
                          : null,
                  onAction: _savingConfirm ? null : _confirmAllRows,
                ),
                const SizedBox(height: 10),
                if (!allConfirmed) ...[
                  _bannerCard(
                    icon: Icons.warning_amber_rounded,
                    message:
                        'Unconfirmed extraction: review each value, unit, and laboratory range against your original report before treating it as confirmed.',
                    bg: AppColors.warningSurface,
                    border: AppColors.warningBorder,
                    fg: AppColors.warningText,
                  ),
                  const SizedBox(height: 12),
                ],
                if (_validatedReport.tests.isEmpty)
                  const EmptyState(
                    icon: Icons.science_outlined,
                    title: 'No parameters recorded',
                    message:
                        'This report does not contain any extracted blood test rows.',
                  )
                else
                  ...List.generate(
                    _validatedReport.tests.length,
                    (index) => ParameterCard(
                      item: _validatedReport.tests[index],
                      onToggleConfirm: (v) => _toggleRowConfirmation(index, v),
                      onEdit: () => _editRow(index),
                    ),
                  ),
                const SizedBox(height: 22),
                const SectionHeader(
                  title: 'Original Report Preview',
                  subtitle: 'Stored privately on this device only',
                ),
                const SizedBox(height: 10),
                _buildOriginalPreview(),
                const SizedBox(height: 20),
                _bannerCard(
                  icon: Icons.info_outline_rounded,
                  message:
                      'BloodSenz is an informational application, not a diagnostic tool. Discuss all laboratory findings with a qualified healthcare professional.',
                  bg: AppColors.surface,
                  border: AppColors.border,
                  fg: AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReportInfoCard(ReportRecord record, bool allConfirmed) {
    final ext = _validatedReport.extraction;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(record.displayTitle, style: AppTextStyles.pageTitle),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusBadge(
                label: allConfirmed ? 'Confirmed by you' : 'Needs verification',
                tone: allConfirmed
                    ? StatusBadgeTone.positive
                    : StatusBadgeTone.warning,
              ),
              StatusBadge(
                label: _insights != null
                    ? 'Insights available'
                    : 'Insights not generated',
                tone: _insights != null
                    ? StatusBadgeTone.info
                    : StatusBadgeTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 12),
          _infoRow('Laboratory', ext.laboratoryName ?? 'Not readable'),
          _infoRow('Report date', record.displayDateLabel),
          _infoRow('Original file', record.originalFileName),
          if (ext.patientInfo?.age != null)
            _infoRow('Printed age', ext.patientInfo!.age!),
          if (ext.patientInfo?.sex != null)
            _infoRow('Printed sex', ext.patientInfo!.sex!),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(label, style: AppTextStyles.caption),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTextStyles.label,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInsightsSection(bool allConfirmed) {
    if (_insights != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportInsightsView(insights: _insights!),
          const SizedBox(height: 12),
          SecondaryButton(
            label: _insightsBusy ? 'Refreshing…' : 'Refresh Report Insights',
            icon: Icons.refresh_rounded,
            onPressed:
                (_insightsBusy || !allConfirmed) ? null : _generateInsights,
          ),
          if (_insightsError != null) ...[
            const SizedBox(height: 10),
            Text(
              _insightsError!,
              style: AppTextStyles.caption.copyWith(color: AppColors.dangerText),
            ),
          ],
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            allConfirmed
                ? 'All parameters are confirmed. Generate Report Insights to explore parameter patterns, relationships, and questions for your doctor.'
                : 'Confirm every parameter row below before generating Report Insights.',
            style: AppTextStyles.bodyMuted,
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: _insightsBusy
                ? (_insightsStatusMessage ?? 'Generating Report Insights…')
                : allConfirmed
                    ? 'Generate Report Insights'
                    : 'Confirm all rows to unlock Report Insights',
            icon: Icons.insights_outlined,
            isLoading: _insightsBusy,
            onPressed: allConfirmed ? _generateInsights : null,
          ),
          if (_insightsError != null) ...[
            const SizedBox(height: 12),
            Text(
              _insightsError!,
              style: AppTextStyles.caption.copyWith(color: AppColors.dangerText),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOriginalPreview() {
    if (_loadingPreview) {
      return const LoadingIndicator(message: 'Loading local preview…');
    }
    if (widget.imagePreviewBuilder != null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: widget.imagePreviewBuilder!(_resolvedLocalPath),
      );
    }
    if (_resolvedLocalPath == null) {
      return EmptyState(
        icon: Icons.image_not_supported_outlined,
        title: 'Local image unavailable on this device',
        message:
            'Original files are kept only on the device where they were scanned (${widget.record.localFileName}).',
      );
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(_resolvedLocalPath!),
              height: 240,
              width: double.infinity,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.record.localFileName,
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }

  Widget _bannerCard({
    required IconData icon,
    required String message,
    required Color bg,
    required Color border,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
