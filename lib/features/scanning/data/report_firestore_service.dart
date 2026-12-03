import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../domain/blood_report_extraction.dart';
import '../domain/report_record.dart';
import 'lab_result_validator.dart';
import 'local_report_storage_service.dart';

/// Persists structured report metadata, extracted results, confirmed results,
/// and Gemini explanations in Cloud Firestore under
/// `users/{uid}/reports/{reportId}`.
///
/// Original report images remain exclusively in app-private local storage and
/// are never uploaded to Firebase Storage.
class ReportFirestoreService {
  ReportFirestoreService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _injectedFirestore = firestore,
        _injectedAuth = auth;

  final FirebaseFirestore? _injectedFirestore;
  final FirebaseAuth? _injectedAuth;

  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _injectedAuth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> _reportsFor(String uid) =>
      _firestore.collection('users').doc(uid).collection('reports');

  Future<String> saveExtractedReport({
    required StoredLocalReport localReport,
    required BloodReportExtraction extraction,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Please sign in before saving report results.');
    }

    final docRef = _reportsFor(user.uid).doc(localReport.reportId);
    await docRef.set({
      'id': localReport.reportId,
      'ownerUid': user.uid,
      'localFileName': localReport.localFileName,
      'localRelativePath': localReport.relativePath,
      'originalFileName': localReport.originalFileName,
      'contentType': localReport.mimeType,
      'sizeBytes': localReport.sizeBytes,
      'modelId': extraction.modelId,
      'status': 'extracted',
      'reportType': extraction.reportType,
      'laboratoryName': extraction.laboratoryName,
      'reportDate': extraction.reportDate,
      'patientInfo': extraction.patientInfo?.toJson(),
      'extractedTests': extraction.tests.map((t) => t.toJson()).toList(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return localReport.reportId;
  }

  Future<void> saveConfirmedReport({
    required String reportId,
    required ValidatedBloodReport report,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Please sign in before confirming report results.');
    }

    await _reportsFor(user.uid).doc(reportId).update({
      'confirmedTests': report.tests.map((t) => t.toConfirmedJson()).toList(),
      'status': 'confirmed',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> saveExplanation({
    required String reportId,
    required String explanation,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Please sign in before updating report results.');
    }

    await _reportsFor(user.uid).doc(reportId).update({
      'aiExplanation': explanation,
      'status': 'explained',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<ReportRecord>> watchReports() {
    final user = _auth.currentUser;
    if (user == null) {
      return Stream.value(const <ReportRecord>[]);
    }

    return _reportsFor(user.uid)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => ReportRecord.fromMap(doc.id, doc.data()))
            .toList());
  }

  Future<void> deleteReport(String reportId) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Please sign in before deleting report results.');
    }
    await _reportsFor(user.uid).doc(reportId).delete();
  }
}
