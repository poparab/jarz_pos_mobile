import 'package:flutter/material.dart';

import '../../../core/theme/studio_tokens.dart';
import '../paid_cycle_strings.dart';

/// One text box of [askFields].
class AskField {
  const AskField({
    required this.label,
    this.minLength = 0,
    this.shortMessage,
    this.maxLines = 4,
  });

  final String label;

  /// Shorter than this (after trimming) is refused with [shortMessage]; 0 =
  /// the box is optional.
  final int minLength;
  final String? shortMessage;
  final int maxLines;

  bool get required => minLength > 0;
}

/// Asks for one or two lines of text (a reason, a brief, why a reference won).
/// Returns the trimmed answers in order, or null when cancelled. A required
/// box that is too short is refused on the spot: the call is never made.
Future<List<String>?> askFields(
  BuildContext context, {
  required String title,
  String? explain,
  required List<AskField> fields,
  required String confirm,
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _AskFieldsDialog(
    title: title,
    explain: explain,
    fields: fields,
    confirm: confirm,
  ),
);

class _AskFieldsDialog extends StatefulWidget {
  const _AskFieldsDialog({
    required this.title,
    required this.explain,
    required this.fields,
    required this.confirm,
  });

  final String title;
  final String? explain;
  final List<AskField> fields;
  final String confirm;

  @override
  State<_AskFieldsDialog> createState() => _AskFieldsDialogState();
}

class _AskFieldsDialogState extends State<_AskFieldsDialog> {
  late final _controllers = [
    for (final _ in widget.fields) TextEditingController(),
  ];
  late final List<String?> _errors = [for (final _ in widget.fields) null];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    var ok = true;
    for (final (i, f) in widget.fields.indexed) {
      final v = _controllers[i].text.trim();
      if (f.required && v.length < f.minLength) {
        _errors[i] = f.shortMessage;
        ok = false;
      } else {
        _errors[i] = null;
      }
    }
    if (!ok) {
      setState(() {});
      return;
    }
    Navigator.of(context).pop([for (final c in _controllers) c.text.trim()]);
  }

  @override
  Widget build(BuildContext context) {
    final t = PaidCycleStrings.of(context);
    return AlertDialog(
      key: const ValueKey('pc-ask'),
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.explain != null) ...[
              Text(widget.explain!),
              const SizedBox(height: StudioSpacing.md),
            ],
            for (final (i, f) in widget.fields.indexed) ...[
              if (i > 0) const SizedBox(height: StudioSpacing.md),
              TextField(
                key: ValueKey('pc-ask-field-$i'),
                controller: _controllers[i],
                autofocus: i == 0,
                minLines: 1,
                maxLines: f.maxLines,
                decoration: InputDecoration(
                  labelText: f.required ? '${f.label} *' : f.label,
                  errorText: _errors[i],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('pc-ask-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey('pc-ask-confirm'),
          onPressed: _submit,
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}
