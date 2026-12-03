import 'dart:io';
import 'dart:typed_data';

/// Thrown when a selected image does not meet format or payload requirements.
class ImageValidationException implements Exception {
  const ImageValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Validated original image bytes ready for local persistence and Gemini Vision.
class ValidatedImageReport {
  const ValidatedImageReport({
    required this.bytes,
    required this.mimeType,
    required this.fileName,
    required this.sizeBytes,
  });

  final Uint8List bytes;
  final String mimeType;
  final String fileName;
  final int sizeBytes;
}

/// Validates JPG, JPEG, and PNG images before AI transmission.
///
/// Caps raw payload size at 14 MB so base64 encoding plus prompt metadata stay
/// safely below Firebase AI Logic's 20 MB inline request ceiling.
class ImageReportValidator {
  const ImageReportValidator();

  static const int maxRawBytes = 14 * 1024 * 1024;
  static const Set<String> _allowedExtensions = {'jpg', 'jpeg', 'png'};

  Future<ValidatedImageReport> validateFilePath(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ImageValidationException(
        'The selected image file could not be found.',
      );
    }
    final bytes = await file.readAsBytes();
    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : 'report.jpg';
    return validateBytes(bytes: bytes, fileName: fileName);
  }

  ValidatedImageReport validateBytes({
    required Uint8List bytes,
    required String fileName,
  }) {
    if (bytes.isEmpty) {
      throw const ImageValidationException(
        'The selected image file is empty.',
      );
    }

    if (bytes.length > maxRawBytes) {
      throw const ImageValidationException(
        'Image exceeds the 14 MB limit for direct vision analysis. Choose a smaller or less compressed image.',
      );
    }

    if (_looksLikePdf(bytes)) {
      throw const ImageValidationException(
        'PDF documents are not enabled in this stage yet. Please choose a JPG or PNG report image.',
      );
    }

    final detectedMime = _detectImageMimeType(bytes);
    if (detectedMime == null) {
      throw const ImageValidationException(
        'Unsupported file format. Only valid JPG, JPEG, and PNG images are supported.',
      );
    }

    final ext = _extractExtension(fileName);
    if (ext != null && !_allowedExtensions.contains(ext)) {
      if (ext == 'pdf') {
        throw const ImageValidationException(
          'PDF documents are not enabled in this stage yet. Please choose a JPG or PNG report image.',
        );
      }
      throw const ImageValidationException(
        'Unsupported file extension. Please choose a JPG, JPEG, or PNG image.',
      );
    }

    return ValidatedImageReport(
      bytes: bytes,
      mimeType: detectedMime,
      fileName: fileName,
      sizeBytes: bytes.length,
    );
  }

  static String? _detectImageMimeType(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    return null;
  }

  static bool _looksLikePdf(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46;
  }

  static String? _extractExtension(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return null;
    return fileName.substring(dot + 1).toLowerCase();
  }
}
