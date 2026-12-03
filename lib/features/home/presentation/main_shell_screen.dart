import 'package:flutter/material.dart';

import '../../../core/widgets/custom_bottom_navigation_bar.dart';
import '../../profile/presentation/profile_screen.dart';
import '../../scanning/domain/report_record.dart';
import '../../scanning/presentation/my_reports_screen.dart';
import '../../scanning/presentation/report_home_screen.dart';

/// Authenticated top-level navigation shell across Home, My Reports, and Profile.
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({
    super.key,
    this.initialIndex = 0,
    this.reportsStreamOverride,
    this.userSummaryOverride,
    this.currentUidOverride,
    this.userEmailOverride,
  });

  final int initialIndex;
  final Stream<List<ReportRecord>>? reportsStreamOverride;
  final ProfileUserSummary? userSummaryOverride;
  final String? currentUidOverride;
  final String? userEmailOverride;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  late int _currentIndex = widget.initialIndex;
  late final Stream<List<ReportRecord>>? _sharedReportsStream =
      widget.reportsStreamOverride == null
          ? null
          : widget.reportsStreamOverride!.isBroadcast
              ? widget.reportsStreamOverride
              : widget.reportsStreamOverride!.asBroadcastStream();

  void _selectTab(int index) {
    if (_currentIndex == index) return;
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          ReportHomeScreen(
            currentUidOverride: widget.currentUidOverride,
            userEmailOverride: widget.userEmailOverride,
            reportsStreamOverride: _sharedReportsStream,
            onOpenReportsTab: () => _selectTab(1),
            onOpenProfileTab: () => _selectTab(2),
          ),
          MyReportsScreen(
            reportsStreamOverride: _sharedReportsStream,
            onNavigateToUpload: () => _selectTab(0),
          ),
          ProfileScreen(
            userSummaryOverride: widget.userSummaryOverride,
          ),
        ],
      ),
      bottomNavigationBar: CustomBottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _selectTab,
      ),
    );
  }
}
