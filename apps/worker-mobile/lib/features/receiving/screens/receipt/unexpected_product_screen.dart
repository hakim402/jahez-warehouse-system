import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../../api/worker_order.dart';
import '../../../../api/worker_review.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../shared/widgets/product_thumbnail.dart';
import '../../../../shared/widgets/worker_empty_state.dart';
import '../../../../shared/widgets/worker_empty_scroll_view.dart';
import '../../../../offline/receiving_receipt.dart';
import '../receiving_header.dart';
import 'receipt_measurements_screen.dart';
import 'receipt_packing_screen.dart';

class UnexpectedProductScreen extends StatefulWidget {
  const UnexpectedProductScreen({
    super.key,
    required this.order,
    this.initial,
    this.catalog,
  });
  final WorkerOrder order;
  final UnexpectedReceiptItem? initial;
  final Future<List<Map<String, Object?>>> Function(String)? catalog;
  @override
  State<UnexpectedProductScreen> createState() =>
      _UnexpectedProductScreenState();
}

class _UnexpectedProductScreenState extends State<UnexpectedProductScreen> {
  late final id = widget.initial?.id ?? const Uuid().v4();
  late String kind = widget.initial?.kind ?? 'wrong';
  late String? orderLineId =
      widget.initial?.orderLineId ?? widget.order.lines.first.id;
  late Map<String, Object?> product = widget.initial?.product ?? {};
  late String? productId = widget.initial?.productId;
  late ReceiptPack pack =
      widget.initial?.pack ?? const ReceiptPack(0, null, ReceiptObservation());
  late final name = TextEditingController(text: widget.initial?.name ?? '');
  late final model = TextEditingController(text: pack.actual.modelNo);
  late final note = TextEditingController(text: pack.actual.observation);
  late bool damaged = pack.actual.damaged;
  bool busy = false;
  bool failed = false;

  @override
  void dispose() {
    name.dispose();
    model.dispose();
    note.dispose();
    super.dispose();
  }

  ReceiptObservation get actual => ReceiptObservation(
    measurements: pack.actual.measurements,
    damaged: damaged,
    modelNo: model.text.trim(),
    observation: note.text.trim(),
  );
  UnexpectedReceiptItem get value => UnexpectedReceiptItem(
    id: id,
    kind: kind,
    name: name.text.trim(),
    orderLineId: kind == 'wrong' ? orderLineId : null,
    productId: productId,
    product: product,
    pack: ReceiptPack(
      pack.cartons,
      pack.pieces,
      actual,
      countedUnits: pack.countedUnits,
    ),
  );

  Future<void> selectProduct() async {
    final s = WorkerStrings.of(context);
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final rows = await widget.catalog!('');
      if (!mounted) return;
      final selected = await showSearch<Map<String, Object?>?>(
        context: context,
        delegate: _CatalogSearch(rows, s, widget.catalog!),
      );
      if (mounted && selected != null) {
        setState(() {
          product = selected;
          productId = selected['id'] as String;
          name.text =
              ReviewProduct(
                selected,
              ).nameFor(Localizations.localeOf(context).languageCode) ??
              '';
          model.text = selected['modelNo'] as String? ?? '';
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editPacking() async {
    final line = WorkerOrderLine.fromJson({
      'id': id,
      'remainingCartons': pack.cartons,
      'product': {'nameEn': name.text.trim(), 'photoUrl': product['photoUrl']},
    });
    final packs = await Navigator.of(context).push<List<ReceiptPack>>(
      MaterialPageRoute(
        builder: (_) => ReceiptPackingScreen(
          delivery: ReceiptDeliveryLine(
            line,
            pack.cartons,
            ReceiptLineDetails(packs: [pack]),
          ),
          orderLabel: widget.order.number,
          allowSplit: false,
          itemPhoto: ProductThumbnail(
            reference: product['photoUrl'] as String?,
            size: 72,
            catalog: true,
            fallback: const Icon(Icons.inventory_2_outlined),
          ),
        ),
      ),
    );
    if (mounted && packs != null) setState(() => pack = packs.single);
  }

  Future<void> measure() async {
    final measurements = await Navigator.of(context).push<ReceiptMeasurements>(
      MaterialPageRoute(
        builder: (_) => ReceiptMeasurementsScreen(
          itemName: name.text.trim(),
          cartons: pack.cartons,
          initial: pack.actual.measurements,
        ),
      ),
    );
    if (mounted && measurements != null) {
      setState(
        () => pack = ReceiptPack(
          pack.cartons,
          pack.pieces,
          ReceiptObservation(
            measurements: measurements,
            damaged: damaged,
            modelNo: model.text,
            observation: note.text,
          ),
          countedUnits: pack.countedUnits,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    return Scaffold(
      appBar: const ReceivingAppBar(step: 2, centerTitle: true),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  ReceivingHeading(
                    title: s.unexpectedProducts,
                    detail: widget.order.number,
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'wrong',
                        label: Text(s.wrongProduct),
                      ),
                      ButtonSegment(
                        value: 'additional',
                        label: Text(s.additionalProduct),
                      ),
                    ],
                    selected: {kind},
                    onSelectionChanged: busy
                        ? null
                        : (v) => setState(() => kind = v.single),
                  ),
                  if (kind == 'wrong')
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: DropdownButtonFormField<String>(
                        initialValue: orderLineId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: s.replacesOrderedProduct,
                        ),
                        items: [
                          for (final line in widget.order.lines)
                            DropdownMenuItem(
                              value: line.id,
                              child: Text(
                                line.nameFor(
                                      Localizations.localeOf(
                                        context,
                                      ).languageCode,
                                    ) ??
                                    line.id,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => orderLineId = v),
                      ),
                    ),
                  if (widget.catalog != null)
                    OutlinedButton.icon(
                      onPressed: busy ? null : selectProduct,
                      icon: const Icon(Icons.search),
                      label: Text(s.findKnownProduct),
                    ),
                  if (busy) const LinearProgressIndicator(),
                  if (failed) Text(s.catalogUnavailable),
                  if (productId != null)
                    ListTile(
                      title: Text(name.text),
                      subtitle: Text(s.knownProduct),
                      trailing: IconButton(
                        tooltip: s.unidentifiedProduct,
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          productId = null;
                          product = {};
                        }),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    maxLength: 2000,
                    decoration: InputDecoration(
                      labelText: s.observedProductName,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  TextField(
                    controller: model,
                    maxLength: 2000,
                    decoration: InputDecoration(labelText: s.observedModel),
                  ),
                  ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(s.packingDetails),
                    subtitle: Text(
                      '${s.dispatchCartons(pack.cartons)} · ${s.piecesCount(pack.units ?? 0)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: editPacking,
                  ),
                  ListTile(
                    leading: const Icon(Icons.straighten),
                    title: Text(s.sizeAndWeight),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: pack.cartons > 0 ? measure : null,
                  ),
                  SwitchListTile(
                    title: Text(s.damagedGoods),
                    value: damaged,
                    onChanged: (v) => setState(() => damaged = v),
                  ),
                  TextField(
                    controller: note,
                    maxLength: 2000,
                    maxLines: 3,
                    decoration: InputDecoration(labelText: s.deliveryNoteText),
                  ),
                  Text(s.unexpectedSeparateHelp),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: value.valid && !busy
                      ? () => Navigator.pop(context, value)
                      : null,
                  child: Text(s.save),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogSearch extends SearchDelegate<Map<String, Object?>?> {
  _CatalogSearch(this.rows, this.strings, this.search)
    : super(searchFieldLabel: strings.findKnownProduct);
  final List<Map<String, Object?>> rows;
  final WorkerStrings strings;
  final Future<List<Map<String, Object?>>> Function(String) search;
  String? _searched;
  Future<List<Map<String, Object?>>>? _results;
  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear)),
  ];
  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));
  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);
  @override
  Widget buildSuggestions(BuildContext context) {
    if (_searched != query) {
      _searched = query;
      _results = query.isEmpty ? Future.value(rows) : search(query);
    }
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _results,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(strings.catalogUnavailable));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return WorkerEmptyScrollView(
          emptyState: snapshot.data!.isEmpty
              ? WorkerEmptyState(
                  title: strings.emptyCatalogTitle,
                  message: strings.emptyCatalogHelp,
                  illustration: WorkerEmptyIllustration.catalog,
                )
              : null,
          children: [
            for (final row in snapshot.data!)
              ListTile(
                leading: ProductThumbnail(
                  reference: row['photoUrl'] as String?,
                  size: 48,
                  catalog: true,
                  fallback: const Icon(Icons.inventory_2_outlined),
                ),
                title: Text(
                  ReviewProduct(
                        row,
                      ).nameFor(Localizations.localeOf(context).languageCode) ??
                      '',
                ),
                subtitle: Text(row['modelNo'] as String? ?? ''),
                onTap: () => close(context, row),
              ),
          ],
        );
      },
    );
  }
}
