import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../../offline/receiving_receipt.dart';
import 'receiving_editor_drawer.dart';
import '../../../../api/worker_order.dart';
import 'receipt_item_strip.dart';
import '../../../../shared/widgets/worker_workflow.dart';

class ReceiptMeasurementsScreen extends StatefulWidget {
  const ReceiptMeasurementsScreen({
    super.key,
    this.drawer = false,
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

  final bool drawer;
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
            Text(label, style: theme.textTheme.labelMedium),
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
    return ReceivingEditorFrame(
      drawer: widget.drawer,
      title: strings.sizeAndWeight,
      product: widget.itemName,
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
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!widget.drawer) ...[
                            WorkflowHero(
                              title: strings.sizeAndWeight,
                              subtitle: strings.detailMeasureHint,
                              illustration:
                                  'assets/brand/receiving-dimensions.png',
                              illustrationSize: const Size(70, 62),
                            ),
                            const SizedBox(height: 12),
                            ReceiptItemStrip(
                              itemName: widget.itemName,
                              cartonCount: cartonCount,
                              itemPhoto: widget.itemPhoto,
                              model: widget.orderLine?.modelNumber == null
                                  ? null
                                  : strings.receivingModel(
                                      widget.orderLine!.modelNumber!,
                                    ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          WorkflowPanel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        strings.cartonSize,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(fontSize: 17),
                                      ),
                                    ),
                                    Flexible(
                                      child: WorkflowBadge(strings.oneCarton),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Image.asset(
                                  'assets/brand/receiving-dimensions.png',
                                  height: 98,
                                  fit: BoxFit.contain,
                                  excludeFromSemantics: true,
                                ),
                                const SizedBox(height: 10),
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
                                            for (final dimension in dimensions)
                                              Expanded(child: dimension),
                                          ],
                                        ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.orderLine != null) ...[
                            const SizedBox(height: 10),
                            WorkflowPanel(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                shape: const Border(),
                                collapsedShape: const Border(),
                                title: Text(
                                  strings.orderMeasures,
                                  style: theme.textTheme.titleSmall,
                                ),
                                children: [
                                  for (final (label, value, unit) in [
                                    (
                                      strings.cartonLength,
                                      widget.orderLine!.expectedLength,
                                      strings.centimeterUnit,
                                    ),
                                    (
                                      strings.cartonWidth,
                                      widget.orderLine!.expectedWidth,
                                      strings.centimeterUnit,
                                    ),
                                    (
                                      strings.cartonHeight,
                                      widget.orderLine!.expectedHeight,
                                      strings.centimeterUnit,
                                    ),
                                    (
                                      strings.totalWeight,
                                      widget.orderLine!.expectedWeight,
                                      strings.kilogramUnit,
                                    ),
                                    (
                                      strings.calculatedVolume,
                                      widget.orderLine!.expectedCbm,
                                      'm³',
                                    ),
                                  ])
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: Text(
                                        '$label · ${value == null ? strings.expectedMissing : '${workerNumber(context, value)} $unit'}',
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          WorkflowPanel(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  strings.totalWeight,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontSize: 17,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  strings.weightForAllCartons(cartonCount),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _field(
                                  strings,
                                  strings.totalWeight,
                                  strings.kilogramUnit,
                                  _weight,
                                  3,
                                  TextInputAction.done,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          WorkflowPanel(
                            color: JahezColors.lavender,
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.inventory_2_outlined,
                                  size: 28,
                                  color: JahezColors.deep,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        strings.calculatedVolume,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: JahezColors.muted,
                                            ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        cbm == null
                                            ? '–'
                                            : strings.cbmValue(
                                                workerNumber(context, cbm),
                                              ),
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(fontSize: 22),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        strings.volumeForCartons(cartonCount),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: JahezColors.muted,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ReceiptDetailFooter(
                    drawer: widget.drawer,
                    label: strings.saveMeasurements,
                    onSave: () => _save(strings),
                    error: _error == null
                        ? null
                        : Text(
                            _error!,
                            style: TextStyle(color: theme.colorScheme.error),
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
      ).textTheme.titleLarge?.copyWith(color: JahezColors.ink, fontSize: 20),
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
          vertical: 12,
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
