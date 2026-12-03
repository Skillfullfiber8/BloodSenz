import 'dart:io';
import 'dart:typed_data';

import 'package:bloodsenz/features/scanning/data/image_report_validator.dart';
import 'package:bloodsenz/features/scanning/data/local_report_storage_service.dart';
import 'package:bloodsenz/features/scanning/domain/blood_report_extraction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ImageReportValidator', () {
    const validator = ImageReportValidator();

    test('accepts valid JPEG bytes', () {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
      final result = validator.validateBytes(
        bytes: jpegBytes,
        fileName: 'cbc_report.jpg',
      );
      expect(result.mimeType, 'image/jpeg');
      expect(result.sizeBytes, jpegBytes.length);
    });

    test('accepts valid PNG bytes', () {
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00,
      ]);
      final result = validator.validateBytes(
        bytes: pngBytes,
        fileName: 'lipid_panel.PNG',
      );
      expect(result.mimeType, 'image/png');
    });

    test('rejects PDF files in Phase 2 with clear message', () {
      final pdfBytes = Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]);
      expect(
        () => validator.validateBytes(bytes: pdfBytes, fileName: 'report.pdf'),
        throwsA(isA<ImageValidationException>()),
      );
    });

    test('rejects empty or non-image bytes', () {
      expect(
        () => validator.validateBytes(
          bytes: Uint8List(0),
          fileName: 'empty.jpg',
        ),
        throwsA(isA<ImageValidationException>()),
      );
      expect(
        () => validator.validateBytes(
          bytes: Uint8List.fromList([0x01, 0x02, 0x03, 0x04]),
          fileName: 'spoofed.jpg',
        ),
        throwsA(isA<ImageValidationException>()),
      );
    });
  });

  group('BloodReportExtraction', () {
    test('preserves nulls without inventing missing units or ranges', () {
      final extraction = BloodReportExtraction.fromJson({
        'report_type': 'Complete Blood Count',
        'laboratory_name': null,
        'report_date': '2026-11-01',
        'patient_info': {'age': '32', 'sex': null},
        'tests': [
          {
            'test_name': 'Hemoglobin',
            'value': 13.5,
            'value_text': null,
            'unit': 'g/dL',
            'reference_range': {'low': 12.0, 'high': 16.0, 'raw_text': '12.0-16.0'},
            'reported_flag': 'Normal',
            'source_text': 'Hemoglobin 13.5 g/dL 12.0-16.0',
            'confidence': 'high',
            'needs_verification': false,
          },
          {
            'test_name': 'Ferritin',
            'value': null,
            'value_text': null,
            'unit': null,
            'reference_range': null,
            'reported_flag': null,
            'source_text': 'Ferritin [blurred]',
            'confidence': 'low',
            'needs_verification': false,
          },
        ],
      }, modelId: 'gemini-3.8-flash');

      expect(extraction.reportType, 'Complete Blood Count');
      expect(extraction.laboratoryName, isNull);
      expect(extraction.tests, hasLength(2));

      final hgb = extraction.tests[0];
      expect(hgb.value, 13.5);
      expect(hgb.unit, 'g/dL');
      expect(hgb.referenceRange?.low, 12.0);
      expect(hgb.referenceRange?.high, 16.0);
      expect(hgb.needsVerification, isFalse);

      final ferritin = extraction.tests[1];
      expect(ferritin.value, isNull);
      expect(ferritin.unit, isNull);
      expect(ferritin.referenceRange, isNull);
      // Low confidence / missing value always forces verification.
      expect(ferritin.needsVerification, isTrue);
    });
  });

  group('LocalReportStorageService', () {
    test('writes original image to app-private directory and deletes temp source', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bloodsenz_test_');
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });

      final appDocs = Directory('${tempRoot.path}/app_docs');
      final pickerCache = Directory('${tempRoot.path}/picker_cache');
      await appDocs.create();
      await pickerCache.create();

      final tempFile = File('${pickerCache.path}/picked.jpg');
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      await tempFile.writeAsBytes(bytes);

      final storage = LocalReportStorageService(
        baseDirectoryProvider: () async => appDocs,
      );
      final validated = const ImageReportValidator().validateBytes(
        bytes: bytes,
        fileName: 'picked.jpg',
      );

      final saved = await storage.saveOriginalImage(
        uid: 'user-123',
        image: validated,
        temporarySourcePath: tempFile.path,
      );

      expect(await File(saved.filePath).exists(), isTrue);
      expect(await File(saved.filePath).readAsBytes(), bytes);
      expect(await tempFile.exists(), isFalse);
      expect(saved.relativePath, startsWith('bloodsenz_reports/user-123/'));
    });
  });
}
