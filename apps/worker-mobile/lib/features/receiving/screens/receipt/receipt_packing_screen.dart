import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import 'receiving_editor_drawer.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import 'receipt_item_strip.dart';

class ReceiptPackingScreen extends StatefulWidget {
  const ReceiptPackingScreen({
    super.key,
    this.drawer = false,
    required this.delivery,
    required this.orderLabel,
    required this.itemPhoto,
    this.allowSplit = true,
  });
  final ReceiptDeliveryLine delivery;
  final String orderLabel;
  final Widget itemPhoto;
  final bool allowSplit;
  final bool drawer;
  @override
  State<ReceiptPackingScreen> createState() => _ReceiptPackingScreenState();
}

class _PackEntry {
  _PackEntry(ReceiptPack pack)
    : cartons = TextEditingController(
        text: pack.cartons == 0 ? '' : '${pack.cartons}',
      ),
      count = TextEditingController(
        text: (pack.pieces ?? pack.countedUnits)?.toString() ?? '',
      ),
      totalOnly = pack.pieces == null && pack.countedUnits != null,
      actual = pack.actual;
  final TextEditingController cartons, count;
  bool totalOnly;
  final ReceiptObservation actual;
  int number(TextEditingController field) =>
      int.tryParse(asciiWorkerDigits(field.text)) ?? 0;
  ReceiptPack get value => ReceiptPack(
    number(cartons),
    totalOnly || count.text.trim().isEmpty ? null : number(count),
    actual,
    countedUnits: totalOnly && count.text.trim().isNotEmpty
        ? number(count)
        : null,
  );
  void dispose() {
    cartons.dispose();
    count.dispose();
  }
}

class _ReceiptPackingScreenState extends State<ReceiptPackingScreen> {
  late final entries = widget.delivery.packs.map(_PackEntry.new).toList();
  @override
  void dispose() {
    for (final e in entries) {
      e.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context),
        theme = Theme.of(context),
        line = widget.delivery.orderLine;
    final packs = entries.map((entry) => entry.value).toList();
    final cartons = packs.fold<int>(0, (sum, p) => sum + p.cartons);

    final units = packs.fold<int>(0, (sum, p) => sum + (p.units ?? 0));
    final valid =
        packs.every((p) => p.valid) &&
        cartons <= 2147483647 &&
        units <= 2147483647;
    final open = line.remainingUnits;
    final differences = [
      if (cartons != line.remainingCartons)
        cartonDifference(s, cartons - line.remainingCartons),
      if (line.piecesPerCarton != null &&
          packs.any(
            (p) => p.pieces != null && p.pieces != line.piecesPerCarton,
          ))
        packs.length == 1
            ? pieceDifference(s, packs.first.pieces! - line.piecesPerCarton!)
            : s.sizeDiffers,
    ];
    return ReceivingEditorFrame(
      drawer: widget.drawer,
      title: s.packingDetails,
      product:
          line.nameFor(Localizations.localeOf(context).languageCode) ??
          s.stockProduct,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                    children: [
                      if (!widget.drawer) ...[
                        WorkflowHero(
                          title: s.packingDetails,
                          subtitle: widget.orderLabel,
                          illustration: 'assets/brand/stock-cartons.png',
                          illustrationSize: const Size(70, 62),
                        ),
                        const SizedBox(height: 12),
                        ReceiptItemStrip(
                          itemName:
                              line.nameFor(
                                Localizations.localeOf(context).languageCode,
                              ) ??
                              s.checkGoods,
                          model: line.modelNumber == null
                              ? null
                              : s.receivingModel(line.modelNumber!),
                          cartonCount: s.dispatchCartons(
                            widget.delivery.cartons,
                          ),
                          itemPhoto: widget.itemPhoto,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  s.detailOrderedPacking,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  line.orderedCartons != null &&
                                          line.piecesPerCarton != null
                                      ? s.packCount(
                                          line.orderedCartons!,
                                          line.piecesPerCarton!,
                                        )
                                      : s.expectedMissing,
                                  textAlign: TextAlign.end,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      WorkflowPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!widget.drawer)
                              Text(
                                s.receivedPacking,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: 17,
                                ),
                              ),
                            for (final (i, entry) in entries.indexed)
                              Padding(
                                key: ObjectKey(entry),
                                padding: const EdgeInsets.only(top: 10),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (!widget.drawer || entries.length > 1)
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Align(
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              child: WorkflowBadge(
                                                s.packSize(i + 1),
                                              ),
                                            ),
                                          ),
                                          if (entries.length > 1)
                                            TextButton(
                                              onPressed: () {
                                                setState(
                                                  () => entries.remove(entry),
                                                );
                                                WidgetsBinding.instance
                                                    .addPostFrameCallback(
                                                      (_) => entry.dispose(),
                                                    );
                                              },
                                              child: Text(s.packRemove),
                                            ),
                                        ],
                                      ),
                                    const SizedBox(height: 8),
                                    LayoutBuilder(
                                      builder: (context, box) {
                                        final fields = [
                                          _field(
                                            s.activityCartons,
                                            entry.cartons,
                                          ),
                                          _field(
                                            entry.totalOnly
                                                ? s.receivedTotal
                                                : s.packPieces,
                                            entry.count,
                                          ),
                                        ];
                                        if (box.maxWidth <
                                                (widget.drawer ? 200 : 250) ||
                                            MediaQuery.textScalerOf(
                                                  context,
                                                ).scale(14) >
                                                20) {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            spacing: 10,
                                            children: fields,
                                          );
                                        }
                                        return Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Expanded(child: fields[0]),
                                            Padding(
                                              padding: EdgeInsets.fromLTRB(
                                                8,
                                                0,
                                                8,
                                                16,
                                              ),
                                              child: Text(
                                                entry.totalOnly ? '·' : '×',
                                              ),
                                            ),
                                            Expanded(child: fields[1]),
                                          ],
                                        );
                                      },
                                    ),
                                    if ((!widget.drawer ||
                                            entries.length > 1) &&
                                        entry.value.valid &&
                                        entry.value.units != null) ...[
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: JahezColors.lavender,
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                s.detailThisPack,
                                                style:
                                                    theme.textTheme.bodySmall,
                                              ),
                                            ),
                                            Flexible(
                                              child: Text(
                                                s.piecesCount(
                                                  entry.value.units!,
                                                ),
                                                textAlign: TextAlign.end,
                                                style:
                                                    theme.textTheme.titleSmall,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    if (i < entries.length - 1)
                                      const Divider(height: 20),
                                  ],
                                ),
                              ),
                            if (widget.allowSplit) ...[
                              const Divider(height: 12),
                              TextButton.icon(
                                onPressed: () => setState(
                                  () => entries.add(
                                    _PackEntry(
                                      const ReceiptPack(
                                        0,
                                        null,
                                        ReceiptObservation(),
                                      ),
                                    ),
                                  ),
                                ),
                                icon: const Icon(Icons.add, size: 20),
                                label: Text(s.addPack),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      WorkflowPanel(
                        color: JahezColors.lavender,
                        child: Row(
                          children: [
                            Expanded(
                              child: _total(
                                workerNumber(context, cartons),
                                s.stockTotalCartons,
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 38,
                              color: JahezColors.border,
                            ),
                            Expanded(
                              child: _total(
                                valid && packs.every((p) => p.units != null)
                                    ? workerNumber(context, units)
                                    : '—',
                                s.detailTotalPieces,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (!widget.drawer)
                        Row(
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
                                s.detailPackHint,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (!widget.drawer &&
                          valid &&
                          packs.every((p) => p.units != null)) ...[
                        const SizedBox(height: 12),
                        WorkflowNotice(
                          icon: Icons.info_outline,
                          tone: differences.isEmpty && open == units
                              ? WorkerTone.success
                              : WorkerTone.attention,
                          title: open == null
                              ? s.expectedMissing
                              : open == units
                              ? s.piecesMatch(units)
                              : s.piecesDiffer(open),
                          message: differences.isEmpty
                              ? null
                              : differences.join(' · '),
                        ),
                      ],
                    ],
                  ),
                ),
                ReceiptDetailFooter(
                  drawer: widget.drawer,
                  label: s.savePacking,
                  onSave: valid ? () => Navigator.pop(context, packs) : null,
                  summary: widget.drawer
                      ? null
                      : Row(
                          children: [
                            Expanded(
                              child: Text(
                                s.receivedTotal,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Flexible(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: Text(
                                  valid && packs.every((p) => p.units != null)
                                      ? s.piecesCount(units)
                                      : '—',
                                  textAlign: TextAlign.end,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: JahezColors.deep,
                                  ),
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
      ),
    );
  }

  Widget _total(String value, String label) => Column(
    children: [
      Text(
        value,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 24),
      ),
      const SizedBox(height: 3),
      Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: JahezColors.muted),
      ),
    ],
  );

  String cartonDifference(WorkerStrings s, int difference) => difference > 0
      ? s.extraCartonCount(difference)
      : s.fewerCartonCount(-difference);
  String pieceDifference(WorkerStrings s, int difference) => difference > 0
      ? s.extraPackPieces(difference)
      : s.fewerPackPieces(-difference);

  Widget _field(String label, TextEditingController controller) {
    final entry = entries.firstWhere(
      (e) => e.cartons == controller || e.count == controller,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 22),
          inputFormatters: [LengthLimitingTextInputFormatter(10)],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: '—',
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            semanticCounterText: label,
            suffixIcon: controller == entry.count
                ? PopupMenuButton<bool>(
                    tooltip: label,
                    icon: const Icon(Icons.more_vert, size: 16),
                    onSelected: (total) {
                      if (total != entry.totalOnly) {
                        setState(() {
                          entry.totalOnly = total;
                          entry.count.clear();
                        });
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: !entry.totalOnly,
                        child: Text(
                          entry.totalOnly
                              ? WorkerStrings.of(context).countByPack
                              : WorkerStrings.of(context).countOnly,
                        ),
                      ),
                    ],
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
