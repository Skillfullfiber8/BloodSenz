import 'package:bloodsenz/core/theme/app_theme.dart';
import 'package:bloodsenz/features/home/presentation/main_shell_screen.dart';
import 'package:bloodsenz/features/profile/presentation/profile_screen.dart';
import 'package:bloodsenz/features/scanning/domain/blood_report_extraction.dart';
import 'package:bloodsenz/features/scanning/domain/report_record.dart';
import 'package:bloodsenz/features/scanning/presentation/my_reports_screen.dart';
import 'package:bloodsenz/features/scanning/presentation/report_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sampleRecords = [
    ReportRecord(
      id: 'rep-1',
      ownerUid: 'uid-1',
      originalFileName: 'cbc_nov.jpg',
      localFileName: 'cbc_nov.jpg',
      localRelativePath: 'bloodsenz_reports/uid-1/rep-1/cbc_nov.jpg',
      contentType: 'image/jpeg',
      sizeBytes: 120000,
      modelId: 'gemini-3.8-flash',
      status: 'explained',
      reportType: 'Complete Blood Count',
      laboratoryName: 'Apex Diagnostics',
      reportDate: '2026-11-20',
      extractedTests: const [
        ExtractedLabTest(
          testName: 'Hemoglobin',
          value: 13.8,
          unit: 'g/dL',
          referenceRange: ReferenceRange(low: 12.0, high: 16.0),
          reportedFlag: 'Normal',
          sourceText: 'Hemoglobin 13.8 g/dL 12.0-16.0',
          confidence: ExtractionConfidence.high,
          needsVerification: false,
        ),
      ],
      confirmedTests: const [
        {
          'test_name': 'Hemoglobin',
          'value': 13.8,
          'unit': 'g/dL',
          'reference_range': {'low': 12.0, 'high': 16.0},
          'reported_flag': 'Normal',
          'confidence': 'high',
          'needs_verification': false,
          'confirmed_by_user': true,
        },
      ],
      aiExplanation: 'Hemoglobin is within the printed laboratory range.',
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
    ),
    ReportRecord(
      id: 'rep-2',
      ownerUid: 'uid-1',
      originalFileName: 'lipid_oct.png',
      localFileName: 'lipid_oct.png',
      contentType: 'image/png',
      sizeBytes: 98000,
      status: 'extracted',
      reportType: 'Lipid Panel',
      laboratoryName: 'City Lab',
      reportDate: '2026-10-05',
      extractedTests: const [
        ExtractedLabTest(
          testName: 'LDL Cholesterol',
          value: 145,
          unit: 'mg/dL',
          referenceRange: ReferenceRange(high: 100),
          reportedFlag: 'High',
          confidence: ExtractionConfidence.medium,
          needsVerification: true,
        ),
      ],
      createdAt: DateTime.now().subtract(const Duration(days: 45)),
    ),
  ];

  const sampleProfile = ProfileUserSummary(
    displayName: 'Aniruddha',
    email: 'aniruddha@example.com',
    uid: 'uid-1234567890',
    providerLabel: 'Google Sign-In',
    emailVerified: true,
  );

  testWidgets(
    'MainShellScreen navigates across Home, My Reports, and Profile on compact phone width',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MainShellScreen(
            currentUidOverride: 'uid-1',
            userEmailOverride: 'aniruddha@example.com',
            reportsStreamOverride: Stream.value(sampleRecords),
            userSummaryOverride: sampleProfile,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Home tab shows logo, stats, upload card, and recent reports.
      expect(find.text('BloodSenz'), findsOneWidget);
      expect(find.text('Analyze a blood report'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Recent reports'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Recent reports'), findsOneWidget);

      // Switch to My Reports tab.
      await tester.tap(find.text('My Reports'));
      await tester.pumpAndSettle();
      expect(find.text('Complete Blood Count'), findsWidgets);
      expect(find.text('Lipid Panel'), findsWidgets);

      // Switch to Profile tab.
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      expect(find.text('Aniruddha'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(AppTheme.appVersion),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(AppTheme.appVersion), findsOneWidget);
    },
  );

  testWidgets('MyReportsScreen supports search, date filter, and empty/error states',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MyReportsScreen(
          reportsStreamOverride: Stream.value(sampleRecords),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 reports'), findsOneWidget);

    // Search for Lipid Panel.
    await tester.enterText(find.byType(TextField), 'Lipid');
    await tester.pumpAndSettle();
    expect(find.text('1 report'), findsOneWidget);
    expect(find.text('Lipid Panel'), findsOneWidget);
    expect(find.text('Complete Blood Count'), findsNothing);

    // Clear search and test Last 7 days filter.
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Complete Blood Count'), findsOneWidget);
    expect(find.text('Lipid Panel'), findsNothing);

    // Error state.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MyReportsScreen(
          reportsStreamOverride: Stream.error(Exception('Firestore unavailable')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load reports'), findsOneWidget);
  });

  testWidgets(
    'ReportDetailsScreen displays metadata, parameter status labels, explanation, and preview',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: ReportDetailsScreen(
            record: sampleRecords[0],
            skipFirestoreSync: true,
            imagePreviewBuilder: (_) => const Text('Mock local image preview'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Complete Blood Count'), findsOneWidget);
      expect(find.text('Confirmed by you'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Hemoglobin is within the printed laboratory range.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Hemoglobin is within the printed laboratory range.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Hemoglobin'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Hemoglobin'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Within printed range'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Within printed range'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Mock local image preview'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Mock local image preview'), findsOneWidget);
    },
  );
}
