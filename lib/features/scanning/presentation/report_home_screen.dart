import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/bloodsenz_logo.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_indicator.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/report_card.dart';
import '../../../core/widgets/secondary_button.dart';
import '../../../core/widgets/section_header.dart';
import '../../profile/presentation/profile_screen.dart';
import '../data/gemini_explanation_service.dart';
import '../data/gemini_vision_extraction_service.dart';
import '../data/image_report_validator.dart';
import '../data/lab_result_validator.dart';
import '../data/local_report_storage_service.dart';
import '../data/report_firestore_service.dart';
import '../domain/blood_report_extraction.dart';
import '../domain/report_insights.dart';
import '../domain/report_insights_service.dart';
import '../domain/report_record.dart';
import 'report_details_screen.dart';
import 'widgets/parameter_card.dart';
import 'widgets/report_insights_view.dart';

class ReportHomeScreen extends StatefulWidget {
  const ReportHomeScreen({
    super.key,
    this.visionExtractor,
    this.explanationService,
    this.firestoreService,
    this.localStorage,
    this.validator = const ImageReportValidator(),
    this.resultValidator = const LabResultValidator(),
    this.imagePathPicker,
    this.imagePreviewBuilder,
    this.currentUidOverride,
    this.userEmailOverride,
    this.reportsStreamOverride,
    this.onOpenReportsTab,
    this.onOpenProfileTab,
  });

  final GeminiVisionExtractionService? visionExtractor;
  final ReportInsightsService? explanationService;
  final ReportFirestoreService? firestoreService;
  final LocalReportStorageService? localStorage;
  final ImageReportValidator validator;
  final LabResultValidator resultValidator;
  final Future<String?> Function(ImageSource source)? imagePathPicker;
  final Widget Function(StoredLocalReport report)? imagePreviewBuilder;
  final String? currentUidOverride;
  final String? userEmailOverride;
  final Stream<List<ReportRecord>>? reportsStreamOverride;
  final VoidCallback? onOpenReportsTab;
  final VoidCallback? onOpenProfileTab;

  @override
  State<ReportHomeScreen> createState() => _ReportHomeScreenState();
}

class _ReportHomeScreenState extends State<ReportHomeScreen> {
  final _picker = ImagePicker();

  late final LocalReportStorageService _localStorage =
      widget.localStorage ?? LocalReportStorageService();
  late final GeminiVisionExtractionService _visionExtractor =
      widget.visionExtractor ?? GeminiVisionExtractionService();
  late final ReportFirestoreService _firestoreService =
      widget.firestoreService ?? ReportFirestoreService();
  late final ReportInsightsService _insightsService =
      widget.explanationService ?? GeminiExplanationService();

  bool _busy = false;
  String? _statusMessage;
  String? _error;
  String? _syncWarning;
  String? _modelNotice;

  ValidatedImageReport? _selectedImage;
  StoredLocalReport? _storedReport;
  ValidatedBloodReport? _validatedReport;
  bool _firestoreExtractedSaved = false;

  bool _insightsBusy = false;
  String? _insightsStatusMessage;
  ReportInsights? _insights;
  String? _insightsError;

  String? get _activeUid =>
      widget.currentUidOverride ?? FirebaseAuth.instance.currentUser?.uid;

  String get _activeEmail =>
      widget.userEmailOverride ??
      FirebaseAuth.instance.currentUser?.email ??
      'Signed in';

  String? get _activeDisplayName => widget.currentUidOverride != null
      ? null
      : FirebaseAuth.instance.currentUser?.displayName;

  Stream<List<ReportRecord>> get _reportsStream {
    if (widget.reportsStreamOverride != null) {
      return widget.reportsStreamOverride!;
    }
    if (widget.currentUidOverride != null && widget.firestoreService == null) {
      return Stream.value(const <ReportRecord>[]);
    }
    return _firestoreService.watchReports();
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    final prefix = hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';
    final display = _activeDisplayName?.trim();
    if (display != null && display.isNotEmpty) {
      return '$prefix, ${display.split(' ').first}';
    }
    final email = _activeEmail;
    if (email.contains('@')) {
      return '$prefix, ${email.split('@').first}';
    }
    return prefix;
  }

  String _avatarInitial() {
    final source = _activeDisplayName?.trim().isNotEmpty == true
        ? _activeDisplayName!.trim()
        : _activeEmail.trim();
    return source.isEmpty ? 'B' : source[0].toUpperCase();
  }

  Future<void> _pickAndAnalyzeImage(ImageSource source) async {
    final uid = _activeUid;
    if (uid == null) {
      setState(() => _error = 'Please sign in before scanning a report.');
      return;
    }

    try {
      final String? pickedPath;
      if (widget.imagePathPicker != null) {
        pickedPath = await widget.imagePathPicker!(source);
      } else {
        final picked = await _picker.pickImage(source: source, imageQuality: 95);
        pickedPath = picked?.path;
      }
      if (pickedPath == null) return;

      final validated = await widget.validator.validateFilePath(pickedPath);
      if (!mounted) return;

      final consented = await _confirmAnalysisConsent(validated);
      if (!consented || !mounted) return;

      setState(() {
        _busy = true;
        _statusMessage = 'Saving original image in private device storage…';
        _error = null;
        _syncWarning = null;
        _modelNotice = null;
        _insightsError = null;
        _insights = null;
        _selectedImage = validated;
        _storedReport = null;
        _validatedReport = null;
        _firestoreExtractedSaved = false;
      });

      final localReport = await _localStorage.saveOriginalImage(
        uid: uid,
        image: validated,
        temporarySourcePath: pickedPath,
      );
      if (!mounted) return;

      setState(() {
        _storedReport = localReport;
      });

      await _runVisionExtraction(validated, localReport);
    } on ImageValidationException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _statusMessage = null;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not prepare this report image. ($e)';
          _statusMessage = null;
          _busy = false;
        });
      }
    }
  }

  Future<void> _retryVisionAnalysis() async {
    final image = _selectedImage;
    final localReport = _storedReport;
    if (image == null || localReport == null || _busy) return;

    setState(() {
      _busy = true;
      _error = null;
      _syncWarning = null;
      _modelNotice = null;
      _insightsError = null;
      _insights = null;
    });

    await _runVisionExtraction(image, localReport);
  }

  Future<void> _runVisionExtraction(
    ValidatedImageReport image,
    StoredLocalReport localReport,
  ) async {
    try {
      if (mounted) {
        setState(() {
          _statusMessage = 'Analyzing your blood report image…';
        });
      }

      final outcome = await _visionExtractor.extractReport(
        image,
        onFallbackStarted: () {
          if (mounted) {
            setState(() {
              _statusMessage = 'Trying an alternative analysis route...';
            });
          }
        },
      );
      if (!mounted) return;

      final validatedReport = widget.resultValidator.validate(
        outcome.extraction,
      );

      String? syncWarning;
      var savedToFirestore = _firestoreExtractedSaved;
      if (!savedToFirestore && widget.currentUidOverride == null) {
        try {
          await _firestoreService.saveExtractedReport(
            localReport: localReport,
            extraction: outcome.extraction,
          );
          savedToFirestore = true;
        } on FirebaseException catch (e) {
          syncWarning =
              'Extracted results are shown below, but saving to Cloud Firestore failed (${e.code}). Check connectivity and Firestore rules.';
        }
      }

      if (!mounted) return;
      final notice = outcome.usedFallbackModel
          ? 'Report extraction completed via an alternative analysis route.'
          : null;

      setState(() {
        _validatedReport = validatedReport;
        _firestoreExtractedSaved = savedToFirestore;
        _syncWarning = syncWarning;
        _modelNotice = notice;
        _statusMessage = null;
      });
    } on VisionExtractionException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _statusMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not analyze this report image. ($e)';
          _statusMessage = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<bool> _confirmAnalysisConsent(ValidatedImageReport image) async {
    final sizeMb = (image.sizeBytes / (1024 * 1024)).toStringAsFixed(2);
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Analyze blood report image?'),
        content: Text(
          'BloodSenz will process this ${image.mimeType == 'image/png' ? 'PNG' : 'JPG'} image ($sizeMb MB) using its automated cloud analysis service to extract your blood test table.\n\n'
          '• The original image stays in app-private storage on your device and is never uploaded to cloud file storage.\n'
          '• Extracted values and metadata are stored in your private BloodSenz account.\n'
          '• This tool is informational only, not a diagnosis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Agree & Analyze'),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _toggleRowConfirmation(int index, bool confirmed) {
    final current = _validatedReport;
    if (current == null) return;
    final updated = List<ValidatedLabTest>.from(current.tests);
    updated[index] = updated[index].copyWith(isConfirmedByUser: confirmed);
    setState(() {
      _validatedReport = ValidatedBloodReport(
        extraction: current.extraction,
        tests: updated,
      );
      _insights = null;
    });
  }

  Future<void> _confirmAllRows() async {
    final current = _validatedReport;
    if (current == null || current.tests.isEmpty) return;

    final updatedReport = ValidatedBloodReport(
      extraction: current.extraction,
      tests: current.tests
          .map((t) => t.copyWith(isConfirmedByUser: true))
          .toList(),
    );

    setState(() {
      _validatedReport = updatedReport;
    });

    final reportId = _storedReport?.reportId;
    if (reportId != null &&
        _firestoreExtractedSaved &&
        widget.currentUidOverride == null) {
      try {
        await _firestoreService.saveConfirmedReport(
          reportId: reportId,
          report: updatedReport,
        );
      } on FirebaseException catch (e) {
        if (mounted) {
          setState(() {
            _syncWarning =
                'Confirmed locally, but Firestore sync failed (${e.code}).';
          });
        }
      }
    }
  }

  Future<void> _editTestRow(int index) async {
    final current = _validatedReport;
    if (current == null) return;
    final edited = await showEditParameterDialog(
      context,
      current.tests[index].extracted,
    );
    if (edited == null || !mounted) return;

    final updatedList = List<ValidatedLabTest>.from(current.tests);
    // Reset confirmation on the edited parameter and preserve all other rows.
    updatedList[index] = widget.resultValidator
        .validateSingleTest(edited)
        .copyWith(isConfirmedByUser: false);

    final revalidated = widget.resultValidator.revalidateTests(updatedList);

    setState(() {
      _validatedReport = ValidatedBloodReport(
        extraction: BloodReportExtraction(
          reportType: current.extraction.reportType,
          laboratoryName: current.extraction.laboratoryName,
          reportDate: current.extraction.reportDate,
          patientInfo: current.extraction.patientInfo,
          tests: revalidated.map((t) => t.extracted).toList(),
          modelId: current.extraction.modelId,
        ),
        tests: revalidated,
      );
      _insights = null;
    });
  }

  Future<void> _generateInsights() async {
    final report = _validatedReport;
    if (report == null || report.tests.isEmpty || !report.allTestsConfirmed) {
      return;
    }

    final consent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Generate Report Insights?'),
        content: const Text(
          'BloodSenz will analyze your confirmed test names, values, units, and laboratory reference ranges to highlight patterns and doctor-discussion points. This is not a medical diagnosis.',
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
    if (consent != true || !mounted) return;

    setState(() {
      _insightsBusy = true;
      _insightsStatusMessage = 'Generating Report Insights…';
      _insightsError = null;
      _insights = null;
    });
    try {
      final insights = await _insightsService.generateInsights(
        report,
        onFallbackStarted: () {
          if (mounted) {
            setState(() {
              _insightsStatusMessage =
                  'Trying an alternative analysis route...';
            });
          }
        },
      );
      final reportId = _storedReport?.reportId;
      if (reportId != null &&
          _firestoreExtractedSaved &&
          widget.currentUidOverride == null) {
        try {
          await _firestoreService.saveConfirmedReport(
            reportId: reportId,
            report: report,
          );
          await _firestoreService.saveExplanation(
            reportId: reportId,
            explanation: insights.toStorageString(),
          );
        } on FirebaseException catch (e) {
          if (mounted) {
            setState(() {
              _syncWarning =
                  'Report Insights generated, but Firestore update failed (${e.code}).';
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
              'Could not generate Report Insights right now. Check your internet connection and try again. Details: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _insightsBusy = false);
      }
    }
  }

  void _openProfile() {
    if (widget.onOpenProfileTab != null) {
      widget.onOpenProfileTab!();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
  }

  void _openReportDetails(ReportRecord record) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReportDetailsScreen(
          record: record,
          firestoreService: widget.firestoreService,
          explanationService: widget.explanationService,
          localStorage: widget.localStorage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final validatedReport = _validatedReport;
    final extraction = validatedReport?.extraction;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: StreamBuilder<List<ReportRecord>>(
              stream: _reportsStream,
              builder: (context, snapshot) {
                final reports = snapshot.data ?? const <ReportRecord>[];
                return ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    _buildTopHeader(),
                    const SizedBox(height: 18),
                    Text(_greetingText(), style: AppTextStyles.display),
                    const SizedBox(height: 4),
                    const Text(
                      'Upload a blood report image for automated extraction and guided verification.',
                      style: AppTextStyles.bodyMuted,
                    ),
                    const SizedBox(height: 18),
                    _buildStatsRow(reports),
                    const SizedBox(height: 18),
                    _buildUploadCard(),
                    if (_busy) ...[
                      const SizedBox(height: 16),
                      LoadingIndicator(
                        message:
                            _statusMessage ?? 'Processing report image…',
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      _buildErrorCard(),
                    ],
                    if (_modelNotice != null) ...[
                      const SizedBox(height: 12),
                      _noticeCard(
                        message: _modelNotice!,
                        bg: AppColors.primaryTealSoft,
                        border: AppColors.primaryTealBorder,
                        fg: AppColors.primaryTeal,
                      ),
                    ],
                    if (_syncWarning != null) ...[
                      const SizedBox(height: 12),
                      _noticeCard(
                        message: _syncWarning!,
                        bg: AppColors.warningSurface,
                        border: AppColors.warningBorder,
                        fg: AppColors.warningText,
                      ),
                    ],
                    if (_storedReport != null) ...[
                      const SizedBox(height: 18),
                      _buildStoredPreviewCard(_storedReport!),
                    ],
                    if (validatedReport != null && extraction != null) ...[
                      const SizedBox(height: 22),
                      _buildActiveExtractionSection(
                        validatedReport,
                        extraction,
                      ),
                    ],
                    const SizedBox(height: 24),
                    SectionHeader(
                      title: 'Recent reports',
                      actionLabel:
                          reports.isNotEmpty && widget.onOpenReportsTab != null
                              ? 'See all'
                              : null,
                      onAction: widget.onOpenReportsTab,
                    ),
                    const SizedBox(height: 10),
                    _buildRecentReports(snapshot, reports),
                    const SizedBox(height: 20),
                    _noticeCard(
                      message:
                          'Important: BloodSenz is an informational application, not a diagnostic tool. Verify every extracted value against the original report and consult a qualified healthcare professional.',
                      bg: AppColors.surface,
                      border: AppColors.border,
                      fg: AppColors.textSecondary,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const BloodSenzLogo(compact: true),
        InkWell(
          onTap: _openProfile,
          borderRadius: BorderRadius.circular(20),
          child: Tooltip(
            message: 'Profile & account',
            child: CircleAvatar(
              radius: 19,
              backgroundColor: AppColors.primaryTealSoft,
              child: Text(
                _avatarInitial(),
                style: AppTextStyles.label.copyWith(
                  color: AppColors.primaryTeal,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatsRow(List<ReportRecord> reports) {
    final total = reports.length;
    final confirmed = reports.where((r) => r.isConfirmed).length;
    final insightsCount = reports.where((r) => r.hasExplanation).length;

    return Row(
      children: [
        Expanded(child: _statTile('Reports', '$total', Icons.folder_outlined)),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            'Confirmed',
            '$confirmed',
            Icons.verified_outlined,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            'Insights',
            '$insightsCount',
            Icons.insights_outlined,
          ),
        ),
      ],
    );
  }

  Widget _statTile(String label, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.primaryTeal),
          const SizedBox(height: 8),
          Text(value, style: AppTextStyles.pageTitle),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyles.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildUploadCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primaryTealSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.upload_file_rounded,
                  color: AppColors.primaryTeal,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Analyze a blood report', style: AppTextStyles.sectionTitle),
                    SizedBox(height: 2),
                    Text(
                      'JPG or PNG up to 14 MB • Stored privately on device',
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 340) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PrimaryButton(
                      label: 'Capture image',
                      icon: Icons.document_scanner_outlined,
                      onPressed: _busy
                          ? null
                          : () => _pickAndAnalyzeImage(ImageSource.camera),
                    ),
                    const SizedBox(height: 10),
                    SecondaryButton(
                      label: 'Choose JPG/PNG',
                      icon: Icons.photo_library_outlined,
                      onPressed: _busy
                          ? null
                          : () => _pickAndAnalyzeImage(ImageSource.gallery),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      label: 'Capture image',
                      icon: Icons.document_scanner_outlined,
                      onPressed: _busy
                          ? null
                          : () => _pickAndAnalyzeImage(ImageSource.camera),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SecondaryButton(
                      label: 'Choose JPG/PNG',
                      icon: Icons.photo_library_outlined,
                      onPressed: _busy
                          ? null
                          : () => _pickAndAnalyzeImage(ImageSource.gallery),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.dangerSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.dangerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _error!,
            style: AppTextStyles.body.copyWith(color: AppColors.dangerText),
          ),
          if (_selectedImage != null && _storedReport != null && !_busy) ...[
            const SizedBox(height: 12),
            PrimaryButton(
              label: 'Retry Analysis',
              icon: Icons.refresh_rounded,
              onPressed: _retryVisionAnalysis,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStoredPreviewCard(StoredLocalReport report) {
    return Container(
      padding: const EdgeInsets.all(14),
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
            child: widget.imagePreviewBuilder != null
                ? widget.imagePreviewBuilder!(report)
                : Image.file(
                    File(report.filePath),
                    height: 220,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Container(
                      height: 120,
                      alignment: Alignment.center,
                      color: AppColors.surfaceMuted,
                      child: Text(report.localFileName),
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text(
            'Saved privately on device: ${report.localFileName}',
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveExtractionSection(
    ValidatedBloodReport validatedReport,
    BloodReportExtraction extraction,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Review & confirm extraction',
          subtitle:
              'Confirmed ${validatedReport.confirmedCount} of ${validatedReport.tests.length} tests',
          actionLabel:
              validatedReport.tests.isNotEmpty && !validatedReport.allTestsConfirmed
                  ? 'Confirm all'
                  : null,
          onAction: _confirmAllRows,
        ),
        const SizedBox(height: 10),
        _metadataCard(extraction),
        const SizedBox(height: 10),
        if (validatedReport.hasAnyVerificationRequired) ...[
          _noticeCard(
            message:
                'Extracted values are unconfirmed. Review and edit any uncertain values against your original report before generating Report Insights.',
            bg: AppColors.warningSurface,
            border: AppColors.warningBorder,
            fg: AppColors.warningText,
          ),
          const SizedBox(height: 10),
        ],
        if (validatedReport.tests.isEmpty)
          const EmptyState(
            icon: Icons.document_scanner_outlined,
            title: 'No parameters extracted',
            message:
                'No blood test rows could be confidently extracted from this image. Try a sharper, uncropped photo.',
          )
        else
          ...List.generate(
            validatedReport.tests.length,
            (index) => ParameterCard(
              item: validatedReport.tests[index],
              onToggleConfirm: (v) => _toggleRowConfirmation(index, v),
              onEdit: () => _editTestRow(index),
            ),
          ),
        const SizedBox(height: 8),
        PrimaryButton(
          label: _insightsBusy
              ? (_insightsStatusMessage ?? 'Generating Report Insights…')
              : validatedReport.allTestsConfirmed
                  ? 'Generate Report Insights'
                  : 'Confirm all rows above to enable Report Insights',
          icon: Icons.insights_outlined,
          isLoading: _insightsBusy,
          onPressed:
              validatedReport.allTestsConfirmed ? _generateInsights : null,
        ),
        if (_insightsError != null) ...[
          const SizedBox(height: 8),
          Text(
            _insightsError!,
            style: AppTextStyles.caption.copyWith(color: AppColors.dangerText),
          ),
        ],
        if (_insights != null) ...[
          const SizedBox(height: 16),
          const SectionHeader(
            title: 'Report Insights',
            subtitle: 'Pattern interpretation from your confirmed results',
          ),
          const SizedBox(height: 10),
          ReportInsightsView(insights: _insights!),
        ],
      ],
    );
  }

  Widget _metadataCard(BloodReportExtraction extraction) {
    final details = <String>[
      if (extraction.reportType != null) 'Type: ${extraction.reportType}',
      if (extraction.laboratoryName != null) 'Lab: ${extraction.laboratoryName}',
      if (extraction.reportDate != null) 'Date: ${extraction.reportDate}',
      if (extraction.patientInfo?.age != null)
        'Age: ${extraction.patientInfo!.age}',
      if (extraction.patientInfo?.sex != null)
        'Sex: ${extraction.patientInfo!.sex}',
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: details.isEmpty
          ? const Text(
              'Report header metadata could not be read.',
              style: AppTextStyles.caption,
            )
          : Wrap(
              spacing: 12,
              runSpacing: 6,
              children: details
                  .map((d) => Text(d, style: AppTextStyles.caption))
                  .toList(),
            ),
    );
  }

  Widget _buildRecentReports(
    AsyncSnapshot<List<ReportRecord>> snapshot,
    List<ReportRecord> reports,
  ) {
    if (snapshot.hasError) {
      return const EmptyState(
        icon: Icons.cloud_off_outlined,
        isError: true,
        title: 'Could not load recent reports',
        message: 'Check Firestore connectivity and security rules.',
      );
    }

    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return const LoadingIndicator(message: 'Loading recent reports…');
    }

    if (reports.isEmpty) {
      return const EmptyState(
        icon: Icons.history_outlined,
        title: 'No saved reports yet',
        message: 'Analyzed reports will appear here for quick review.',
      );
    }

    final recent = reports.take(3).toList();
    return Column(
      children: recent
          .map(
            (record) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ReportCard(
                title: record.displayTitle,
                laboratoryName: record.laboratoryName,
                dateLabel: record.displayDateLabel,
                parameterCount: record.parameterCount,
                isConfirmed: record.isConfirmed,
                hasExplanation: record.hasExplanation,
                onTap: () => _openReportDetails(record),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _noticeCard({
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
      child: Text(
        message,
        style: AppTextStyles.caption.copyWith(color: fg),
      ),
    );
  }
}
