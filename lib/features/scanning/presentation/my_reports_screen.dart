import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_indicator.dart';
import '../../../core/widgets/report_card.dart';
import '../data/report_firestore_service.dart';
import '../domain/parameter_catalog.dart';
import '../domain/report_record.dart';
import 'report_details_screen.dart';

enum ReportDateFilter {
  all('All dates'),
  last7Days('Last 7 days'),
  last30Days('Last 30 days'),
  thisYear('This year');

  const ReportDateFilter(this.label);
  final String label;
}

/// Report History screen with search, date filtering, and empty/error states.
class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({
    super.key,
    this.firestoreService,
    this.reportsStreamOverride,
    this.onNavigateToUpload,
  });

  final ReportFirestoreService? firestoreService;
  final Stream<List<ReportRecord>>? reportsStreamOverride;
  final VoidCallback? onNavigateToUpload;

  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  ReportDateFilter _dateFilter = ReportDateFilter.all;

  late final ReportFirestoreService _firestoreService =
      widget.firestoreService ?? ReportFirestoreService();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ReportRecord> _applyFilters(List<ReportRecord> reports) {
    final now = DateTime.now();
    final q = _query.trim().toLowerCase();

    return reports.where((report) {
      if (_dateFilter != ReportDateFilter.all) {
        final dt = report.effectiveDate;
        if (dt == null) return false;
        final matchesDate = switch (_dateFilter) {
          ReportDateFilter.all => true,
          ReportDateFilter.last7Days =>
            now.difference(dt) <= const Duration(days: 7),
          ReportDateFilter.last30Days =>
            now.difference(dt) <= const Duration(days: 30),
          ReportDateFilter.thisYear => dt.year == now.year,
        };
        if (!matchesDate) return false;
      }

      if (q.isEmpty) return true;
      const catalog = ParameterCatalog();
      final inTitle = report.displayTitle.toLowerCase().contains(q);
      final inFile = report.originalFileName.toLowerCase().contains(q);
      final inLab = (report.laboratoryName ?? '').toLowerCase().contains(q);
      final inTests = report.extractedTests.any((t) {
        if (t.testName.toLowerCase().contains(q)) return true;
        return catalog
            .matchName(t.testName)
            .displayName
            .toLowerCase()
            .contains(q);
      });
      final inConfirmedTests = (report.confirmedTests ?? const []).any((m) {
        final rawName = (m['test_name'] as String?) ?? '';
        final canonName = (m['canonical_display_name'] as String?) ??
            (m['normalized_test_name'] as String?) ??
            '';
        return rawName.toLowerCase().contains(q) ||
            canonName.toLowerCase().contains(q);
      });
      return inTitle || inFile || inLab || inTests || inConfirmedTests;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final stream =
        widget.reportsStreamOverride ?? _firestoreService.watchReports();

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Reports'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          hintText: 'Search by report type, lab, or test name',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: AppColors.textSecondary,
                          ),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: ReportDateFilter.values.map((filter) {
                            final selected = _dateFilter == filter;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FilterChip(
                                label: Text(filter.label),
                                selected: selected,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setState(() => _dateFilter = filter),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: StreamBuilder<List<ReportRecord>>(
                    stream: stream,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: EmptyState(
                            icon: Icons.cloud_off_outlined,
                            isError: true,
                            title: 'Could not load reports',
                            message:
                                'Check your internet connection and Firestore rules, then try again.',
                          ),
                        );
                      }

                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const Padding(
                          padding: EdgeInsets.all(20),
                          child: LoadingIndicator(
                            message: 'Loading your blood reports…',
                          ),
                        );
                      }

                      final allReports = snapshot.data ?? const <ReportRecord>[];
                      if (allReports.isEmpty) {
                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: EmptyState(
                            icon: Icons.folder_open_outlined,
                            title: 'No blood reports yet',
                            message:
                                'Upload a blood report image from the Home tab to extract, verify, and store its structured results.',
                            actionLabel: widget.onNavigateToUpload != null
                                ? 'Go to Home'
                                : null,
                            onAction: widget.onNavigateToUpload,
                          ),
                        );
                      }

                      final filtered = _applyFilters(allReports);
                      if (filtered.isEmpty) {
                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: EmptyState(
                            icon: Icons.search_off_rounded,
                            title: 'No matching reports',
                            message:
                                'Try clearing your search query or choosing a wider date filter.',
                            actionLabel: 'Reset filters',
                            onAction: () {
                              _searchController.clear();
                              setState(() {
                                _query = '';
                                _dateFilter = ReportDateFilter.all;
                              });
                            },
                          ),
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                        itemCount: filtered.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Text(
                              '${filtered.length} ${filtered.length == 1 ? 'report' : 'reports'}',
                              style: AppTextStyles.caption,
                            );
                          }
                          final record = filtered[index - 1];
                          return ReportCard(
                            title: record.displayTitle,
                            laboratoryName: record.laboratoryName,
                            dateLabel: record.displayDateLabel,
                            parameterCount: record.parameterCount,
                            isConfirmed: record.isConfirmed,
                            hasExplanation: record.hasExplanation,
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => ReportDetailsScreen(
                                    record: record,
                                    firestoreService: widget.firestoreService,
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
