import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../../api/worker_order.dart';
import '../../../../api/worker_review.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../shared/widgets/product_thumbnail.dart';
import '../../../../shared/widgets/worker_empty_state.dart';
import '../../../../offline/receiving_receipt.dart';
import '../receiving_header.dart';
import '../../../../app/worker_theme.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import 'check_goods_widgets.dart';
import 'receipt_item_strip.dart';
import 'unexpected_goods_widgets.dart';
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
      'product': {
        'nameEn': name.text.trim(),
        'modelNo': model.text.trim(),
        'photoUrl': product['photoUrl'],
      },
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
            size: 56,
            catalog: true,
            fallback: const SizedBox.shrink(),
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

  Future<void> _selectReplacedProduct() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 18, end: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        WorkerStrings.of(context).replacesOrderedProduct,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const CloseButton(),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                  children: [
                    for (final line in widget.order.lines)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _productPhoto(line.photoUrl),
                        title: Text(
                          line.nameFor(
                                Localizations.localeOf(context).languageCode,
                              ) ??
                              line.id,
                        ),
                        subtitle: line.modelNumber == null
                            ? null
                            : Text(
                                WorkerStrings.of(
                                  context,
                                ).receivingModel(line.modelNumber!),
                              ),
                        trailing: Icon(
                          orderLineId == line.id
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          color: orderLineId == line.id
                              ? JahezColors.deep
                              : JahezColors.muted,
                        ),
                        onTap: () => Navigator.pop(context, line.id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && selected != null) setState(() => orderLineId = selected);
  }

  Widget _productPhoto(String? reference) => ProductThumbnail(
    reference: reference,
    size: 44,
    catalog: true,
    fallback: Image.asset(
      'assets/brand/queue-cartons-icon.png',
      width: 44,
      height: 44,
      excludeFromSemantics: true,
    ),
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    int lines = 1,
  }) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: text.labelMedium),
        const SizedBox(height: 6),
        Semantics(
          label: label,
          child: TextField(
            controller: controller,
            maxLength: 2000,
            minLines: lines,
            maxLines: lines == 1 ? 1 : 5,
            style: text.bodyMedium,
            decoration: InputDecoration(
              hintText: label,
              counterText: '',
              contentPadding: const EdgeInsets.all(12),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    final replaced = widget.order.lines
        .where((line) => line.id == orderLineId)
        .firstOrNull;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: const ReceivingAppBar(
        step: 2,
        centerTitle: true,
        backgroundColor: workerWorkflowBackground,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                    children: [
                      WorkflowHero(
                        title: s.unexpectedProducts,
                        subtitle: widget.order.number,
                        illustration: kind == 'wrong'
                            ? 'assets/brand/receiving-unexpected.png'
                            : 'assets/brand/receiving-additional.png',
                        illustrationSize: const Size(65, 58),
                      ),
                      const SizedBox(height: 12),
                      UnexpectedKindSelector(
                        value: kind,
                        onChanged: busy
                            ? null
                            : (next) => setState(() => kind = next),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        kind == 'wrong'
                            ? s.unexpectedWrongHint
                            : s.unexpectedAdditionalHint,
                        style: text.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (kind == 'wrong') ...[
                        WorkflowPanel(
                          padding: EdgeInsets.zero,
                          child: InkWell(
                            onTap: busy ? null : _selectReplacedProduct,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    s.replacesOrderedProduct,
                                    style: text.labelMedium?.copyWith(
                                      color: JahezColors.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      _productPhoto(replaced?.photoUrl),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              replaced?.nameFor(
                                                    Localizations.localeOf(
                                                      context,
                                                    ).languageCode,
                                                  ) ??
                                                  s.stockProduct,
                                              style: text.titleSmall?.copyWith(
                                                fontSize: 15,
                                              ),
                                            ),
                                            if (replaced?.modelNumber
                                                case final model?)
                                              Text(
                                                s.receivingModel(model),
                                                style: text.bodySmall?.copyWith(
                                                  color: JahezColors.muted,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Icon(
                                        Icons.chevron_right,
                                        color: JahezColors.deep,
                                        size: 22,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      WorkflowPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                Text(
                                  s.unexpectedProductReceived,
                                  style: text.titleMedium?.copyWith(
                                    fontSize: 17,
                                  ),
                                ),
                                if (widget.catalog != null)
                                  TextButton.icon(
                                    onPressed: busy ? null : selectProduct,
                                    icon: const Icon(Icons.search, size: 18),
                                    label: Text(s.findKnownProduct),
                                    style: TextButton.styleFrom(
                                      textStyle: const TextStyle(fontSize: 12),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 8,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (busy) const LinearProgressIndicator(),
                            if (failed)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  s.catalogUnavailable,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            if (productId != null)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: _productPhoto(
                                  product['photoUrl'] as String?,
                                ),
                                title: Text(name.text, style: text.titleSmall),
                                subtitle: Text(
                                  s.knownProduct,
                                  style: text.bodySmall,
                                ),
                                trailing: IconButton(
                                  tooltip: s.unidentifiedProduct,
                                  icon: const Icon(Icons.close, size: 20),
                                  onPressed: () => setState(() {
                                    productId = null;
                                    product = {};
                                  }),
                                ),
                              ),
                            const SizedBox(height: 10),
                            _field(s.observedProductName, name),
                            const SizedBox(height: 12),
                            _field(s.observedModel, model),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      WorkflowPanel(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            CheckGoodsDetailRow(
                              title: s.packingDetails,
                              icon: Icons.inventory_2_outlined,
                              subtitle:
                                  '${s.dispatchCartons(pack.cartons)} · ${s.piecesCount(pack.units ?? 0)}',
                              onTap: editPacking,
                            ),
                            const Divider(height: 1, indent: 12, endIndent: 12),
                            CheckGoodsDetailRow(
                              title: s.sizeAndWeight,
                              icon: Icons.straighten_outlined,
                              subtitle:
                                  pack.actual.measurements.toJson().isEmpty
                                  ? s.officeMissing
                                  : s.checkMeasurementsRecorded,
                              onTap: pack.cartons > 0 ? measure : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      WorkflowPanel(
                        padding: EdgeInsets.zero,
                        child: SwitchListTile.adaptive(
                          secondary: const WorkflowIcon(
                            Icons.warning_amber_rounded,
                            tone: WorkerTone.attention,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          title: Text(
                            s.damagedGoods,
                            style: text.titleSmall?.copyWith(fontSize: 15),
                          ),
                          activeTrackColor: JahezColors.deep,
                          value: damaged,
                          onChanged: (v) => setState(() => damaged = v),
                        ),
                      ),
                      const SizedBox(height: 12),
                      WorkflowPanel(
                        child: _field(s.deliveryNoteText, note, lines: 3),
                      ),
                      const SizedBox(height: 12),
                      const UnexpectedGoodsNotice(),
                    ],
                  ),
                ),
                ReceiptDetailFooter(
                  label: s.saveUnexpectedProduct,
                  onSave: value.valid && !busy
                      ? () => Navigator.pop(context, value)
                      : null,
                ),
              ],
            ),
          ),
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
