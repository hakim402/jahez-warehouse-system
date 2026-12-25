import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../receiving_header.dart';

class ReceiptPackingScreen extends StatefulWidget {
  const ReceiptPackingScreen({
    super.key,
    required this.delivery,
    required this.orderLabel,
    required this.itemPhoto,
    this.allowSplit = true,
  });
  final ReceiptDeliveryLine delivery;
  final String orderLabel;
  final Widget itemPhoto;
  final bool allowSplit;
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
    totalOnly ? null : number(count),
    actual,
    countedUnits: totalOnly ? number(count) : null,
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
    return Scaffold(
      appBar: const ReceivingAppBar(step: 2, centerTitle: true),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                    children: [
                      ReceivingHeading(
                        title: s.packingDetails,
                        detail: widget.orderLabel,
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xfff8f6fa),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                widget.itemPhoto,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        line.nameFor(
                                              Localizations.localeOf(
                                                context,
                                              ).languageCode,
                                            ) ??
                                            s.checkGoods,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                      Text(
                                        line.modelNumber ??
                                            '${s.orderModel} · ${s.expectedMissing}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 22),
                            Row(
                              children: [
                                Text(s.orderedLabel),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    line.orderedCartons != null &&
                                            line.piecesPerCarton != null
                                        ? s.packCount(
                                            line.orderedCartons!,
                                            line.piecesPerCarton!,
                                          )
                                        : s.expectedMissing,
                                    textAlign: TextAlign.end,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        s.receivedPacking,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: JahezColors.border),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            for (final (i, entry) in entries.indexed)
                              Padding(
                                key: ObjectKey(entry),
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  4,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (entries.length > 1)
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(s.packSize(i + 1)),
                                          ),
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
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: _field(
                                            s.activityCartons,
                                            entry.cartons,
                                          ),
                                        ),
                                        const Padding(
                                          padding: EdgeInsets.fromLTRB(
                                            6,
                                            0,
                                            6,
                                            12,
                                          ),
                                          child: Text('×'),
                                        ),
                                        Expanded(
                                          child: _field(
                                            entry.totalOnly
                                                ? s.receivedTotal
                                                : s.packPieces,
                                            entry.count,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (entries.length > 1 && entry.value.valid)
                                      Align(
                                        alignment:
                                            AlignmentDirectional.centerEnd,
                                        child: Text(
                                          s.piecesCount(entry.value.units!),
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            const Divider(height: 12),
                            if (widget.allowSplit)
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
                                icon: const Icon(Icons.add, size: 18),
                                label: Text(s.addPack),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (valid)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: differences.isEmpty && open == units
                                ? const Color(0xffedf7f1)
                                : const Color(0xfffff6e5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.info_outline, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      open == null
                                          ? s.expectedMissing
                                          : open == units
                                          ? s.piecesMatch(units)
                                          : s.piecesDiffer(open),
                                      style: theme.textTheme.titleSmall,
                                    ),
                                    if (differences.isNotEmpty)
                                      Text(differences.join(' · ')),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(s.receivedTotal)),
                          Flexible(
                            child: Text(
                              valid ? s.piecesCount(units) : '—',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: valid
                            ? () => Navigator.pop(context, packs)
                            : null,
                        child: Text(s.savePacking),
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
          style: Theme.of(context).textTheme.titleLarge,
          inputFormatters: [LengthLimitingTextInputFormatter(10)],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: '—',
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
