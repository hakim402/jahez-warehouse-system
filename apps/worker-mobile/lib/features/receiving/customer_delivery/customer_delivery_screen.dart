import 'dart:async';
import 'customer_delivery_status.dart';

import 'package:flutter/material.dart';

import '../../../api/receipt_evidence.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/customer_delivery.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../photos/photo_capture.dart';
import '../../photos/receipt_photo_controller.dart';
import '../../office_requests/office_requests.dart';
import '../../photos/receipt_photo_evidence.dart';
import '../../../offline/worker_database.dart';
import '../receiving_repository.dart';

Future<void> openDeliveryChoice(
  BuildContext context, {
  required ReceivingRepository repository,
  required ReceiptPhotoController? photos,
  required VoidCallback supplier,
  VoidCallback? onOffice,
  OfficeRequests? requests,
}) async {
  final strings = WorkerStrings.of(context);
  final choice = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings.homeDeliveryWithoutOrder,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            Text(strings.deliveryChoiceQuestion),
            const SizedBox(height: 12),
            for (final route in [
              (
                true,
                strings.deliveryRouteCustomer,
                strings.deliveryRouteCustomerHelp,
                'home-receiving',
              ),
              (
                false,
                strings.deliveryRouteSupplier,
                strings.deliveryRouteSupplierHelp,
                'home-delivery-note',
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: WorkflowPanel(
                  color: route.$1
                      ? JahezColors.lavender
                      : const Color(0xfffff0eb),
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Image.asset(
                      'assets/brand/${route.$4}.png',
                      width: 52,
                    ),
                    title: Text(
                      route.$2,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(route.$3),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(context, route.$1),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || choice == null || !repository.active) return;
  if (!choice) {
    supplier();
    return;
  }
  final drafts = await repository.customerDrafts();
  if (!context.mounted || !repository.active) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => CustomerDeliveryHome(
        repository: repository,
        photos: photos,
        drafts: drafts,
        onOffice: onOffice,
        requests: requests,
      ),
    ),
  );
}

/// Board 1 — delivery home with device drafts and submitted deliveries.
class CustomerDeliveryHome extends StatefulWidget {
  const CustomerDeliveryHome({
    super.key,
    required this.repository,
    required this.photos,
    required this.drafts,
    this.onOffice,
    this.requests,
  });
  final ReceivingRepository repository;
  final ReceiptPhotoController? photos;
  final List<CustomerDelivery> drafts;
  final VoidCallback? onOffice;
  final OfficeRequests? requests;
  @override
  State<CustomerDeliveryHome> createState() => _CustomerDeliveryHomeState();
}

class _CustomerDeliveryHomeState extends State<CustomerDeliveryHome> {
  late List<CustomerDelivery> drafts = widget.drafts;
  List<LocalReceipt> submitted = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final history = await widget.repository.sync.history();
    if (!mounted) return;
    setState(() => submitted = history.where((r) => r.customerDelivery).toList());
  }

  Future<void> _openDraft(CustomerDelivery draft) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CustomerDeliveryScreen(
          repository: widget.repository,
          photos: widget.photos,
          draft: draft,
          onOffice: widget.onOffice,
          requests: widget.requests,
        ),
      ),
    );
    final next = await widget.repository.customerDrafts();
    if (mounted) setState(() => drafts = next);
    await _reload();
  }

  Future<void> _openReceipt(LocalReceipt receipt) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CustomerDeliveryStatus(
          initial: receipt,
          sync: widget.repository.sync,
          photos: widget.photos,
          onOffice: widget.onOffice,
          requests: widget.requests,
        ),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final held = submitted.where((r) => r.acknowledgment?.stockState != 'released').length;
    final approved = submitted.length - held;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(),
      body: ListView(
        padding: workerWorkflowPadding,
        children: [
          WorkflowHeading(
            strings.deliveryHomeTitle,
            subtitle: widget.repository.warehouseName,
          ),
          Row(
            children: [
              for (final tile in [
                (drafts.length, strings.deliveryDraftsLabel, Icons.edit_note),
                (held, strings.deliveryHeldLabel, Icons.schedule),
                (approved, strings.deliveryApprovedLabel, Icons.task_alt),
              ])
                Expanded(
                  child: Container(
                    margin: const EdgeInsetsDirectional.only(end: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: JahezColors.border),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        Icon(tile.$3, color: JahezColors.deep, size: 22),
                        const SizedBox(height: 6),
                        Text(
                          tile.$1.toString(),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: JahezColors.deep,
                          ),
                        ),
                        Text(
                          tile.$2,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (drafts.isNotEmpty) ...[
            WorkflowSection(strings.deliveryOnDevice),
            for (final draft in drafts)
              _DeliveryCard(
                title: draft.customer.isEmpty
                    ? strings.deliveryDraftTitle
                    : draft.customer,
                detail:
                    '${strings.deliveryCartonsValue(draft.cartons)} · ${draft.lines.length} ${strings.deliveryProductsLabel}',
                badge: strings.deliveryDraftsLabel,
                tone: WorkerTone.attention,
                onTap: () => _openDraft(draft),
              ),
          ],
          if (submitted.isNotEmpty) ...[
            WorkflowSection(strings.deliveryWithOffice),
            for (final receipt in submitted)
              Builder(
                builder: (context) {
                  final draft = CustomerDelivery(receipt.payload);
                  final released =
                      receipt.acknowledgment?.stockState == 'released';
                  final queued = receipt.acknowledgment == null;
                  return _DeliveryCard(
                    title: draft.customer,
                    detail:
                        '${receipt.reference} · ${strings.deliveryCartonsValue(draft.cartons)}',
                    badge: queued
                        ? strings.deliveryQueued
                        : released
                        ? strings.deliveryApprovedLabel
                        : strings.deliveryHeldLabel,
                    tone: released
                        ? WorkerTone.success
                        : WorkerTone.attention,
                    onTap: () => _openReceipt(receipt),
                  );
                },
              ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () => _openDraft(CustomerDelivery.create()),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(strings.deliveryNew),
          ),
        ),
      ),
    );
  }
}

class _DeliveryCard extends StatelessWidget {
  const _DeliveryCard({
    required this.title,
    required this.detail,
    required this.badge,
    required this.tone,
    required this.onTap,
  });
  final String title;
  final String detail;
  final String badge;
  final WorkerTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: WorkflowPanel(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Image.asset('assets/brand/queue-carton.png', width: 40),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(detail),
        trailing: WorkflowBadge(badge, tone: tone),
        onTap: onTap,
      ),
    ),
  );
}

enum _Page { arrival, goods, editor, measure, evidence, review }

class CustomerDeliveryScreen extends StatefulWidget {
  const CustomerDeliveryScreen({
    super.key,
    required this.repository,
    required this.photos,
    required this.draft,
    this.onOffice,
    this.requests,
  });
  final ReceivingRepository repository;
  final ReceiptPhotoController? photos;
  final CustomerDelivery draft;
  final VoidCallback? onOffice;
  final OfficeRequests? requests;

  @override
  State<CustomerDeliveryScreen> createState() => _CustomerDeliveryScreenState();
}

class _CustomerDeliveryScreenState extends State<CustomerDeliveryScreen> {
  static const _rowKinds = [
    ReceiptPhotoKind.cartonLabel,
    ReceiptPhotoKind.line,
    ReceiptPhotoKind.piece,
    ReceiptPhotoKind.damage,
    ReceiptPhotoKind.customerMark,
  ];
  static const _deliveryKinds = [
    ReceiptPhotoKind.customerMark,
    ReceiptPhotoKind.supplierReceipt,
    ReceiptPhotoKind.supplierInvoice,
  ];

  CustomerDelivery get draft => widget.draft;
  ReceivingRepository get repo => widget.repository;
  Map<String, Object?> get data => draft.data;
  List<Map<String, Object?>> get lines => draft.lines;
  int index = 0;
  Map<String, Object?> get row => lines[index];
  _Page page = _Page.arrival;
  _Page evidenceReturn = _Page.review;
  bool editingReview = false;
  bool adding = false;
  Map<String, Object?>? product;
  String? error;
  String query = '';
  bool nameOnly = false;
  Future<List<Map<String, Object?>>>? lookup;
  String? target;
  List<ReceiptPhoto> pictures = [];
  bool busy = false;
  bool get online => repo.sync.lastCheckSucceeded == true;
  String get deliveryContext => [
    draft.customer,
    data['shippingMark']?.toString() ?? '',
  ].where((v) => v.isNotEmpty).join(' · ');

  Future<void> _save() => repo.saveCustomerDraft(draft);
  void _change(Map<String, Object?> entity, String key, Object? value) {
    if (value == null || value == '') {
      entity.remove(key);
    } else {
      entity[key] = value;
    }
    if (mounted) setState(() {});
    if (entity != product) {
      unawaited(
        _save().catchError((Object e) {
          if (mounted) setState(() => error = WorkerStrings.of(context).deliverySaveDraftFail);
        }),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    nameOnly = data['proposedCustomerName'] != null;
    if (lines.isNotEmpty) {
      final storedPage = data['_draftPage'];
      if (storedPage is String) {
        final resume = _Page.values
            .where((p) => p.name == storedPage)
            .firstOrNull;
        if (resume != null && resume != _Page.arrival) page = resume;
      } else {
        page = _Page.goods;
      }
      index = (data['_draftIndex'] as int? ?? 0).clamp(0, lines.length - 1);
    }
    widget.photos?.addListener(_refreshPhotos);
    _refreshPhotos();
  }

  @override
  void dispose() {
    widget.photos?.removeListener(_refreshPhotos);
    super.dispose();
  }

  Future<void> _refreshPhotos() async {
    final photos = await widget.photos?.list(operationId: draft.id) ?? [];
    if (mounted) setState(() => pictures = photos);
  }

  Future<void> _go(_Page next) async {
    FocusManager.instance.primaryFocus?.unfocus();
    data['_draftPage'] = next.name;
    data['_draftIndex'] = index;
    try {
      await _save();
      if (mounted && repo.active) {
        setState(() {
          page = next;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) _fail(WorkerStrings.of(context).deliverySaveDraftFail);
    }
  }

  void _fail(String message) => setState(() => error = message);

  void _add() {
    if (lines.length >= 250) {
      _fail(WorkerStrings.of(context).deliveryMaxRows);
      return;
    }
    adding = true;
    product = CustomerDelivery.newLine();
    _go(_Page.editor);
  }

  void _edit(int at) {
    adding = false;
    index = at;
    product = Map.of(lines[at]);
    _go(_Page.editor);
  }

  void _saveProduct() {
    if (!CustomerDelivery.validLine(product!)) {
      _fail(WorkerStrings.of(context).deliveryValidFail);
      return;
    }
    if (adding) {
      lines.add(product!);
      index = lines.length - 1;
    } else {
      lines[index] = product!;
    }
    product = null;
    _go(_Page.goods);
  }

  int _count(String? lineId, ReceiptPhotoKind kind) =>
      pictures
          .where((p) => p.orderLineId == lineId && p.kind == kind.name)
          .length;

  ReceiptPhoto? _thumb(String? lineId, ReceiptPhotoKind kind) =>
      pictures
          .where((p) => p.orderLineId == lineId && p.kind == kind.name)
          .firstOrNull;

  Future<void> _capture(String? lineId, ReceiptPhotoKind kind, _Page back) async {
    final controller = widget.photos;
    if (controller == null || busy) return;
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => busy = true);
    try {
      await _save();
      await controller.captureCustomerEvidence(
        source: source,
        operationId: draft.id,
        lineId: lineId,
        kind: kind,
      );
      await _refreshPhotos();
      await _go(back);
    } catch (_) {
      if (mounted) _fail(WorkerStrings.of(context).deliveryAttachFail);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() async {
    if (busy || !repo.active) return;
    if (!draft.valid) {
      _fail(WorkerStrings.of(context).deliveryCheckFail);
      return;
    }
    setState(() => busy = true);
    try {
      await _save();
      final receipt = await repo.confirmCustomer(draft);
      if (receipt == null || !mounted) return;
      await Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => CustomerDeliveryStatus(
            initial: receipt,
            sync: repo.sync,
            photos: widget.photos,
            onOffice: widget.onOffice,
            requests: widget.requests,
          ),
        ),
      );
    } catch (_) {
      if (mounted) _fail(WorkerStrings.of(context).deliverySubmitFail);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _back() async {
    switch (page) {
      case _Page.arrival:
        await _save();
        if (mounted) Navigator.pop(context);
      case _Page.goods:
        await _go(editingReview ? _Page.review : _Page.arrival);
      case _Page.editor:
        product = null;
        await _go(_Page.goods);
      case _Page.measure:
        await _go(_Page.editor);
      case _Page.evidence:
        await _go(evidenceReturn);
      case _Page.review:
        editingReview = false;
        await _go(_Page.goods);
    }
  }

  Widget _field(
    String label,
    Map<String, Object?> map,
    String key, {
    bool number = false,
    bool integer = false,
    String? suffix,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      key: ValueKey((page, index, key, map['receiptLineId'])),
      initialValue: map[key]?.toString() ?? '',
      keyboardType: number || integer
          ? TextInputType.numberWithOptions(decimal: !integer)
          : TextInputType.text,
      decoration: InputDecoration(labelText: label, suffixText: suffix),
      onChanged: (value) => _change(
        map,
        key,
        value.isEmpty
            ? null
            : integer
            ? int.tryParse(value) ?? value
            : number
            ? double.tryParse(value) ?? value
            : value,
      ),
    ),
  );

  Widget _select(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> changed,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DropdownButtonFormField<String>(
      key: ValueKey((page, index, label, value)),
      initialValue: value ?? '',
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: options.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: changed,
    ),
  );

  Widget _chip(String label, {bool attention = false}) => Container(
    margin: const EdgeInsetsDirectional.only(end: 6),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: attention ? const Color(0xfffff1df) : JahezColors.lavender,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: const TextStyle(fontSize: 12, color: JahezColors.ink),
    ),
  );

  Widget _thumbnail(Map<String, Object?> item) {
    final photo = _thumb(
      item['receiptLineId'] as String?,
      ReceiptPhotoKind.line,
    );
    if (photo == null) {
      return Image.asset('assets/brand/queue-carton.png', width: 40, height: 40);
    }
    return FutureBuilder(
      future: widget.photos?.preview(photo),
      builder: (context, snapshot) => snapshot.data == null
          ? Image.asset('assets/brand/queue-carton.png', width: 40, height: 40)
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(snapshot.data!, width: 44, height: 44, fit: BoxFit.cover),
            ),
    );
  }

  String _weight(Map<String, Object?> item) {
    final v = item['weightValue'];
    if (v is! num) return WorkerStrings.of(context).deliveryUnknownWeight;
    final total = v * (item['weightBasis'] == 'per_carton'
        ? (int.tryParse(item['cartons'].toString()) ?? 0)
        : 1);
    return '${deliveryNumber(total)} kg';
  }

  String _volume(Map<String, Object?> item) {
    final v = CustomerDelivery.volume(item);
    return v == null
        ? WorkerStrings.of(context).deliveryBasisUnknown
        : '${deliveryNumber(v)} CBM';
  }

  List<Widget> _arrival() {
    final strings = WorkerStrings.of(context);
    return [
      WorkflowHeading(strings.deliveryStepArrivalTitle, subtitle: repo.warehouseName),
      WorkflowSection(strings.deliveryCustomerCard),
      WorkflowPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (final option in [
                  (false, strings.deliveryKnown),
                  (true, strings.deliveryNameOnly),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text(option.$2),
                        selected: nameOnly == option.$1,
                        showCheckmark: false,
                        onSelected: (_) => setState(() {
                          nameOnly = option.$1;
                          if (nameOnly) lookup = null;
                        }),
                      ),
                    ),
                  ),
              ],
            ),
            if (draft.customer.isNotEmpty)
              WorkflowPanel(
                color: JahezColors.lavender,
                child: Row(
                  children: [
                    const Icon(Icons.person_outline, color: JahezColors.deep),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            draft.customer,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            data['customerId'] != null
                                ? strings.deliveryKnown
                                : strings.deliveryNameOnlyBadge,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else if (nameOnly)
              _field(strings.deliveryEnterName, data, 'proposedCustomerName')
            else if (!online)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strings.deliveryLookupOffline),
                    TextButton(
                      onPressed: () => setState(() => nameOnly = true),
                      child: Text(strings.deliveryNameOnly),
                    ),
                  ],
                ),
              )
            else ...[
              TextField(
                decoration: InputDecoration(labelText: strings.deliverySearchHint),
                onChanged: (v) => setState(() {
                  query = v;
                  lookup = repo.customers(v);
                }),
              ),
              FutureBuilder(
                future: lookup,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return Text(strings.deliveryLookupOffline);
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return Column(
                    children: [
                      for (final c in snapshot.data!)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: JahezColors.lavender,
                            child: Text(
                              c['name'].toString().characters.first.toUpperCase(),
                            ),
                          ),
                          title: Text(c['name'].toString()),
                          subtitle: Text(c['shippingMark']?.toString() ?? ''),
                          onTap: () {
                            setState(() {
                              data.remove('proposedCustomerName');
                              data['customerId'] = c['id'];
                              data['customerName'] = c['name'];
                              if (c['shippingMark'] != null) {
                                data['shippingMark'] = c['shippingMark'];
                              }
                            });
                            unawaited(_save());
                          },
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
      WorkflowSection(strings.deliveryArrival),
      WorkflowPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(strings.deliveryShippingMark, data, 'shippingMark'),
            Row(
              children: [
                Expanded(child: _field(strings.deliveryReceivingArea, data, 'receivingArea')),
                const SizedBox(width: 8),
                Expanded(
                  child: InputDecorator(
                    decoration: InputDecoration(labelText: strings.deliveryReceivedBy),
                    child: Text(repo.workerName ?? strings.deliverySignedWorker),
                  ),
                ),
              ],
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.deliveryDateTime),
              subtitle: Text(
                DateTime.parse(data['receivedAt'] as String).toLocal().toString().split('.').first,
              ),
              trailing: const Icon(Icons.calendar_today),
              onTap: () async {
                final old = DateTime.parse(data['receivedAt'] as String).toLocal();
                final date = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 1)),
                  initialDate: old,
                );
                if (date == null || !mounted) return;
                final time = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(old),
                );
                if (time != null && mounted) {
                  _change(
                    data,
                    'receivedAt',
                    DateTime(date.year, date.month, date.day, time.hour, time.minute)
                        .toUtc()
                        .toIso8601String(),
                  );
                }
              },
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(strings.deliveryTransport),
              children: [
                _field(strings.deliverySender, data, 'sender'),
                _field(strings.deliveryCarrier, data, 'carrier'),
                _field(strings.deliveryTracking, data, 'trackingReference'),
                _field(strings.deliveryArrivalNote, data, 'workerNote'),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _goods() {
    final strings = WorkerStrings.of(context);
    return [
      WorkflowHeading(strings.deliveryCheckGoods, subtitle: deliveryContext),
      WorkflowPanel(
        color: JahezColors.lavender,
        child: Row(
          children: [
            for (final stat in [
              (draft.cartons.toString(), strings.deliveryCountedCartons),
              (
                deliveryNumber(draft.cbm),
                draft.incomplete ? strings.deliveryKnownSubtotal : strings.deliveryTotalCbm,
              ),
              (lines.length.toString(), strings.deliveryProductsLabel),
            ])
              Expanded(
                child: Column(
                  children: [
                    Text(
                      stat.$1,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: JahezColors.deep,
                      ),
                    ),
                    Text(stat.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
          ],
        ),
      ),
      for (final (at, item) in lines.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: WorkflowPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _thumbnail(item),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['description']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (item['modelNo'] != null) Text(item['modelNo'].toString()),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: strings.deliveryEditRow,
                      onPressed: () => _edit(at),
                      icon: const Icon(Icons.edit_outlined, color: JahezColors.deep),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton.filledTonal(
                      onPressed: () => setState(
                        () => _change(
                          item,
                          'cartons',
                          ((int.tryParse(item['cartons'].toString()) ?? 1) - 1)
                              .clamp(1, 2147483647),
                        ),
                      ),
                      icon: const Icon(Icons.remove),
                    ),
                    Expanded(
                      child: TextFormField(
                        key: ValueKey((at, item['cartons'])),
                        initialValue: item['cartons'].toString(),
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: JahezColors.deep,
                        ),
                        onChanged: (v) =>
                            setState(() => _change(item, 'cartons', int.tryParse(v) ?? 0)),
                      ),
                    ),
                    IconButton.filledTonal(
                      onPressed: () => setState(
                        () => _change(
                          item,
                          'cartons',
                          ((int.tryParse(item['cartons'].toString()) ?? 0) + 1)
                              .clamp(1, 2147483647),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  children: [
                    _chip(_volume(item)),
                    _chip(
                      _weight(item),
                      attention: item['weightValue'] == null,
                    ),
                    if (item['condition'] == 'damaged') _chip(strings.deliveryDamaged, attention: true),
                    if (item['declaredCartons'] != null && item['declaredCartons'] != item['cartons'])
                      _chip(strings.deliveryCarrierDeclares(item['declaredCartons'] as int), attention: true),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final kind in _rowKinds)
                      Expanded(
                        child: _EvidenceTile(
                          kind: kind,
                          count: _count(item['receiptLineId'] as String?, kind),
                          photo: _thumb(item['receiptLineId'] as String?, kind),
                          photos: widget.photos,
                          onTap: () {
                            target = item['receiptLineId'] as String?;
                            evidenceReturn = _Page.goods;
                            _go(_Page.evidence);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: OutlinedButton.icon(
          onPressed: _add,
          icon: const Icon(Icons.add),
          label: Text(strings.deliveryAddRow),
        ),
      ),
    ];
  }

  List<Widget> _editor() {
    final strings = WorkerStrings.of(context);
    final entity = product!;
    return [
      WorkflowHeading(
        adding ? strings.deliveryAddRow : strings.deliveryDetailsSection,
        subtitle: deliveryContext,
      ),
      WorkflowPanel(
        child: ExpansionTile(
          initiallyExpanded: true,
          tilePadding: EdgeInsets.zero,
          title: Text(strings.deliveryDetailsSection, style: const TextStyle(fontWeight: FontWeight.bold)),
          children: [
            _field(strings.deliveryDescription, entity, 'description'),
            Text(strings.deliveryCatalogOptional),
            _field(strings.deliveryModel, entity, 'modelNo'),
            _field(strings.deliveryCartonsCounted, entity, 'cartons', integer: true),
            _field(strings.deliveryBrand, entity, 'brand'),
            _field(strings.deliveryMaterial, entity, 'material'),
            _field(strings.deliveryRowMark, entity, 'shippingMark'),
            _select(
              strings.deliveryCondition,
              entity['condition'] as String?,
              {'ok': strings.deliveryConditionOk, 'damaged': strings.deliveryDamaged},
              (v) => setState(() => _change(entity, 'condition', v)),
            ),
            _field(strings.deliveryObservation, entity, 'observation'),
          ],
        ),
      ),
      const SizedBox(height: 10),
      WorkflowPanel(
        child: ExpansionTile(
          initiallyExpanded: true,
          tilePadding: EdgeInsets.zero,
          title: Text(strings.deliveryPackingSection, style: const TextStyle(fontWeight: FontWeight.bold)),
          children: [
            Row(
              children: [
                Expanded(child: _field(strings.deliveryCartonsCounted, entity, 'cartons', integer: true)),
                const SizedBox(width: 8),
                Expanded(child: _field(strings.piecesPerCarton, entity, 'unitsPerCarton', integer: true)),
              ],
            ),
            _field(strings.deliveryCarrierDeclaresLabel, entity, 'declaredCartons', integer: true),
            _field(strings.deliveryLabelText, entity, 'carrierLabel'),
            if (entity['declaredCartons'] != null && entity['declaredCartons'] != entity['cartons'])
              Text(strings.deliveryLabelMismatchHelp),
          ],
        ),
      ),
      const SizedBox(height: 10),
      WorkflowPanel(
        padding: EdgeInsets.zero,
        child: ListTile(
          leading: const WorkflowIcon(Icons.straighten),
          title: Text(strings.deliverySizeSection),
          subtitle: Text('${_volume(entity)} · ${_weight(entity)}'),
          trailing: const Icon(Icons.chevron_right, color: JahezColors.deep),
          onTap: () => _go(_Page.measure),
        ),
      ),
    ];
  }

  List<Widget> _measure() {
    final strings = WorkerStrings.of(context);
    final entity = product ?? row;
    return [
      WorkflowHeading(strings.deliverySizeSection, subtitle: deliveryContext),
      WorkflowPanel(
        color: JahezColors.lavender,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.deliveryCartonSize, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Align(
              child: Image.asset('assets/brand/carton-dimensions.png', height: 90),
            ),
            _select(
              strings.deliveryVolumeBasis,
              entity['cbmBasis'] as String?,
              {
                'row_total': strings.deliveryBasisRowTotal,
                'per_carton': strings.deliveryBasisPerCarton,
                'per_carton_dimensions': strings.deliveryBasisDimensions,
                '': strings.deliveryBasisUnknown,
              },
              (v) => _basis('cbmBasis', v, ['cbmValue', 'lengthCm', 'widthCm', 'heightCm']),
            ),
            if (entity['cbmBasis'] == 'per_carton_dimensions')
              Row(
                children: [
                  for (final (label, key) in [
                    (strings.deliveryLength, 'lengthCm'),
                    (strings.deliveryWidth, 'widthCm'),
                    (strings.deliveryHeight, 'heightCm'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _field(label, entity, key, number: true, suffix: 'cm'),
                      ),
                    ),
                ],
              )
            else if (entity['cbmBasis'] != null)
              _field(
                strings.deliveryVolume,
                entity,
                'cbmValue',
                number: true,
                suffix: entity['cbmBasis'] == 'per_carton' ? 'CBM / carton' : 'CBM / row',
              ),
          ],
        ),
      ),
      WorkflowSection(strings.deliveryGrossWeight),
      _select(
        strings.deliveryWeightBasis,
        entity['weightBasis'] as String?,
        {
          'row_total': strings.deliveryBasisRowTotal,
          'per_carton': strings.deliveryBasisPerCarton,
          '': strings.deliveryBasisUnknown,
        },
        (v) => _basis('weightBasis', v, ['weightValue']),
      ),
      if (entity['weightBasis'] != null)
        _field(
          strings.deliveryGrossWeight,
          entity,
          'weightValue',
          number: true,
          suffix: entity['weightBasis'] == 'per_carton' ? 'kg / carton' : 'kg / row',
        ),
      WorkflowPanel(
        color: JahezColors.lavender,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings.deliveryVolumeFor(entity['cartons'] as int? ?? 0)),
            Text(
              _volume(entity),
              style: const TextStyle(color: JahezColors.deep, fontWeight: FontWeight.bold, fontSize: 18),
            ),
            Text(strings.deliveryWeightFor(_weight(entity))),
          ],
        ),
      ),
    ];
  }

  void _basis(String key, String? value, List<String> clear) => setState(() {
    final entity = product ?? row;
    for (final k in clear) {
      entity.remove(k);
    }
    _change(entity, key, value);
  });

  List<Widget> _evidence() {
    final strings = WorkerStrings.of(context);
    final lineId = target;
    final kinds = lineId == null ? _deliveryKinds : _rowKinds;
    final rowIndex = lineId == null
        ? null
        : lines.indexWhere((r) => r['receiptLineId'] == lineId);
    return [
      WorkflowHeading(
        strings.deliveryEvidence,
        subtitle: lineId == null
            ? deliveryContext
            : strings.deliveryRowOf(rowIndex! + 1, lines.length),
      ),
      WorkflowPanel(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final kind in kinds)
              SizedBox(
                width: 104,
                child: _EvidenceTile(
                  kind: kind,
                  count: _count(lineId, kind),
                  photo: _thumb(lineId, kind),
                  photos: widget.photos,
                  label: photoKindLabel(strings, kind.name),
                  onTap: () => _capture(lineId, kind, _Page.evidence),
                ),
              ),
          ],
        ),
      ),
      if (lineId != null) ...[
        WorkflowSection(strings.deliveryDocuments),
        WorkflowPanel(
          child: Column(
            children: [
              for (final kind in [
                ReceiptPhotoKind.supplierReceipt,
                ReceiptPhotoKind.supplierInvoice,
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const WorkflowIcon(Icons.description_outlined),
                  title: Text(
                    kind == ReceiptPhotoKind.supplierReceipt
                        ? strings.supplierReceiptPhoto
                        : strings.supplierInvoicePhoto,
                  ),
                  trailing: Text(
                    _count(null, kind) > 0
                        ? strings.deliverySynced
                        : strings.deliveryAdd,
                  ),
                  onTap: () => _capture(null, kind, _Page.evidence),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      WorkflowPanel(
        color: JahezColors.lavender,
        child: Row(
          children: [
            const WorkflowIcon(Icons.lock_outline),
            const SizedBox(width: 10),
            Expanded(child: Text(strings.deliveryEvidencePrivate)),
          ],
        ),
      ),
    ];
  }

  List<Widget> _review() {
    final strings = WorkerStrings.of(context);
    return [
      WorkflowHeading(strings.deliveryReview, subtitle: deliveryContext),
      WorkflowSection(strings.deliveryCustomerCard),
      WorkflowPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(draft.customer, style: const TextStyle(fontWeight: FontWeight.bold)),
                if (data['customerId'] == null)
                  WorkflowBadge(strings.deliveryNameOnlyBadge, tone: WorkerTone.attention),
              ],
            ),
            if (data['shippingMark'] != null) Text(strings.deliveryShippingMarkValue(data['shippingMark'].toString())),
            if (data['receivingArea'] != null) Text(data['receivingArea'].toString()),
            Text(
              DateTime.parse(data['receivedAt'] as String).toLocal().toString().split('.').first,
            ),
          ],
        ),
      ),
      WorkflowSection(strings.deliverySummaryGoods),
      WorkflowPanel(
        child: Column(
          children: [
            for (final (at, r) in lines.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _thumbnail(r),
                title: Text(r['description'].toString()),
                subtitle: Text('${r['cartons']} · ${_volume(r)}'),
                trailing: const Icon(Icons.chevron_right, color: JahezColors.deep),
                onTap: () {
                  editingReview = true;
                  _edit(at);
                },
              ),
            const Divider(height: 18),
            Row(
              children: [
                Expanded(child: Text(strings.deliveryCountedCartons)),
                Text('${draft.cartons} · ${deliveryNumber(draft.cbm)} CBM',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: JahezColors.deep)),
              ],
            ),
          ],
        ),
      ),
      WorkflowSection(strings.deliveryEvidence),
      WorkflowPanel(
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final kind in [..._rowKinds, ..._deliveryKinds])
              if (pictures.any((p) => p.kind == kind.name))
                _chip(
                  '${pictures.where((p) => p.kind == kind.name).length} ${photoKindLabel(strings, kind.name)}',
                ),
            if (pictures.isEmpty) Text(strings.deliveryAddEvidence),
          ],
        ),
      ),
      OutlinedButton.icon(
        onPressed: () {
          target = null;
          evidenceReturn = _Page.review;
          _go(_Page.evidence);
        },
        icon: const Icon(Icons.camera_alt_outlined),
        label: Text(strings.deliveryAddEvidence),
      ),
      if (lines.any(
        (r) => r['declaredCartons'] != null && r['declaredCartons'] != r['cartons'],
      ))
        WorkflowPanel(
          color: const Color(0xfffff1df),
          child: Text(strings.deliveryLabelMismatchHelp),
        ),
      const SizedBox(height: 10),
      WorkflowPanel(
        color: JahezColors.lavender,
        child: Row(
          children: [
            const WorkflowIcon(Icons.cloud_upload_outlined),
            const SizedBox(width: 10),
            Expanded(child: Text(strings.deliverySavedDeviceNote)),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final step = switch (page) {
      _Page.arrival => 1,
      _Page.review || _Page.evidence => 3,
      _ => 2,
    };
    final children = switch (page) {
      _Page.arrival => _arrival(),
      _Page.goods => _goods(),
      _Page.editor => _editor(),
      _Page.measure => _measure(),
      _Page.evidence => _evidence(),
      _Page.review => _review(),
    };
    final (label, VoidCallback action) = switch (page) {
      _Page.arrival => (
        strings.deliveryCheckGoods,
        () => draft.customer.trim().isNotEmpty
            ? _go(_Page.goods)
            : _fail(strings.deliveryChooseCustomer),
      ),
      _Page.goods => (strings.deliveryReview, () {
        if (lines.isEmpty || !lines.every(CustomerDelivery.validLine)) {
          _fail(strings.deliveryCheckRowFail);
          return;
        }
        editingReview = false;
        _go(_Page.review);
      }),
      _Page.editor => (strings.deliverySaveRow, _saveProduct),
      _Page.measure => (
        strings.deliverySaveMeasure,
        () => CustomerDelivery.validLine(row)
            ? _go(editingReview ? _Page.review : _Page.goods)
            : _fail(strings.deliveryMeasureFail),
      ),
      _Page.evidence => (strings.deliveryDone, () => _go(evidenceReturn)),
      _Page.review => (
        online ? strings.deliverySubmitOffice : strings.deliverySaveDevice,
        _submit,
      ),
    };
    return PopScope(
      canPop: page == _Page.arrival,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: 118,
          leading: TextButton.icon(
            icon: const Icon(Icons.arrow_back_ios_new, size: 16),
            onPressed: _back,
            label: Text(
              switch (page) {
                _Page.arrival => strings.deliveryBack,
                _Page.goods => strings.deliveryArrival,
                _Page.editor || _Page.measure => strings.deliveryCheckGoods,
                _Page.evidence => strings.deliveryCheckGoods,
                _Page.review => strings.deliveryCheckGoods,
              },
              style: const TextStyle(fontSize: 12),
            ),
          ),
          centerTitle: true,
          title: WorkflowBadge(strings.deliveryStepOf(step, 3)),
          actions: [
            if (!online)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text(strings.deliveryOffline),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  key: ValueKey(page),
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                  children: [
                    ...children,
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(error!, style: const TextStyle(color: Colors.red)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(
                      onPressed: busy || !repo.active ? null : action,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      child: Text(label),
                    ),
                    if (page == _Page.goods)
                      TextButton(
                        onPressed: () async {
                          await _save();
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: Text(strings.deliverySaveDraft),
                      ),
                    if (page == _Page.review)
                      TextButton(
                        onPressed: () => _go(_Page.goods),
                        child: Text(strings.deliveryEditItems),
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

class _EvidenceTile extends StatelessWidget {
  const _EvidenceTile({
    required this.kind,
    required this.count,
    required this.photo,
    required this.photos,
    required this.onTap,
    this.label,
  });
  final ReceiptPhotoKind kind;
  final int count;
  final ReceiptPhoto? photo;
  final ReceiptPhotoController? photos;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: count > 0 ? JahezColors.lavender : Colors.white,
          border: Border.all(color: JahezColors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Stack(
              children: [
                photo == null
                    ? const Icon(Icons.photo_camera_outlined, size: 26, color: JahezColors.deep)
                    : FutureBuilder(
                        future: photos?.preview(photo!),
                        builder: (context, snapshot) => snapshot.data == null
                            ? const Icon(Icons.image_outlined, size: 26)
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.memory(snapshot.data!, width: 34, height: 34, fit: BoxFit.cover),
                              ),
                      ),
                if (count > 0)
                  Positioned(
                    top: -4,
                    right: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: JahezColors.deep,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        count.toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 10),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label ?? photoKindLabel(strings, kind.name),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
