import 'package:flutter/material.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../api/worker_order.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import 'receiving_editor_drawer.dart';
import 'receipt_item_photo.dart';
import 'receipt_office_quantity.dart';
import 'receiving_photos_drawer.dart';

class _ProductPack {
  _ProductPack(ReceiptPack pack, {bool checked = true})
    : cartons = TextEditingController(
        text: checked && pack.cartons > 0 ? '${pack.cartons}' : '',
      ),
      pieces = TextEditingController(
        text: (pack.pieces ?? pack.countedUnits)?.toString() ?? '',
      ),
      totalOnly = pack.pieces == null && pack.countedUnits != null,
      length = TextEditingController(
        text: pack.actual.measurements.lengthCm?.toString() ?? '',
      ),
      width = TextEditingController(
        text: pack.actual.measurements.widthCm?.toString() ?? '',
      ),
      height = TextEditingController(
        text: pack.actual.measurements.heightCm?.toString() ?? '',
      ),
      weight = TextEditingController(
        text: pack.actual.measurements.weightKg?.toString() ?? '',
      ),
      model = TextEditingController(text: pack.actual.modelNo),
      note = TextEditingController(text: pack.actual.observation),
      damaged = pack.actual.damaged;
  final TextEditingController cartons,
      pieces,
      length,
      width,
      height,
      weight,
      model,
      note;
  bool totalOnly, damaged;
  String clean(TextEditingController c) => asciiWorkerDigits(
    c.text.trim(),
  ).replaceAll(',', '.').replaceAll('٫', '.').replaceAll('．', '.');
  int? integer(TextEditingController c) => int.tryParse(clean(c));
  double? number(TextEditingController c) => double.tryParse(clean(c));
  ReceiptPack get value => ReceiptPack(
    integer(cartons) ?? 0,
    totalOnly ? null : integer(pieces),
    ReceiptObservation(
      measurements: ReceiptMeasurements(
        lengthCm: number(length),
        widthCm: number(width),
        heightCm: number(height),
        weightKg: number(weight),
      ),
      damaged: damaged,
      modelNo: model.text.trim(),
      observation: note.text.trim(),
    ),
    countedUnits: totalOnly ? integer(pieces) : null,
  );
  void dispose() {
    for (final c in [
      cartons,
      pieces,
      length,
      width,
      height,
      weight,
      model,
      note,
    ]) {
      c.dispose();
    }
  }
}

class ReceivingProductDrawer extends StatefulWidget {
  const ReceivingProductDrawer({
    super.key,
    required this.order,
    required this.delivery,
    required this.checked,
    required this.onSave,
    this.photos,
  });
  final WorkerOrder order;
  final ReceiptDeliveryLine delivery;
  final bool checked;
  final Future<bool> Function(ReceiptLineDetails) onSave;
  final ReceiptPhotoController? photos;
  @override
  State<ReceivingProductDrawer> createState() => _ReceivingProductDrawerState();
}

class _ReceivingProductDrawerState extends State<ReceivingProductDrawer> {
  final _form = GlobalKey<FormState>();
  late final _packs = widget.delivery.packs
      .map((p) => _ProductPack(p, checked: widget.checked))
      .toList();
  bool _arrived = true;
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    for (final p in _packs) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final s = WorkerStrings.of(context);
    if (_arrived && !_form.currentState!.validate()) return;
    final packs = _packs.map((p) => p.value).toList();
    if (_arrived &&
        (packs.any((p) => !p.valid) ||
            packs.fold<int>(0, (n, p) => n + p.cartons) >
                widget.delivery.orderLine.maximumReceiptCartons ||
            packs.fold<int>(0, (n, p) => n + (p.units ?? 0)) > 2147483647)) {
      setState(() => _error = s.invalidReceipt);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final details = ReceiptLineDetails(
        packs: _arrived
            ? packs
            : const [ReceiptPack(0, null, ReceiptObservation())],
      );
      final saved = await widget.onSave(details);
      if (!mounted) return;
      if (saved) {
        Navigator.pop(context);
      } else {
        setState(() => _error = s.draftStorageError);
      }
    } catch (_) {
      if (mounted) setState(() => _error = s.draftStorageError);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    _ProductPack p,
    TextEditingController c,
    String label, {
    bool integer = false,
    bool required = false,
    int? limit,
    int scale = 2,
  }) => TextFormField(
    controller: c,
    enabled: !_saving,
    keyboardType: TextInputType.numberWithOptions(decimal: !integer),
    decoration: InputDecoration(
      labelText: label,
      errorMaxLines: 2,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      filled: true,
      fillColor: const Color(0xFFFCFBFF),
    ),
    validator: (text) {
      if (text!.trim().isEmpty) {
        return required ? WorkerStrings.of(context).deliveryRequired : null;
      }
      if (!integer &&
          !RegExp(
            '^[0-9]+(?:[.][0-9]{1,$scale})?'
            r'$',
          ).hasMatch(p.clean(c))) {
        return WorkerStrings.of(context).workerInvalidValue;
      }
      final n = integer ? p.integer(c) : p.number(c);
      if (n == null || !n.isFinite || n <= 0 || n >= (limit ?? 2147483648)) {
        return WorkerStrings.of(context).workerInvalidValue;
      }
      return null;
    },
  );
  Widget _panel(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: WorkflowPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );

  Widget _pack(_ProductPack p, int index) {
    final s = WorkerStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_packs.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s.packSize(index + 1),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: s.packRemove,
                  onPressed: _saving
                      ? null
                      : () {
                          setState(() => _packs.remove(p));
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => p.dispose(),
                          );
                        },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        _panel(s.receivedPacking, [
          if (index == 0) ...[
            ReceiptOfficeQuantity(line: widget.delivery.orderLine),
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  p,
                  p.cartons,
                  s.activityCartons,
                  integer: true,
                  required: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  p,
                  p.pieces,
                  p.totalOnly ? s.receivedTotal : s.packPieces,
                  integer: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 38,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF5832D4),
                backgroundColor: const Color(0xFFF0EBFC),
                minimumSize: const Size(0, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              icon: const Icon(Icons.swap_horiz_rounded, size: 16),
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      p.totalOnly = !p.totalOnly;
                      p.pieces.clear();
                    }),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  p.totalOnly ? s.countByPack : s.countOnly,
                  maxLines: 1,
                  softWrap: false,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ]),
        _panel(s.sizeAndWeight, [
          LayoutBuilder(
            builder: (context, box) {
              final fields = [
                _field(
                  p,
                  p.length,
                  '${s.cartonLength} (${s.centimeterUnit})',
                  limit: 100000000,
                ),
                _field(
                  p,
                  p.width,
                  '${s.cartonWidth} (${s.centimeterUnit})',
                  limit: 100000000,
                ),
                _field(
                  p,
                  p.height,
                  '${s.cartonHeight} (${s.centimeterUnit})',
                  limit: 100000000,
                ),
              ];
              return MediaQuery.textScalerOf(context).scale(14) > 20 ||
                      box.maxWidth < 275
                  ? Column(
                      children: [
                        for (final field in fields)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: field,
                          ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, field) in fields.indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(child: field),
                        ],
                      ],
                    );
            },
          ),
          const SizedBox(height: 12),
          _field(
            p,
            p.weight,
            '${s.totalWeight} (${s.kilogramUnit})',
            limit: 1000000000,
            scale: 3,
          ),
        ]),
        const SizedBox(height: 12),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: ListTile(
            key: ValueKey('receiving-condition-$index'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            leading: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: p.damaged
                    ? const Color(0xFFFFF1DF)
                    : const Color(0xFFE4F4EB),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                p.damaged
                    ? Icons.warning_amber_rounded
                    : Icons.verified_outlined,
                color: p.damaged
                    ? const Color(0xFF89521D)
                    : const Color(0xFF176749),
                size: 22,
              ),
            ),
            title: Text(
              s.receiveDetails,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                [
                  p.damaged ? s.officeDamaged : s.officeGood,
                  if (p.model.text.trim().isNotEmpty)
                    s.receivingModel(p.model.text.trim()),
                  if (p.note.text.trim().isNotEmpty) p.note.text.trim(),
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _saving ? null : () => _editCondition(p),
          ),
        ),
      ],
    );
  }

  Future<void> _editCondition(_ProductPack pack) async {
    FocusScope.of(context).unfocus();
    final result = await openReceivingEditor<ReceiptObservation>(
      context,
      _ProductConditionDrawer(
        product:
            widget.delivery.orderLine.nameFor(
              Localizations.localeOf(context).languageCode,
            ) ??
            WorkerStrings.of(context).stockProduct,
        initial: pack.value.actual,
        order: widget.order,
        orderLineId: widget.delivery.orderLine.id,
        photos: widget.photos,
      ),
      heightFactor: .57,
    );
    if (!mounted || result == null) return;
    setState(() {
      pack.damaged = result.damaged;
      pack.note.text = result.observation;
      pack.model.text = result.modelNo;
    });
  }

  Future<void> _openPhotos(ReceiptPhotoController photos) =>
      openReceivingPhotos(
        context,
        order: widget.order,
        controller: photos,
        products: [
          (
            id: widget.delivery.orderLine.id,
            name:
                widget.delivery.orderLine.nameFor(
                  Localizations.localeOf(context).languageCode,
                ) ??
                WorkerStrings.of(context).stockProduct,
            damaged: _packs.any((p) => p.damaged),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final line = widget.delivery.orderLine;
    final media = MediaQuery.of(context);
    final available =
        (media.size.height - media.padding.top - media.viewInsets.bottom - 48)
            .clamp(0.0, media.size.height);
    final largeText = media.textScaler.scale(14) > 20;
    final height = (media.size.height * (_arrived || largeText ? .86 : .56))
        .clamp(0.0, available);
    return AnimatedContainer(
      key: const ValueKey('receiving-product-sheet'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: height,
      child: PopScope(
        canPop: !_saving,
        child: ReceivingEditorFrame(
          backgroundColor: workerWorkflowBackground,
          leading: ReceiptItemPhoto(
            line: line,
            orderId: widget.order.id,
            photos: widget.photos,
            size: 52,
            fallback: const ReceivingProductPhotoFallback(size: 52),
          ),
          drawer: true,
          closeEnabled: !_saving,
          title:
              line.nameFor(Localizations.localeOf(context).languageCode) ??
              s.stockProduct,
          product: line.modelNumber == null
              ? ''
              : s.receivingModel(line.modelNumber!),
          body: Column(
            children: [
              Expanded(
                child: Form(
                  key: _form,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            for (final arrived in [true, false])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 6,
                                  ),
                                  child: LayoutBuilder(
                                    builder: (context, box) => ChoiceChip(
                                      showCheckmark: false,
                                      labelPadding: EdgeInsets.zero,
                                      label: SizedBox(
                                        width: (box.maxWidth - 22).clamp(
                                          0.0,
                                          box.maxWidth,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            if (_arrived == arrived) ...[
                                              const Icon(
                                                Icons.check,
                                                size: 18,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 5),
                                            ],
                                            Flexible(
                                              child: Text(
                                                arrived
                                                    ? s.receivingArrived
                                                    : s.receivingNotArrived,
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      selected: _arrived == arrived,
                                      selectedColor: const Color(0xFF5832D4),
                                      checkmarkColor: Colors.white,
                                      labelStyle: TextStyle(
                                        color: _arrived == arrived
                                            ? Colors.white
                                            : const Color(0xFF19152F),
                                        fontWeight: FontWeight.w600,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      onSelected: _saving
                                          ? null
                                          : (_) => setState(() {
                                              _arrived = arrived;
                                              _error = null;
                                            }),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (!_arrived)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Column(
                              children: [
                                Container(
                                  width: 76,
                                  height: 76,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFF1EBFF),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.inventory_2_outlined,
                                    size: 36,
                                    color: Color(0xFF5832D4),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  s.receivingNotArrived,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  s.receivingNoQuantity,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                        if (_arrived) ...[
                          for (final (i, p) in _packs.indexed) _pack(p, i),
                          if (widget.photos case final photos?) ...[
                            const SizedBox(height: 12),
                            WorkflowPanel(
                              padding: EdgeInsets.zero,
                              child: ListTile(
                                key: const ValueKey('receiving-photos-card'),
                                dense: true,
                                minTileHeight: 60,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 2,
                                ),
                                leading: const Icon(
                                  Icons.photo_library_outlined,
                                  color: Color(0xFF5832D4),
                                ),
                                title: Text(
                                  s.receiptPhotos,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: _saving
                                    ? null
                                    : () {
                                        FocusScope.of(context).unfocus();
                                        _openPhotos(photos);
                                      },
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            key: const ValueKey('receiving-add-pack'),
                            onPressed: _saving
                                ? null
                                : () => setState(
                                    () => _packs.add(
                                      _ProductPack(
                                        const ReceiptPack(
                                          0,
                                          null,
                                          ReceiptObservation(),
                                        ),
                                      ),
                                    ),
                                  ),
                            icon: const Icon(Icons.add),
                            label: Text(s.addPack),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              WorkflowFooter(
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: Text(
                          MaterialLocalizations.of(context).cancelButtonLabel,
                        ),
                      ),
                    ),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(
                          _arrived
                              ? s.receivingSaveProduct
                              : s.receivingSaveStatus,
                        ),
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
}

class _ProductConditionDrawer extends StatefulWidget {
  const _ProductConditionDrawer({
    required this.product,
    required this.initial,
    required this.order,
    required this.orderLineId,
    this.photos,
  });
  final String product;
  final ReceiptObservation initial;
  final WorkerOrder order;
  final String orderLineId;
  final ReceiptPhotoController? photos;
  @override
  State<_ProductConditionDrawer> createState() =>
      _ProductConditionDrawerState();
}

class _ProductConditionDrawerState extends State<_ProductConditionDrawer> {
  late bool _damaged = widget.initial.damaged;
  late final _note = TextEditingController(text: widget.initial.observation);
  late final _model = TextEditingController(text: widget.initial.modelNo);
  @override
  void dispose() {
    _note.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    return ReceivingEditorFrame(
      drawer: true,
      title: s.receiveDetails,
      product: widget.product,
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: WorkflowPanel(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.officeCondition,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        for (final damaged in [false, true])
                          ChoiceChip(
                            label: Text(
                              damaged ? s.officeDamaged : s.officeGood,
                            ),
                            selected: _damaged == damaged,
                            selectedColor: damaged
                                ? const Color(0xFFFFF1DF)
                                : const Color(0xFFE4F4EB),
                            checkmarkColor: damaged
                                ? const Color(0xFF89521D)
                                : const Color(0xFF176749),
                            onSelected: (_) =>
                                setState(() => _damaged = damaged),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: _note,
                      maxLength: 2000,
                      minLines: 2,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: _damaged
                            ? s.receivingDamageDetails
                            : s.detailNotes,
                        counterText: '',
                      ),
                    ),
                    if (_damaged && widget.photos != null) ...[
                      const SizedBox(height: 12),
                      ReceiptPhotoEvidence(
                        controller: widget.photos!,
                        order: widget.order,
                        orderLineId: widget.orderLineId,
                        kinds: const [ReceiptPhotoKind.damage],
                        entryCards: true,
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _model,
                      maxLength: 200,
                      decoration: InputDecoration(
                        labelText: s.officeModel,
                        counterText: '',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          WorkflowFooter(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  ReceiptObservation(
                    damaged: _damaged,
                    observation: _note.text.trim(),
                    modelNo: _model.text.trim(),
                  ),
                ),
                child: Text(s.done),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
