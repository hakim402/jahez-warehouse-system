import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../../offline/receiving_receipt.dart';
import '../receiving_header.dart';
import '../../../../api/worker_order.dart';
import 'receipt_item_strip.dart';

class ReceiptMeasurementsScreen extends StatefulWidget {
  const ReceiptMeasurementsScreen({
    super.key,
    required this.itemName,
    required this.cartons,
    required this.initial,
    this.itemPhoto,
    this.orderLine,
  });

  final String itemName;
  final int cartons;
  final ReceiptMeasurements initial;
  final Widget? itemPhoto;
  final WorkerOrderLine? orderLine;

  @override
  State<ReceiptMeasurementsScreen> createState() =>
      _ReceiptMeasurementsScreenState();
}

class _ReceiptMeasurementsScreenState extends State<ReceiptMeasurementsScreen> {
  final _form = GlobalKey<FormState>();
  late final _length = _controller(widget.initial.lengthCm);
  late final _width = _controller(widget.initial.widthCm);
  late final _height = _controller(widget.initial.heightCm);
  late final _weight = _controller(widget.initial.weightKg);
  String? _error;

  TextEditingController _controller(double? value) => TextEditingController(
    text: value == null ? '' : NumberFormat('0.###', 'en').format(value),
  );

  double? _parse(TextEditingController controller, int scale) {
    final value = asciiWorkerDigits(
      controller.text.trim(),
    ).replaceAll(',', '.').replaceAll('٫', '.').replaceAll('．', '.');
    final pattern = RegExp('^[0-9]+(?:[.][0-9]{1,$scale})?\$');
    return pattern.hasMatch(value) ? double.tryParse(value) : null;
  }

  ReceiptMeasurements get _values => ReceiptMeasurements(
    lengthCm: _parse(_length, 2),
    widthCm: _parse(_width, 2),
    heightCm: _parse(_height, 2),
    weightKg: _parse(_weight, 3),
  );

  void _save(WorkerStrings strings) {
    if (!_form.currentState!.validate()) return;
    final values = _values;
    if (!values.dimensionsComplete) {
      setState(() => _error = strings.completeDimensions);
    } else if (!values.fits(widget.cartons)) {
      setState(() => _error = strings.volumeTooLarge);
    } else {
      Navigator.pop(context, values);
    }
  }

  @override
  void dispose() {
    for (final field in [_length, _width, _height, _weight]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final values = _values;
    final cbm = values.isValid ? values.cbm(widget.cartons) : null;
    final cartonCount = strings.dispatchCartons(widget.cartons);
    final dimensions = [
      for (final (label, field) in [
        (strings.cartonLength, _length),
        (strings.cartonWidth, _width),
        (strings.cartonHeight, _height),
      ])
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: theme.textTheme.labelLarge),
            const SizedBox(height: 5),
            _field(
              strings,
              label,
              strings.centimeterUnit,
              field,
              2,
              TextInputAction.next,
            ),
          ],
        ),
    ];
    return Scaffold(
      appBar: const ReceivingAppBar(step: 2, centerTitle: true),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            strings.sizeAndWeight,
                            style: theme.textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 14),
                          ReceiptItemStrip(
                            itemName: widget.itemName,
                            cartonCount: cartonCount,
                            itemPhoto: widget.itemPhoto,
                          ),
                          const SizedBox(height: 12),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xfff1e7fc),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 4,
                                children: [
                                  Text(
                                    strings.cartonSize,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                  Text(strings.oneCarton),
                                  Image.asset(
                                    'assets/brand/carton-dimensions.png',
                                    height: 120,
                                    fit: BoxFit.contain,
                                    excludeFromSemantics: true,
                                  ),
                                  const SizedBox(height: 4),
                                  LayoutBuilder(
                                    builder: (context, box) =>
                                        box.maxWidth < 230 ||
                                            MediaQuery.textScalerOf(
                                                  context,
                                                ).scale(14) >
                                                20
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            spacing: 10,
                                            children: dimensions,
                                          )
                                        : Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            spacing: 8,
                                            children: [
                                              for (final dimension
                                                  in dimensions)
                                                Expanded(child: dimension),
                                            ],
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (widget.orderLine case final line?)
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: Text(strings.orderMeasures),
                              children: [
                                for (final (label, value, unit) in [
                                  (
                                    strings.cartonLength,
                                    line.expectedLength,
                                    strings.centimeterUnit,
                                  ),
                                  (
                                    strings.cartonWidth,
                                    line.expectedWidth,
                                    strings.centimeterUnit,
                                  ),
                                  (
                                    strings.cartonHeight,
                                    line.expectedHeight,
                                    strings.centimeterUnit,
                                  ),
                                  (
                                    strings.totalWeight,
                                    line.expectedWeight,
                                    strings.kilogramUnit,
                                  ),
                                  (
                                    strings.calculatedVolume,
                                    line.expectedCbm,
                                    'm³',
                                  ),
                                ])
                                  Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      '$label · ${value == null ? strings.expectedMissing : '${workerNumber(context, value)} $unit'}',
                                    ),
                                  ),
                              ],
                            ),
                          Text(
                            strings.totalWeight,
                            style: theme.textTheme.titleLarge,
                          ),
                          Text(strings.weightForAllCartons(cartonCount)),
                          const SizedBox(height: 8),
                          _field(
                            strings,
                            strings.totalWeight,
                            strings.kilogramUnit,
                            _weight,
                            3,
                            TextInputAction.done,
                          ),
                          const SizedBox(height: 14),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: JahezColors.lavender,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                spacing: 10,
                                children: [
                                  const Icon(
                                    Icons.inventory_2_outlined,
                                    color: JahezColors.deep,
                                    size: 22,
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          strings.calculatedVolume,
                                          style: theme.textTheme.titleMedium,
                                        ),
                                        Text(
                                          strings.volumeForCartons(cartonCount),
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      cbm == null
                                          ? '–'
                                          : strings.cbmValue(
                                              workerNumber(context, cbm),
                                            ),
                                      textAlign: TextAlign.end,
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(color: JahezColors.deep),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        if (_error case final error?)
                          Text(
                            error,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        FilledButton(
                          onPressed: () => _save(strings),
                          child: Text(strings.saveMeasurements),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    WorkerStrings strings,
    String label,
    String unit,
    TextEditingController controller,
    int scale,
    TextInputAction action,
  ) => Semantics(
    label: label,
    child: TextFormField(
      controller: controller,
      textDirection: TextDirection.ltr,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(color: JahezColors.deep),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: action,
      decoration: InputDecoration(
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Text(unit, style: Theme.of(context).textTheme.bodySmall),
        ),
        hintText: "–",
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 15,
        ),
        errorMaxLines: 3,
      ),
      onChanged: (_) => setState(() => _error = null),
      validator: (text) {
        if (text == null || text.trim().isEmpty) return null;
        final value = _parse(controller, scale);
        final limit = scale == 2
            ? ReceiptMeasurements.dimensionLimit
            : ReceiptMeasurements.weightLimit;
        return value == null || value <= 0 || value >= limit
            ? strings.measurementInvalid
            : null;
      },
    ),
  );
}
