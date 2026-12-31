import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../shared/widgets/worker_workflow.dart';

/// Edits a private copy supplied by the caller. True saves, false opens the
/// existing measurement screen, and null dismisses without changing the row.
class CustomerDeliveryDetailSheet extends StatefulWidget {
  const CustomerDeliveryDetailSheet({
    super.key,
    required this.values,
    required this.packing,
    required this.measurementSummary,
    this.productNumber = 1,
  });

  final Map<String, Object?> values;
  final bool packing;
  final String measurementSummary;
  final int productNumber;

  @override
  State<CustomerDeliveryDetailSheet> createState() => _DetailSheetState();
}

class _DetailSheetState extends State<CustomerDeliveryDetailSheet> {
  Map<String, Object?> get values => widget.values;

  Widget _field(
    String key,
    String label, {
    String? hint,
    bool integer = false,
    bool notes = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Semantics(
          label: label,
          child: TextFormField(
            key: ValueKey('delivery-detail-$key'),
            initialValue: values[key]?.toString(),
            keyboardType: integer
                ? TextInputType.number
                : notes
                ? TextInputType.multiline
                : TextInputType.text,
            textInputAction: notes
                ? TextInputAction.newline
                : TextInputAction.next,
            minLines: notes ? 2 : 1,
            maxLines: notes ? 3 : 1,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: key == 'shippingMark'
                  ? const Icon(Icons.sell_outlined, size: 19)
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              isDense: true,
            ),
            onChanged: (v) => setState(() {
              if (v.trim().isEmpty) {
                values.remove(key);
              } else {
                values[key] = integer ? int.tryParse(v) ?? v : v;
              }
            }),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final cartons = values['cartons'] as int? ?? 0;
    final pieces = values['unitsPerCarton'];
    final hasCarrier =
        values['declaredCartons'] != null ||
        values['carrierLabel']?.toString().isNotEmpty == true;
    final title = widget.packing ? s.simplePacking : s.simpleMoreDetails;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .92,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: CloseButton(onPressed: () => Navigator.pop(context)),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      WorkflowPanel(
                        color: JahezColors.lavender,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  WorkflowBadge(s.deliveryOptional),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Image.asset(
                              widget.packing
                                  ? 'assets/brand/stock-cartons.png'
                                  : 'assets/brand/delivery-more-details.png',
                              width: 64,
                              height: 64,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            Image.asset(
                              'assets/brand/dispatch-customer.png',
                              width: 42,
                              height: 42,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    values['description']
                                                ?.toString()
                                                .trim()
                                                .isNotEmpty ==
                                            true
                                        ? values['description'].toString()
                                        : s.simpleProduct(widget.productNumber),
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    s.deliveryCartonsValue(cartons),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: JahezColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.packing) ...[
                        WorkflowPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _field(
                                'unitsPerCarton',
                                s.detailPiecesEach,
                                integer: true,
                              ),
                              if (pieces is int &&
                                  pieces > 0 &&
                                  cartons > 0 &&
                                  pieces <= 2147483647 ~/ cartons)
                                WorkflowPanel(
                                  color: JahezColors.lavender,
                                  child: Text(
                                    s.detailPackingTotal(
                                      cartons,
                                      pieces,
                                      cartons * pieces,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: JahezColors.deep,
                                    ),
                                  ),
                                ),
                              if (pieces != null &&
                                  (pieces is! int ||
                                      pieces <= 0 ||
                                      cartons > 0 &&
                                          pieces > 2147483647 ~/ cartons))
                                Text(
                                  s.deliveryValidFail,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        WorkflowPanel(
                          padding: EdgeInsets.zero,
                          child: ListTile(
                            leading: const WorkflowIcon(Icons.straighten),
                            title: Text(
                              s.deliverySizeSection,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              widget.measurementSummary,
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.pop(context, false),
                          ),
                        ),
                        const SizedBox(height: 10),
                        WorkflowPanel(
                          padding: EdgeInsets.zero,
                          child: ExpansionTile(
                            leading: const WorkflowIcon(Icons.sell_outlined),
                            title: Text(
                              s.detailCarrierTitle,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              hasCarrier
                                  ? s.deliveryTransportAdded
                                  : s.detailCarrierHelp,
                              style: const TextStyle(fontSize: 12),
                            ),
                            shape: const Border(),
                            collapsedShape: const Border(),
                            childrenPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            children: [
                              _field(
                                'declaredCartons',
                                s.deliveryCarrierDeclaresLabel,
                                integer: true,
                              ),
                              _field('carrierLabel', s.deliveryLabelText),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            s.detailCountedHelp(cartons),
                            style: const TextStyle(
                              fontSize: 12,
                              color: JahezColors.muted,
                            ),
                          ),
                        ),
                      ] else ...[
                        Text(
                          s.detailVisibleHelp,
                          style: const TextStyle(
                            fontSize: 12,
                            color: JahezColors.muted,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: JahezColors.lavender,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            s.detailProductInfo,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _field('modelNo', s.deliveryModel),
                        _field(
                          'brand',
                          s.deliveryBrand,
                          hint: s.detailBrandHint,
                        ),
                        _field(
                          'material',
                          s.deliveryMaterial,
                          hint: s.detailMaterialHint,
                        ),
                        _field('shippingMark', s.detailProductMark),
                        _field(
                          'observation',
                          s.detailNotes,
                          hint: s.detailNotesHint,
                          notes: true,
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline,
                                size: 17,
                                color: JahezColors.muted,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  s.detailUnknownHelp,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: JahezColors.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              WorkflowFooter(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.check_circle_outline, size: 19),
                      label: Text(
                        widget.packing
                            ? s.detailSavePacking
                            : s.detailSaveDetails,
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        MaterialLocalizations.of(context).cancelButtonLabel,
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
