import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../l10n/generated/worker_strings.dart';

class CartonQuantityDialog extends StatefulWidget {
  const CartonQuantityDialog({
    super.key,
    required this.initial,
    required this.maximum,
  });
  final int initial;
  final int maximum;

  @override
  State<CartonQuantityDialog> createState() => _CartonQuantityDialogState();
}

class _CartonQuantityDialogState extends State<CartonQuantityDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _value = TextEditingController(
    text: '${widget.initial}',
  );

  int? _parse() {
    final digits = asciiWorkerDigits(_value.text.trim());
    final value = RegExp(r'^[0-9]+$').hasMatch(digits)
        ? int.tryParse(digits)
        : null;
    return value != null && value <= widget.maximum ? value : null;
  }

  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _parse());
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return AlertDialog(
      title: Text(strings.editCartons),
      content: Form(
        key: _form,
        child: TextFormField(
          controller: _value,
          autofocus: true,
          inputFormatters: [LengthLimitingTextInputFormatter(10)],
          keyboardType: TextInputType.number,
          onFieldSubmitted: (_) => _submit(),
          validator: (_) => _parse() == null
              ? strings.wholeCartons(workerNumber(context, widget.maximum))
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(strings.save)),
      ],
    );
  }
}

String workerNumber(BuildContext context, num value) => NumberFormat(
  '0.######',
  Localizations.localeOf(context).toString(),
).format(value);

String asciiWorkerDigits(String value) =>
    value.replaceAllMapped(RegExp('[٠-٩۰-۹０-９]'), (match) {
      final point = match[0]!.codeUnitAt(0);
      final zero = point >= 0xff10
          ? 0xff10
          : point >= 0x06f0
          ? 0x06f0
          : 0x0660;
      return '${point - zero}';
    });
