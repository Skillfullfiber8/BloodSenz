import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../data/lab_result_validator.dart';
import '../../domain/blood_report_extraction.dart';

/// Shared clinical card displaying a single blood test parameter with
/// verification badges, laboratory reference range, calculated status, and
/// confirmation controls.
class ParameterCard extends StatelessWidget {
  const ParameterCard({
    super.key,
    required this.item,
    required this.onToggleConfirm,
    required this.onEdit,
  });

  final ValidatedLabTest item;
  final ValueChanged<bool> onToggleConfirm;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final t = item.extracted;
    final rangeText =
        t.referenceRange?.formatDisplay(unit: t.unit) ?? 'Not provided';

    final (calcTone, calcIcon) = switch (item.calculatedStatus) {
      CalculatedRangeStatus.withinPrintedRange => (
          StatusBadgeTone.positive,
          Icons.check_circle_outline,
        ),
      CalculatedRangeStatus.belowPrintedRange ||
      CalculatedRangeStatus.abovePrintedRange => (
          StatusBadgeTone.warning,
          Icons.trending_up_rounded,
        ),
      CalculatedRangeStatus.invalidPrintedRange => (
          StatusBadgeTone.danger,
          Icons.error_outline,
        ),
      CalculatedRangeStatus.noPrintedRange ||
      CalculatedRangeStatus.nonNumericResult => (
          StatusBadgeTone.neutral,
          Icons.help_outline,
        ),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: item.isConfirmedByUser
                ? AppColors.primaryTealBorder
                : AppColors.border,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.testName, style: AppTextStyles.cardTitle),
                      if (item.normalization.isKnownParameter &&
                          item.normalization.canonicalDisplayName !=
                              t.testName) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Standardized label: ${item.normalization.canonicalDisplayName}',
                          style: AppTextStyles.caption,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(
                  label: item.isConfirmedByUser
                      ? 'Confirmed'
                      : item.requiresManualVerification
                          ? 'Verify (${t.confidence.name})'
                          : 'Unconfirmed (${t.confidence.name})',
                  tone: item.isConfirmedByUser
                      ? StatusBadgeTone.positive
                      : item.requiresManualVerification
                          ? StatusBadgeTone.warning
                          : StatusBadgeTone.info,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _kvRow('Measured value', t.formatValue(), boldValue: true),
                  const SizedBox(height: 6),
                  _kvRow('Lab reference range', rangeText),
                  if (item.normalization.wasMathematicallyConverted &&
                      item.normalization.normalizedValue != null) ...[
                    const SizedBox(height: 6),
                    _kvRow(
                      'Normalized value',
                      '${_formatCleanNum(item.normalization.normalizedValue!)} ${item.normalization.canonicalUnit ?? ''}'
                          .trim(),
                    ),
                    if (item.normalization.normalizedReferenceLow != null ||
                        item.normalization.normalizedReferenceHigh != null) ...[
                      const SizedBox(height: 6),
                      _kvRow(
                        'Normalized range',
                        _formatNormalizedRange(
                          item.normalization.normalizedReferenceLow,
                          item.normalization.normalizedReferenceHigh,
                          item.normalization.canonicalUnit,
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 6),
                  _kvRow(
                    'Lab-reported flag',
                    t.reportedFlag ?? 'Not printed',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            StatusBadge(
              label: item.calculatedStatusLabel,
              tone: calcTone,
              icon: calcIcon,
            ),
            if (item.validationWarnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warningSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.warningBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final warning in item.validationWarnings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '• $warning',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.warningText,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            const Divider(),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Confirmed against report',
                      style: AppTextStyles.label,
                    ),
                    value: item.isConfirmedByUser,
                    onChanged: (v) => onToggleConfirm(v ?? false),
                  ),
                ),
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit'),
                ),
              ],
            ),
            if (t.sourceText != null)
              Theme(
                data: Theme.of(context).copyWith(
                  dividerColor: Colors.transparent,
                ),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 6),
                  title: const Text('Source text', style: AppTextStyles.caption),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(
                        t.sourceText!,
                        style: AppTextStyles.caption,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _kvRow(String label, String value, {bool boldValue = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(label, style: AppTextStyles.caption),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: boldValue ? AppTextStyles.cardTitle : AppTextStyles.label,
          ),
        ),
      ],
    );
  }

  String _formatCleanNum(double value) {
    if (value % 1 == 0) return value.toInt().toString();
    return double.parse(value.toStringAsFixed(3)).toString();
  }

  String _formatNormalizedRange(double? low, double? high, String? unit) {
    final unitSuffix = unit == null || unit.isEmpty ? '' : ' $unit';
    if (low != null && high != null) {
      return '${_formatCleanNum(low)} - ${_formatCleanNum(high)}$unitSuffix';
    }
    if (low != null) return '>= ${_formatCleanNum(low)}$unitSuffix';
    if (high != null) return '<= ${_formatCleanNum(high)}$unitSuffix';
    return 'Not available';
  }
}

/// Shared dialog allowing the user to correct an extracted test row.
Future<ExtractedLabTest?> showEditParameterDialog(
  BuildContext context,
  ExtractedLabTest ext,
) {
  return showDialog<ExtractedLabTest>(
    context: context,
    builder: (_) => _EditParameterDialog(ext: ext),
  );
}

class _EditParameterDialog extends StatefulWidget {
  const _EditParameterDialog({required this.ext});

  final ExtractedLabTest ext;

  @override
  State<_EditParameterDialog> createState() => _EditParameterDialogState();
}

class _EditParameterDialogState extends State<_EditParameterDialog> {
  late final TextEditingController _valueController;
  late final TextEditingController _unitController;
  late final TextEditingController _lowController;
  late final TextEditingController _highController;
  late final TextEditingController _flagController;

  @override
  void initState() {
    super.initState();
    final ext = widget.ext;
    _valueController = TextEditingController(
      text: ext.value?.toString() ?? ext.valueText ?? '',
    );
    _unitController = TextEditingController(text: ext.unit ?? '');
    _lowController = TextEditingController(
      text: ext.referenceRange?.low?.toString() ?? '',
    );
    _highController = TextEditingController(
      text: ext.referenceRange?.high?.toString() ?? '',
    );
    _flagController = TextEditingController(text: ext.reportedFlag ?? '');
  }

  @override
  void dispose() {
    _valueController.dispose();
    _unitController.dispose();
    _lowController.dispose();
    _highController.dispose();
    _flagController.dispose();
    super.dispose();
  }

  void _submit() {
    final ext = widget.ext;
    final rawVal = _valueController.text.trim();
    final parsedNum =
        rawVal.isEmpty ? null : double.tryParse(rawVal.replaceAll(',', '.'));
    final rawUnit = _unitController.text.trim();
    final parsedLow = _lowController.text.trim().isEmpty
        ? null
        : double.tryParse(_lowController.text.trim().replaceAll(',', '.'));
    final parsedHigh = _highController.text.trim().isEmpty
        ? null
        : double.tryParse(_highController.text.trim().replaceAll(',', '.'));
    final rawFlag = _flagController.text.trim();

    final rangeBoundsChanged = parsedLow != ext.referenceRange?.low ||
        parsedHigh != ext.referenceRange?.high;

    Navigator.pop(
      context,
      ExtractedLabTest(
        testName: ext.testName,
        value: parsedNum,
        valueText: parsedNum == null && rawVal.isNotEmpty ? rawVal : null,
        unit: rawUnit.isEmpty ? null : rawUnit,
        referenceRange: (parsedLow != null || parsedHigh != null)
            ? ReferenceRange(
                low: parsedLow,
                high: parsedHigh,
                rawText:
                    rangeBoundsChanged ? null : ext.referenceRange?.rawText,
              )
            : ext.referenceRange,
        reportedFlag: rawFlag.isEmpty ? null : rawFlag,
        sourceText: ext.sourceText,
        confidence: ext.confidence,
        needsVerification: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Verify ${widget.ext.testName}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _valueController,
              decoration: const InputDecoration(
                labelText: 'Result value (number or text)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _unitController,
              decoration: const InputDecoration(labelText: 'Unit'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lowController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Range low'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _highController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Range high'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _flagController,
              decoration: const InputDecoration(
                labelText: 'Lab-reported flag (if printed)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save changes'),
        ),
      ],
    );
  }
}
