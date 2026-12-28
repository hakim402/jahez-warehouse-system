import 'dart:async';
import 'customer_delivery_status.dart';

import 'package:flutter/material.dart';

import '../../../api/receipt_evidence.dart';
import '../../../app/worker_theme.dart';
import '../../../offline/customer_delivery.dart';
import '../../../offline/worker_database.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../photos/photo_capture.dart';
import '../../photos/receipt_photo_controller.dart';
import '../receiving_repository.dart';

Future<void> openDeliveryChoice(
  BuildContext context, {
  required ReceivingRepository repository,
  required ReceiptPhotoController? photos,
  required VoidCallback supplier,
  VoidCallback? onOffice,
}) async {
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
            const Text(
              'Delivery without order',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const Text('Whose goods are you receiving?'),
            const SizedBox(height: 12),
            for (final route in [
              (
                true,
                'Customer goods for export',
                'Count the cartons and submit for approval.',
                'home-receiving',
              ),
              (
                false,
                'Supplier delivery awaiting an order',
                'Capture the note for Office to link an order.',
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
      builder: (_) => drafts.isEmpty
          ? CustomerDeliveryScreen(
              repository: repository,
              photos: photos,
              draft: CustomerDelivery.create(),
              onOffice: onOffice,
            )
          : CustomerDeliveryList(
              repository: repository,
              photos: photos,
              drafts: drafts,
              onOffice: onOffice,
            ),
    ),
  );
}

class CustomerDeliveryList extends StatefulWidget {
  const CustomerDeliveryList({
    super.key,
    required this.repository,
    required this.photos,
    required this.drafts,
    this.onOffice,
  });
  final ReceivingRepository repository;
  final ReceiptPhotoController? photos;
  final List<CustomerDelivery> drafts;
  final VoidCallback? onOffice;
  @override
  State<CustomerDeliveryList> createState() => _CustomerDeliveryListState();
}

class _CustomerDeliveryListState extends State<CustomerDeliveryList> {
  late List<CustomerDelivery> drafts = widget.drafts;
  Future<void> _open(CustomerDelivery draft) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CustomerDeliveryScreen(
          repository: widget.repository,
          photos: widget.photos,
          draft: draft,
          onOffice: widget.onOffice,
        ),
      ),
    );
    final next = await widget.repository.customerDrafts();
    if (mounted) setState(() => drafts = next);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: workerWorkflowBackground,
    appBar: AppBar(),
    body: ListView(
      padding: workerWorkflowPadding,
      children: [
        WorkflowHeading(
          'Customer deliveries',
          subtitle: widget.repository.warehouseName,
        ),
        if (drafts.isNotEmpty) const WorkflowSection('On this device'),
        for (final draft in drafts)
          WorkflowPanel(
            child: ListTile(
              title: Text(
                draft.customer.isEmpty
                    ? 'Customer delivery draft'
                    : draft.customer,
              ),
              subtitle: Text(
                '${draft.lines.length} products · ${draft.cartons} cartons',
              ),
              trailing: const WorkflowBadge(
                'Draft',
                tone: WorkerTone.attention,
              ),
              onTap: () => _open(draft),
            ),
          ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: () => _open(CustomerDelivery.create()),
          child: const Text('New customer delivery'),
        ),
      ),
    ),
  );
}

enum _Page {
  arrival,
  search,
  name,
  goods,
  details,
  packing,
  measure,
  evidence,
  review,
}

class CustomerDeliveryScreen extends StatefulWidget {
  const CustomerDeliveryScreen({
    super.key,
    required this.repository,
    required this.photos,
    required this.draft,
    this.onOffice,
  });
  final ReceivingRepository repository;
  final ReceiptPhotoController? photos;
  final CustomerDelivery draft;
  final VoidCallback? onOffice;

  @override
  State<CustomerDeliveryScreen> createState() => _CustomerDeliveryScreenState();
}

class _CustomerDeliveryScreenState extends State<CustomerDeliveryScreen> {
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
  Future<List<Map<String, Object?>>>? lookup;
  String? target;
  ReceiptPhotoKind kind = ReceiptPhotoKind.cartonLabel;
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
    if (page == _Page.measure && mounted) setState(() {});
    if (entity != product) {
      unawaited(
        _save().catchError((Object e) {
          if (mounted) setState(() => error = 'Could not save draft.');
        }),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    if (lines.isNotEmpty) {
      final storedPage = data['_draftPage'];
      if (storedPage is String) {
        final resume = _Page.values
            .where((p) => p.name == storedPage)
            .firstOrNull;
        if (resume != null &&
            [
              _Page.goods,
              _Page.packing,
              _Page.measure,
              _Page.review,
            ].contains(resume)) {
          page = resume;
        }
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
      if (mounted) _fail('Could not save draft. Try again.');
    }
  }

  void _fail(String message) => setState(() => error = message);
  void _add() {
    if (lines.length >= 250) {
      _fail('Maximum 250 products.');
      return;
    }
    adding = true;
    product = CustomerDelivery.newLine();
    _go(_Page.details);
  }

  void _edit() {
    adding = false;
    product = Map.of(row);
    _go(_Page.details);
  }

  void _saveProduct() {
    if (!CustomerDelivery.validLine(product!)) {
      _fail('Enter a description, valid quantities and measurements.');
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

  void _nextProduct() {
    if (!CustomerDelivery.validLine(row)) {
      _fail('Check the carton count, packing and measurements.');
      return;
    }
    if (index < lines.length - 1 && !editingReview) {
      setState(() => index++);
      _save();
    } else {
      editingReview = false;
      _go(_Page.review);
    }
  }

  void _photo(String? id, ReceiptPhotoKind purpose, _Page back) {
    target = id;
    kind = purpose;
    evidenceReturn = back;
    _go(_Page.evidence);
  }

  Future<void> _capture() async {
    final controller = widget.photos;
    if (controller == null) return;
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => busy = true);
    try {
      await _save();
      await controller.captureCustomerEvidence(
        source: source,
        operationId: draft.id,
        lineId: target,
        kind: kind,
      );
      await _refreshPhotos();
      await _go(evidenceReturn);
    } catch (_) {
      if (mounted) _fail('Could not attach photo. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() async {
    if (busy || !repo.active) return;
    if (!draft.valid) {
      _fail('Check customer, product quantities and measurements.');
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
          ),
        ),
      );
    } catch (_) {
      if (mounted) _fail('Could not save delivery. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _back() async {
    switch (page) {
      case _Page.arrival:
        await _save();
        if (mounted) Navigator.pop(context);
        break;
      case _Page.search:
      case _Page.name:
        await _go(_Page.arrival);
        break;
      case _Page.goods:
        await _go(editingReview ? _Page.review : _Page.arrival);
        break;
      case _Page.details:
        product = null;
        await _go(_Page.goods);
        break;
      case _Page.packing:
      case _Page.measure:
        await _go(_Page.goods);
        break;
      case _Page.evidence:
        await _go(evidenceReturn);
        break;
      case _Page.review:
        await _go(_Page.goods);
        break;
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
  Widget _heading(String title, [String? subtitle]) =>
      WorkflowHeading(title, subtitle: subtitle);
  Widget _panel(List<Widget> children, {Color? color}) => WorkflowPanel(
    color: color ?? Colors.white,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
  Widget _tile(
    IconData icon,
    String title,
    String? detail,
    VoidCallback action, {
    bool compact = false,
  }) {
    return ListTile(
      dense: compact,
      visualDensity: compact ? VisualDensity.compact : null,
      minVerticalPadding: compact ? 4 : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: WorkflowIcon(icon),
      title: Text(title),
      subtitle: !compact && detail != null ? Text(detail) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (compact && detail != null)
            Text(
              detail,
              style: const TextStyle(fontSize: 12, color: JahezColors.muted),
            ),
          const Icon(Icons.chevron_right, color: JahezColors.deep),
        ],
      ),
      onTap: action,
    );
  }

  Widget _thumbnail(Map<String, Object?> item) {
    final photo = pictures
        .where(
          (p) =>
              p.orderLineId == item['receiptLineId'] &&
              (p.kind == ReceiptPhotoKind.line.name ||
                  p.kind == ReceiptPhotoKind.piece.name),
        )
        .firstOrNull;
    if (photo == null) {
      return Image.asset(
        'assets/brand/queue-carton.png',
        width: 40,
        height: 40,
      );
    }
    return FutureBuilder(
      future: widget.photos?.preview(photo),
      builder: (context, snapshot) => snapshot.data == null
          ? Image.asset('assets/brand/queue-carton.png', width: 40, height: 40)
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                snapshot.data!,
                width: 44,
                height: 44,
                fit: BoxFit.cover,
              ),
            ),
    );
  }

  Widget _strip(Map<String, Object?> item, {Widget? trailing}) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: JahezColors.lavender,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        _thumbnail(item),
        const SizedBox(width: 8),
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
        ?trailing,
      ],
    ),
  );
  Widget _summary() => _panel([
    Row(
      children: [
        for (final stat in [
          (draft.cartons.toString(), 'Counted cartons'),
          (
            deliveryNumber(draft.cbm),
            draft.incomplete ? 'Known CBM subtotal' : 'Total CBM',
          ),
          (lines.length.toString(), 'Products'),
        ])
          Expanded(
            child: Column(
              children: [
                Text(
                  stat.$1,
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                    color: JahezColors.deep,
                  ),
                ),
                Text(
                  stat.$2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
      ],
    ),
  ], color: JahezColors.lavender);
  String _weight(Map<String, Object?> item) {
    final v = item['weightValue'];
    if (v is! num) return 'Unknown';
    return '${deliveryNumber(v * (item['weightBasis'] == 'per_carton' ? (int.tryParse(item['cartons'].toString()) ?? 0) : 1))} kg';
  }

  String _volume(Map<String, Object?> item) {
    final v = CustomerDelivery.volume(item);
    return v == null ? 'Unknown' : '${deliveryNumber(v)} CBM';
  }

  String _kind(ReceiptPhotoKind k) => switch (k) {
    ReceiptPhotoKind.cartonLabel => 'Carton label',
    ReceiptPhotoKind.customerMark => 'Customer logo / mark',
    ReceiptPhotoKind.line || ReceiptPhotoKind.receipt => 'Goods photo',
    ReceiptPhotoKind.piece => 'Piece photo',
    ReceiptPhotoKind.damage => 'Damage photo',
    ReceiptPhotoKind.supplierReceipt => 'Supplier receipt',
    ReceiptPhotoKind.supplierInvoice => 'Supplier invoice',
  };
  bool _attached(String? id, ReceiptPhotoKind k) =>
      pictures.any((p) => p.orderLineId == id && p.kind == k.name);
  List<Widget> _arrival() => [
    _heading('Customer and arrival', repo.warehouseName),
    const WorkflowSection('Customer'),
    _panel([
      _tile(
        Icons.search,
        draft.customer.isEmpty ? 'Find a customer' : draft.customer,
        data['customerId'] != null
            ? 'Selected customer'
            : draft.customer.isEmpty
            ? 'Search by customer name or shipping mark'
            : 'Name only · Office will confirm',
        () {
          if (online) {
            lookup = repo.customers(query);
            _go(_Page.search);
          } else {
            _go(_Page.name);
          }
        },
      ),
    ]),
    TextButton(
      onPressed: () => _go(_Page.name),
      child: const Text('Enter name only'),
    ),
    const WorkflowSection('Arrival details'),
    _field('Shipping mark', data, 'shippingMark'),
    Row(
      children: [
        Expanded(child: _field('Receiving area', data, 'receivingArea')),
        const SizedBox(width: 8),
        Expanded(
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Received by'),
            child: Text(repo.workerName ?? 'Signed-in worker'),
          ),
        ),
      ],
    ),
    ListTile(
      title: const Text('Date and time'),
      subtitle: Text(
        DateTime.parse(
          data['receivedAt'] as String,
        ).toLocal().toString().split('.').first,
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
          setState(
            () => _change(
              data,
              'receivedAt',
              DateTime(
                date.year,
                date.month,
                date.day,
                time.hour,
                time.minute,
              ).toUtc().toIso8601String(),
            ),
          );
        }
      },
    ),
    ExpansionTile(
      title: const Text('Sender, carrier and tracking'),
      children: [
        _field('Sender', data, 'sender'),
        _field('Carrier', data, 'carrier'),
        _field('Tracking reference', data, 'trackingReference'),
        _field('Arrival note', data, 'workerNote'),
      ],
    ),
  ];
  List<Widget> _goods() => [
    _heading('Check goods', deliveryContext),
    if (lines.isEmpty)
      _panel([const Text('Add one row per product and packing size.')])
    else ...[
      _strip(
        row,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: index > 0 ? () => setState(() => index--) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${index + 1} of ${lines.length}'),
            IconButton(
              onPressed: index < lines.length - 1
                  ? () => setState(() => index++)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      _panel([
        const Text(
          'How many cartons arrived?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => setState(
                () => _change(
                  row,
                  'cartons',
                  ((int.tryParse(row['cartons'].toString()) ?? 1) - 1).clamp(
                    1,
                    2147483647,
                  ),
                ),
              ),
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: TextFormField(
                key: ValueKey((index, row['cartons'])),
                initialValue: row['cartons'].toString(),
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                  color: JahezColors.deep,
                ),
                onFieldSubmitted: (v) => setState(
                  () => _change(row, 'cartons', int.tryParse(v) ?? 0),
                ),
                onChanged: (v) => _change(row, 'cartons', int.tryParse(v) ?? 0),
              ),
            ),
            IconButton.filledTonal(
              onPressed: () => setState(
                () => _change(
                  row,
                  'cartons',
                  ((int.tryParse(row['cartons'].toString()) ?? 0) + 1).clamp(
                    1,
                    2147483647,
                  ),
                ),
              ),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        Text(
          row['declaredCartons'] == null
              ? 'Carrier count unknown'
              : 'Carrier label declares ${row['declaredCartons']} cartons',
          textAlign: TextAlign.center,
        ),
      ], color: JahezColors.lavender),
      const SizedBox(height: 10),
      _panel([
        _tile(
          Icons.inventory_2_outlined,
          'Packing details',
          row['unitsPerCarton'] == null
              ? null
              : '${row['unitsPerCarton']} pcs / carton',
          () => _go(_Page.packing),
          compact: true,
        ),
        _tile(
          Icons.straighten,
          'Size and weight',
          _volume(row),
          () => _go(_Page.measure),
          compact: true,
        ),
        _tile(
          Icons.edit_outlined,
          'Product details',
          null,
          _edit,
          compact: true,
        ),
      ]),
      const WorkflowSection('Photos'),
      _panel([
        for (final k in [ReceiptPhotoKind.line, ReceiptPhotoKind.piece])
          _tile(
            Icons.camera_alt_outlined,
            _kind(k),
            _attached(row['receiptLineId'] as String, k) ? 'Attached' : 'Add',
            () => _photo(row['receiptLineId'] as String, k, _Page.goods),
            compact: true,
          ),
      ]),
    ],
    TextButton.icon(
      onPressed: _add,
      icon: const Icon(Icons.add),
      label: const Text('Add another product'),
    ),
  ];
  List<Widget> _details() => [
    _heading(adding ? 'Add a product' : 'Product details', deliveryContext),
    _field('Product description', product!, 'description'),
    const Text('A catalog match is optional.'),
    _field('Model number', product!, 'modelNo'),
    _field('Actual cartons counted', product!, 'cartons', integer: true),
    _field('Brand', product!, 'brand'),
    _field('Material', product!, 'material'),
    _field('Row shipping mark', product!, 'shippingMark'),
    _select(
      'Condition',
      product!['condition'] as String?,
      {'ok': 'Good', 'damaged': 'Damaged'},
      (v) => setState(() => _change(product!, 'condition', v)),
    ),
    _field('Observation', product!, 'observation'),
  ];
  List<Widget> _packing() => [
    _heading('Packing details', deliveryContext),
    _strip(row),
    const WorkflowSection('Received packing'),
    _panel([
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _field('Actual cartons', row, 'cartons', integer: true),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _field(
              'Pieces per carton',
              row,
              'unitsPerCarton',
              integer: true,
            ),
          ),
        ],
      ),
    ]),
    const WorkflowSection('Carrier label'),
    _panel([
      _field('Declared cartons', row, 'declaredCartons', integer: true),
      _field('Label text', row, 'carrierLabel'),
    ]),
    if (row['declaredCartons'] != null &&
        row['declaredCartons'] != row['cartons'])
      const WorkflowPanel(
        color: Color(0xfffff1df),
        child: Text(
          'Count differs from the carrier label. Only physically counted cartons enter the delivery total.',
        ),
      ),
  ];
  void _basis(String key, String? value, List<String> clear) => setState(() {
    for (final k in clear) {
      row.remove(k);
    }
    _change(row, key, value);
  });
  List<Widget> _measure() => [
    _heading('Size and weight'),
    _strip(row, trailing: Text('${row['cartons']} cartons')),
    const SizedBox(height: 10),
    _panel([
      const Text(
        'Carton size',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      Image.asset('assets/brand/carton-dimensions.png', height: 90),
      _select(
        'Volume basis',
        row['cbmBasis'] as String?,
        {
          'row_total': 'Total for row',
          'per_carton': 'Per carton',
          'per_carton_dimensions': 'Dimensions per carton',
          '': 'Unknown',
        },
        (v) => _basis('cbmBasis', v, [
          'cbmValue',
          'lengthCm',
          'widthCm',
          'heightCm',
        ]),
      ),
      if (row['cbmBasis'] == 'per_carton_dimensions')
        Row(
          children: [
            for (final (label, key) in [
              ('Length', 'lengthCm'),
              ('Width', 'widthCm'),
              ('Height', 'heightCm'),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _field(label, row, key, number: true, suffix: 'cm'),
                ),
              ),
          ],
        )
      else if (row['cbmBasis'] != null)
        _field(
          'Volume',
          row,
          'cbmValue',
          number: true,
          suffix: row['cbmBasis'] == 'per_carton'
              ? 'CBM / carton'
              : 'CBM / row',
        ),
    ], color: JahezColors.lavender),
    const WorkflowSection('Gross weight'),
    _select(
      'Weight basis',
      row['weightBasis'] as String?,
      {'row_total': 'Total for row', 'per_carton': 'Per carton', '': 'Unknown'},
      (v) => _basis('weightBasis', v, ['weightValue']),
    ),
    if (row['weightBasis'] != null)
      _field(
        'Gross weight',
        row,
        'weightValue',
        number: true,
        suffix: row['weightBasis'] == 'per_carton' ? 'kg / carton' : 'kg / row',
      ),
    _panel([
      Text('Volume for ${row['cartons']} cartons'),
      Text(
        _volume(row),
        style: const TextStyle(
          color: JahezColors.deep,
          fontWeight: FontWeight.bold,
        ),
      ),
      Text('Gross weight for row · ${_weight(row)}'),
    ]),
  ];
  List<Widget> _review() => [
    _heading('Photos and confirm', deliveryContext),
    const WorkflowSection('Delivery summary'),
    _summary(),
    const WorkflowSection('Receipt photos'),
    if (pictures.isNotEmpty)
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in pictures)
            SizedBox(
              width: 145,
              child: Column(
                children: [
                  FutureBuilder(
                    future: widget.photos?.preview(p),
                    builder: (context, snapshot) => snapshot.data == null
                        ? const Icon(Icons.image_outlined, size: 44)
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(
                              snapshot.data!,
                              height: 90,
                              width: 145,
                              fit: BoxFit.cover,
                            ),
                          ),
                  ),
                  Text(
                    '${p.orderLineId == null ? 'Whole delivery' : 'Item ${lines.indexWhere((r) => r['receiptLineId'] == p.orderLineId) + 1}'} · ${_kind(ReceiptPhotoKind.values.byName(p.kind))}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
      ),
    OutlinedButton.icon(
      onPressed: () => _photo(
        lines.first['receiptLineId'] as String,
        ReceiptPhotoKind.cartonLabel,
        _Page.review,
      ),
      icon: const Icon(Icons.camera_alt_outlined),
      label: const Text('Add evidence'),
    ),
    const Text(
      'Optional: customer mark, supplier paperwork or handwritten voucher.',
    ),
    const WorkflowSection('Items'),
    _panel([
      for (final (i, r) in lines.indexed)
        _tile(
          Icons.inventory_2_outlined,
          r['description'].toString(),
          '${r['cartons']} cartons · ${_volume(r)} for row',
          () {
            index = i;
            editingReview = true;
            _go(_Page.goods);
          },
        ),
    ]),
    for (final r in lines.where(
      (r) =>
          r['declaredCartons'] != null && r['declaredCartons'] != r['cartons'],
    ))
      WorkflowPanel(
        color: const Color(0xfffff1df),
        child: Text(
          'Carrier label discrepancy · ${r['description']} · ${r['cartons']} counted, ${r['declaredCartons']} declared.',
        ),
      ),
  ];
  List<Widget> _evidence() {
    final kinds = target == null
        ? [
            ReceiptPhotoKind.customerMark,
            ReceiptPhotoKind.supplierReceipt,
            ReceiptPhotoKind.supplierInvoice,
          ]
        : [
            ReceiptPhotoKind.cartonLabel,
            ReceiptPhotoKind.line,
            ReceiptPhotoKind.piece,
            ReceiptPhotoKind.damage,
            ReceiptPhotoKind.customerMark,
          ];
    return [
      _heading('Add evidence', deliveryContext),
      _select(
        'Attach to',
        target ?? '',
        {
          '': 'Whole delivery',
          for (final (i, r) in lines.indexed)
            r['receiptLineId'] as String: 'Item ${i + 1} · ${r['description']}',
        },
        (v) => setState(() {
          target = v == '' ? null : v;
          kind = target == null
              ? ReceiptPhotoKind.customerMark
              : ReceiptPhotoKind.cartonLabel;
        }),
      ),
      _select(
        'Photo type',
        kind.name,
        {for (final k in kinds) k.name: _kind(k)},
        (v) => setState(() => kind = ReceiptPhotoKind.values.byName(v!)),
      ),
      _panel([
        const Icon(
          Icons.photo_camera_outlined,
          size: 75,
          color: JahezColors.deep,
        ),
        const Text('Choose a photo to attach.', textAlign: TextAlign.center),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final step = page.index <= _Page.name.index
        ? 1
        : page == _Page.review || page == _Page.evidence
        ? 3
        : 2;
    final children = switch (page) {
      _Page.arrival => _arrival(),
      _Page.search => [
        _heading('Find a customer', repo.warehouseName),
        TextField(
          decoration: const InputDecoration(labelText: 'Name or shipping mark'),
          onChanged: (v) => setState(() => lookup = repo.customers(v)),
        ),
        FutureBuilder(
          future: lookup,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text(
                'Customer lookup unavailable. Enter a name only.',
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return Column(
              children: [
                for (final c in snapshot.data!)
                  ListTile(
                    title: Text(c['name'].toString()),
                    subtitle: Text(c['shippingMark']?.toString() ?? ''),
                    onTap: () {
                      data.remove('proposedCustomerName');
                      data['customerId'] = c['id'];
                      data['customerName'] = c['name'];
                      if (c['shippingMark'] != null) {
                        data['shippingMark'] = c['shippingMark'];
                      }
                      _go(_Page.arrival);
                    },
                  ),
              ],
            );
          },
        ),
      ],
      _Page.name => [
        _heading('Enter customer name', repo.warehouseName),
        if (!online)
          const WorkflowBadge(
            'Offline · Office will match the name after sync',
            tone: WorkerTone.attention,
          ),
        TextFormField(
          initialValue: draft.customer,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Customer name'),
          onChanged: (v) {
            data.remove('customerId');
            data.remove('customerName');
            _change(data, 'proposedCustomerName', v);
          },
        ),
      ],
      _Page.goods => _goods(),
      _Page.details => _details(),
      _Page.packing => _packing(),
      _Page.measure => _measure(),
      _Page.review => _review(),
      _Page.evidence => _evidence(),
    };
    final (label, VoidCallback action) = switch (page) {
      _Page.arrival => (
        'Check goods',
        () => draft.customer.trim().isNotEmpty
            ? _go(_Page.goods)
            : _fail('Choose or enter a customer.'),
      ),
      _Page.search => ('Enter name only', () => _go(_Page.name)),
      _Page.name => (
        'Use this name',
        () {
          final name = draft.customer.trim();
          if (name.isEmpty) {
            _fail('Enter a customer name.');
            return;
          }
          data.remove('customerId');
          data.remove('customerName');
          data['proposedCustomerName'] = name;
          _go(_Page.arrival);
        },
      ),
      _Page.goods => (
        lines.isEmpty
            ? 'Add a product'
            : index < lines.length - 1 && !editingReview
            ? 'Next item'
            : 'Photos and confirm',
        lines.isEmpty ? _add : _nextProduct,
      ),
      _Page.details => ('Save product', _saveProduct),
      _Page.packing => (
        'Save packing',
        () => CustomerDelivery.validLine(row)
            ? _go(_Page.goods)
            : _fail('Enter valid carton and packing values.'),
      ),
      _Page.measure => (
        'Save measurements',
        () => CustomerDelivery.validLine(row)
            ? _go(_Page.goods)
            : _fail('Enter positive measurements or select Unknown.'),
      ),
      _Page.evidence => ('Add photo', _capture),
      _Page.review => (
        online ? 'Submit to office' : 'Save on this device',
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
            label: Text(switch (page) {
              _Page.goods || _Page.name || _Page.search => 'Arrival',
              _Page.details ||
              _Page.packing ||
              _Page.measure ||
              _Page.review => 'Check goods',
              _Page.evidence => 'Photos',
              _Page.arrival => 'Back',
            }, style: const TextStyle(fontSize: 12)),
          ),
          centerTitle: true,
          title: WorkflowBadge('Step $step of 3'),
          actions: [
            if (!online)
              const Padding(
                padding: EdgeInsets.only(right: 10),
                child: Text('Offline'),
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
                        child: Text(
                          error!,
                          style: const TextStyle(color: Colors.red),
                        ),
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
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: Text(label),
                    ),
                    if (page == _Page.goods)
                      TextButton(
                        onPressed: () async {
                          await _save();
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: const Text('Save draft on device'),
                      ),
                    if (page == _Page.review)
                      TextButton(
                        onPressed: () => _go(_Page.goods),
                        child: const Text('Edit items'),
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
