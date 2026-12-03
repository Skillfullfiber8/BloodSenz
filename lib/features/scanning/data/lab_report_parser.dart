import '../domain/lab_result.dart';

/// Conservative parser for OCR text from common laboratory tables.
/// It only creates a result when it can identify a numeric result and an
/// explicit lower-upper reference interval. Always verify every row against
/// the original report; OCR layout can still produce incorrect associations.
class LabReportParser {
  static final RegExp _number = RegExp(r'-?\d+(?:[.,]\d+)?');
  static final RegExp _rangeAtEnd = RegExp(
    r'(-?\d+(?:[.,]\d+)?)\s*(?:-|–|—|to)\s*'
    r'(-?\d+(?:[.,]\d+)?)(?:\s*[a-zA-Z/%µμ]+)?\s*$',
    caseSensitive: false,
  );
  static final Set<String> _nonTestLabels = {
    'test', 'test name', 'test name result', 'result', 'results',
    'investigation', 'investigations', 'reference range', 'biological reference interval',
    'normal range', 'unit', 'units', 'value', 'parameter', 'parameters',
    'complete blood count', 'cbc', 'differential leukocyte count',
  };

  List<LabResult> parse(String text) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .toList();
    final results = <LabResult>[];
    final seen = <String>{};

    // A table row may be emitted as one line or split across adjacent OCR lines.
    for (var end = 0; end < lines.length; end++) {
      for (var span = 1; span <= 3 && end - span + 1 >= 0; span++) {
        final start = end - span + 1;
        final windowLines = lines.sublist(start, end + 1);
        final window = windowLines.where((s) => s.isNotEmpty).join(' ');
        if (window.isEmpty) continue;

        final rangeMatch = _rangeAtEnd.firstMatch(window);
        if (rangeMatch == null) continue;
        final low = _toDouble(rangeMatch.group(1)!);
        final high = _toDouble(rangeMatch.group(2)!);
        if (low == null || high == null || low >= high || low < 0 || high <= 0) continue;

        final beforeRange = window.substring(0, rangeMatch.start).trim();
        final valueMatches = _number.allMatches(beforeRange).toList();
        if (valueMatches.isEmpty) continue;

        // The result is the final number before the trailing reference interval.
        final valueMatch = valueMatches.last;
        final value = _toDouble(valueMatch.group(0)!);
        if (value == null) continue;

        var name = beforeRange.substring(0, valueMatch.start)
            .replaceAll(RegExp(r'[\s:;|,._-]+$'), '')
            .replaceAll(RegExp(r'^[\s:;|,._-]+'), '')
            .trim();
        // Some OCR engines put the analyte name on the line immediately before
        // the line containing its result and reference interval.
        if (!_hasLetters(name)) {
          for (var previous = start - 1; previous >= 0 && previous >= start - 2; previous--) {
            final candidate = lines[previous].trim();
            if (_hasLetters(candidate) && !_containsNumber(candidate) &&
                !_isHeader(candidate)) {
              name = candidate;
              break;
            }
          }
        }
        name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (!_hasLetters(name) || _isHeader(name) || name.length < 2) continue;

        final unit = beforeRange.substring(valueMatch.end).trim()
            .replaceAll(RegExp(r'^[,;:|]+'), '')
            .replaceAll(RegExp(r'[,;:|]+$'), '')
            .trim();
        final source = windowLines.where((s) => s.isNotEmpty).join(' | ');
        final key = '${name.toLowerCase()}|$value|$low|$high|${unit.toLowerCase()}';
        if (seen.contains(key)) continue;
        seen.add(key);
        results.add(LabResult(
          name: name,
          value: value,
          unit: unit,
          referenceLow: low,
          referenceHigh: high,
          sourceLine: source,
        ));
        break;
      }
    }
    return results;
  }

  static double? _toDouble(String input) =>
      double.tryParse(input.replaceAll(',', '.'));

  static bool _hasLetters(String s) => RegExp(r'[A-Za-z]').hasMatch(s);
  static bool _containsNumber(String s) => _number.hasMatch(s);
  static bool _isHeader(String s) =>
      _nonTestLabels.contains(s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim());
}
