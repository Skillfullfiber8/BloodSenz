import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

import 'image_report_validator.dart';

/// Metadata for an original report file stored in app-private local storage.
class StoredLocalReport {
  const StoredLocalReport({
    required this.reportId,
    required this.filePath,
    required this.relativePath,
    required this.localFileName,
    required this.originalFileName,
    required this.mimeType,
    required this.sizeBytes,
  });

  final String reportId;
  final String filePath;
  final String relativePath;
  final String localFileName;
  final String originalFileName;
  final String mimeType;
  final int sizeBytes;
}

/// Persists original report files in app-private local storage only.
///
/// Never uploads original medical documents to Firebase Storage.
class LocalReportStorageService {
  LocalReportStorageService({
    Future<Directory> Function()? baseDirectoryProvider,
  }) : _baseDirectoryProvider =
            baseDirectoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _baseDirectoryProvider;

  Future<StoredLocalReport> saveOriginalImage({
    required String uid,
    required ValidatedImageReport image,
    String? temporarySourcePath,
  }) async {
    final baseDir = await _baseDirectoryProvider();
    final reportId = _newId();
    final safeUid = _sanitizeSegment(uid);
    final safeOriginal = _sanitizeFileName(image.fileName);
    final ext = image.mimeType == 'image/png' ? 'png' : 'jpg';
    final localFileName = safeOriginal.toLowerCase().endsWith('.$ext') ||
            (ext == 'jpg' && safeOriginal.toLowerCase().endsWith('.jpeg'))
        ? safeOriginal
        : '${safeOriginal}_$reportId.$ext';

    final relativeDir = 'bloodsenz_reports/$safeUid/$reportId';
    final relativePath = '$relativeDir/$localFileName';

    final targetDir = Directory(
      '${baseDir.path}${Platform.pathSeparator}bloodsenz_reports'
      '${Platform.pathSeparator}$safeUid'
      '${Platform.pathSeparator}$reportId',
    );
    await targetDir.create(recursive: true);

    final targetFile = File(
      '${targetDir.path}${Platform.pathSeparator}$localFileName',
    );
    await targetFile.writeAsBytes(image.bytes, flush: true);

    if (temporarySourcePath != null &&
        temporarySourcePath.isNotEmpty &&
        temporarySourcePath != targetFile.path) {
      await _deleteIfTemporary(temporarySourcePath, baseDir.path);
    }

    return StoredLocalReport(
      reportId: reportId,
      filePath: targetFile.path,
      relativePath: relativePath,
      localFileName: localFileName,
      originalFileName: image.fileName,
      mimeType: image.mimeType,
      sizeBytes: image.sizeBytes,
    );
  }

  Future<String?> resolveExistingFilePath(String? relativePath) async {
    if (relativePath == null || relativePath.trim().isEmpty) return null;
    final baseDir = await _baseDirectoryProvider();
    final normalized =
        relativePath.replaceAll('/', Platform.pathSeparator);
    final candidate = File('${baseDir.path}${Platform.pathSeparator}$normalized');
    if (await candidate.exists()) {
      return candidate.path;
    }
    return null;
  }

  Future<void> deleteLocalReport(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
    final parent = file.parent;
    if (await parent.exists() && await parent.list().isEmpty) {
      await parent.delete();
    }
  }

  Future<void> _deleteIfTemporary(
    String sourcePath,
    String appDocsPath,
  ) async {
    // Only remove picker cache copies outside our persistent documents root.
    if (sourcePath.startsWith(appDocsPath)) return;
    try {
      final tempFile = File(sourcePath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    } catch (_) {
      // Best-effort cleanup of OS-provided picker cache file.
    }
  }

  static String _sanitizeSegment(String input) {
    final cleaned = input.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'user' : cleaned;
  }

  static String _sanitizeFileName(String input) {
    final cleaned = input.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (cleaned.isEmpty) return 'report';
    return cleaned.length > 100 ? cleaned.substring(cleaned.length - 100) : cleaned;
  }

  static String _newId() {
    final random = Random.secure();
    return List.generate(24, (_) => random.nextInt(16).toRadixString(16)).join();
  }
}
