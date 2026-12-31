import 'dart:async';
import 'customer_delivery_arrival.dart';
import 'customer_delivery_detail_sheet.dart';
import 'delivery_choice_sheet.dart';
import 'customer_delivery_status.dart';

import 'package:flutter/material.dart';

import '../../../api/receipt_evidence.dart';
import '../../../api/receipt_sync.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/customer_delivery.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../../shared/widgets/worker_photo_preview.dart';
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
  final choice = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => const DeliveryChoiceSheet(),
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

class _CustomerDeliveryHomeState extends State<CustomerDeliveryHome>
    with WidgetsBindingObserver {
  late List<CustomerDelivery> drafts = widget.drafts;
  List<LocalReceipt> submitted = const [];
  final _current = <String, ReceiptAcknowledgment>{};
  bool _loading = false, _reloadAgain = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.repository.sync.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.sync.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _changed();
  }

  void _changed() => unawaited(_reload());

  Future<void> _reload() async {
    if (!mounted) return;
    if (!widget.repository.active) {
      setState(() {
        submitted = [];
        _current.clear();
      });
      return;
    }
    if (_loading) {
      _reloadAgain = true;
      return;
    }
    _loading = true;
    try {
      final history = await widget.repository.sync.history();
      if (!mounted || !widget.repository.active) return;
      final deliveries = history.where((r) => r.customerDelivery).toList();
      setState(() {
        submitted = deliveries;
        _current.removeWhere(
          (id, _) => !deliveries.any((r) => r.operationId == id),
        );
      });
      // The submission acknowledgment is immutable. Resolve current stock state
      // separately, with bounded parallel requests and a saved-status fallback.
      for (var i = 0; i < deliveries.length; i += 4) {
        await Future.wait(
          deliveries.skip(i).take(4).map((receipt) async {
            final original = receipt.acknowledgment;
            if (original == null) return;
            try {
              final latest = await widget.repository.sync.currentReceipt(
                original,
              );
              if (!mounted || !widget.repository.active || latest == null) {
                return;
              }
              setState(() => _current[receipt.operationId] = latest);
            } catch (_) {
              // Offline or unavailable: retain the last verified state on this page.
            }
          }),
        );
        if (!mounted || !widget.repository.active) return;
      }
    } catch (_) {
      // Keep locally available delivery history when a refresh cannot complete.
    } finally {
      _loading = false;
      if (_reloadAgain && mounted) {
        _reloadAgain = false;
        _changed();
      }
    }
  }

  ReceiptAcknowledgment? _status(LocalReceipt receipt) =>
      _current[receipt.operationId] ?? receipt.acknowledgment;

  String? _deletingDraft;

  Future<void> _deleteDraft(CustomerDelivery draft) async {
    if (_deletingDraft != null) return;
    final s = WorkerStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.deliveryDeleteDraft),
        content: Text(s.deliveryDeleteDraftHelp),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              s.deliveryDeleteDraft,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !widget.repository.active) return;
    setState(() => _deletingDraft = draft.id);
    try {
      final deleted = await widget.repository.deleteCustomerDraft(draft.id);
      if (!mounted) return;
      if (deleted) {
        setState(
          () => drafts = drafts.where((item) => item.id != draft.id).toList(),
        );
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.deliveryDeleteDraftFail)));
      }
      await _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.deliveryDeleteDraftFail)));
      }
    } finally {
      if (mounted) setState(() => _deletingDraft = null);
    }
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
    final s = WorkerStrings.of(context);
    final held = submitted
        .where((r) => _status(r)?.stockState == 'held')
        .length;
    final approved = submitted
        .where((r) => _status(r)?.stockState == 'released')
        .length;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(backgroundColor: workerWorkflowBackground),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
        children: [
          WorkflowHero(
            title: s.deliveryHomeTitle,
            subtitle: widget.repository.warehouseName,
            illustration: 'assets/brand/dispatch-customer.png',
            illustrationSize: const Size(76, 68),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, tile) in [
                (
                  drafts.length,
                  s.deliveryDraftsLabel,
                  Icons.edit_note,
                  WorkerTone.accent,
                ),
                (
                  held,
                  s.deliveryHeldLabel,
                  Icons.schedule,
                  WorkerTone.attention,
                ),
                (
                  approved,
                  s.deliveryApprovedLabel,
                  Icons.task_alt,
                  WorkerTone.success,
                ),
              ].indexed) ...[
                if (index > 0) const SizedBox(width: 8),
                Expanded(
                  child: WorkflowPanel(
                    child: Column(
                      children: [
                        Icon(tile.$3, color: tile.$4.foreground, size: 21),
                        const SizedBox(height: 6),
                        Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatDecimal(tile.$1),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: JahezColors.deep),
                        ),
                        const SizedBox(height: 2),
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
            ],
          ),
          if (drafts.isNotEmpty) ...[
            _DeliverySection(
              s.deliveryOnDevice,
              s.deliveryDraftCount(drafts.length),
            ),
            for (final draft in drafts)
              _DeliveryCard(
                title: draft.customer.isEmpty
                    ? s.deliveryDraftTitle
                    : draft.customer,
                detail:
                    '${s.deliveryCartonsValue(draft.cartons)} · ${s.deliveryProductItems(draft.lines.length)}',
                badge: s.deliveryDraftBadge,
                isDraft: true,
                tone: WorkerTone.neutral,
                onTap: () {
                  if (_deletingDraft == null) _openDraft(draft);
                },
                onDelete: _deletingDraft == null
                    ? () => _deleteDraft(draft)
                    : null,
              ),
          ],
          if (submitted.isNotEmpty) ...[
            _DeliverySection(
              s.deliveryWithOffice,
              s.deliveryCount(submitted.length),
            ),
            for (final receipt in submitted)
              Builder(
                builder: (context) {
                  final draft = CustomerDelivery(receipt.payload);
                  final released = _status(receipt)?.stockState == 'released';
                  final queued = receipt.acknowledgment == null;
                  return _DeliveryCard(
                    title: draft.customer.isEmpty
                        ? s.deliveryRouteCustomer
                        : draft.customer,
                    detail: receipt.reference,
                    cartons: s.deliveryCartonsValue(draft.cartons),
                    badge: queued
                        ? s.deliveryQueued
                        : released
                        ? s.deliveryApprovedLabel
                        : s.deliveryHeldLabel,
                    tone: released ? WorkerTone.success : WorkerTone.attention,
                    onTap: () => _openReceipt(receipt),
                  );
                },
              ),
            if (held > 0) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: WorkerTone.attention.foreground,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      s.deliveryHeldNote,
                      style: TextStyle(
                        fontSize: 12,
                        color: WorkerTone.attention.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
      bottomNavigationBar: WorkflowFooter(
        child: FilledButton.icon(
          onPressed: () => _openDraft(CustomerDelivery.create()),
          icon: const Icon(Icons.add),
          label: Text(s.deliveryNew),
        ),
      ),
    );
  }
}

class _DeliverySection extends StatelessWidget {
  const _DeliverySection(this.title, this.count);
  final String title, count;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontSize: 17),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(
              count,
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 12, color: JahezColors.muted),
            ),
          ),
        ),
      ],
    ),
  );
}

class _DeliveryCard extends StatelessWidget {
  const _DeliveryCard({
    required this.title,
    required this.detail,
    required this.badge,
    required this.tone,
    required this.onTap,
    this.cartons,
    this.isDraft = false,
    this.onDelete,
  });
  final String title, detail, badge;
  final String? cartons;
  final bool isDraft;
  final WorkerTone tone;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: WorkflowPanel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (isDraft)
                const WorkflowIcon(Icons.edit_note, big: true)
              else
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: JahezColors.lavender,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Image.asset(
                    'assets/brand/dispatch-customer.png',
                    excludeFromSemantics: true,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final compact =
                        box.maxWidth < 280 ||
                        MediaQuery.textScalerOf(context).scale(14) > 20;
                    final label = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          style: const TextStyle(
                            fontSize: 12,
                            color: JahezColors.muted,
                          ),
                        ),
                      ],
                    );
                    final badges = Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (cartons != null) WorkflowBadge(cartons!),
                        WorkflowBadge(badge, tone: tone),
                      ],
                    );
                    return compact
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              label,
                              const SizedBox(height: 7),
                              badges,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: label),
                              const SizedBox(width: 8),
                              badges,
                            ],
                          );
                  },
                ),
              ),
              if (isDraft)
                IconButton(
                  tooltip: WorkerStrings.of(context).deliveryDeleteDraft,
                  onPressed: onDelete,
                  icon: Icon(
                    Icons.delete_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right,
                size: 21,
                color: JahezColors.muted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

enum _Page { arrival, goods, measure, evidence, review }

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
  _Page page = _Page.arrival;
  _Page evidenceReturn = _Page.review;
  bool editingReview = false;
  bool attempted = false;
  Map<String, Object?>? product;
  String? error;
  String? target;
  List<ReceiptPhoto> pictures = [];
  bool busy = false;
  bool _sizeOpen = true;
  bool _weightOpen = false;
  bool _sizeOptions = false;
  final _goodsScroll = ScrollController();
  final _productKeys = <String, GlobalKey>{};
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
    unawaited(
      _save().catchError((Object _) {
        if (mounted) _fail(WorkerStrings.of(context).deliverySaveDraftFail);
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    if (lines.isNotEmpty) {
      // The row editor, measurements and evidence use transient UI state.
      // A saved delivery can resume at review or at its saved goods rows.
      page = switch (data['_draftPage']) {
        'arrival' => _Page.arrival,
        'review' => _Page.review,
        _ => _Page.goods,
      };
      index = (data['_draftIndex'] as int? ?? 0).clamp(0, lines.length - 1);
    }
    widget.photos?.addListener(_refreshPhotos);
    _refreshPhotos();
  }

  @override
  void dispose() {
    _goodsScroll.dispose();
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
          if (next == _Page.goods) product = null;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) _fail(WorkerStrings.of(context).deliverySaveDraftFail);
    }
  }

  void _fail(String message) => setState(() => error = message);

  Future<void> _toGoods() async {
    if (lines.isEmpty) lines.add(CustomerDelivery.newLine());
    await _go(_Page.goods);
  }

  void _add() {
    final s = WorkerStrings.of(context);
    if (lines.length >= 250) {
      _fail(s.deliveryMaxRows);
      return;
    }
    setState(() {
      lines.add(CustomerDelivery.newLine());
      index = lines.length - 1;
      error = null;
    });
    unawaited(
      _save().catchError((Object _) {
        if (mounted) _fail(s.deliverySaveDraftFail);
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rowContext =
          _productKeys[lines.last['receiptLineId']]?.currentContext;
      if (rowContext != null) {
        Scrollable.ensureVisible(
          rowContext,
          alignment: 0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _reviewDelivery() {
    if (!draft.valid) {
      setState(() => attempted = true);
      setState(() => error = null);
      final invalid = lines
          .where((item) => !CustomerDelivery.validLine(item))
          .firstOrNull;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || invalid == null) return;
        final rowContext =
            _productKeys[invalid['receiptLineId']]?.currentContext;
        if (rowContext != null) {
          Scrollable.ensureVisible(
            rowContext,
            alignment: 0,
            duration: const Duration(milliseconds: 220),
          );
        }
      });
      return;
    }
    editingReview = false;
    _go(_Page.review);
  }

  int _count(String? lineId, ReceiptPhotoKind kind) => pictures
      .where((p) => p.orderLineId == lineId && p.kind == kind.name)
      .length;

  ReceiptPhoto? _thumb(String? lineId, ReceiptPhotoKind kind) => pictures
      .where((p) => p.orderLineId == lineId && p.kind == kind.name)
      .firstOrNull;

  Future<void> _capture(
    String? lineId,
    ReceiptPhotoKind kind,
    _Page back,
  ) async {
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
      case _Page.measure:
        await _go(_Page.goods);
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
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        errorText:
            page == _Page.goods &&
                key == 'description' &&
                attempted &&
                (map[key] as String? ?? '').trim().isEmpty
            ? WorkerStrings.of(context).deliveryDescriptionRequired
            : null,
      ),
      onChanged: (value) {
        if (page == _Page.measure && value.isNotEmpty) {
          if (['lengthCm', 'widthCm', 'heightCm'].contains(key)) {
            map['cbmBasis'] ??= 'per_carton_dimensions';
          }
          if (key == 'weightValue') map['weightBasis'] ??= 'per_carton';
        }
        _change(
          map,
          key,
          value.isEmpty
              ? null
              : integer
              ? int.tryParse(value) ?? value
              : number
              ? double.tryParse(value) ?? value
              : value,
        );
      },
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

  Widget _thumbnail(Map<String, Object?> item) {
    final photo = _thumb(
      item['receiptLineId'] as String?,
      ReceiptPhotoKind.line,
    );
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

  String _weight(Map<String, Object?> item) {
    final v = item['weightValue'];
    if (v is! num) return WorkerStrings.of(context).deliveryUnknownWeight;
    final total =
        v *
        (item['weightBasis'] == 'per_carton'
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

  void _updateArrival(Map<String, Object?> changes) {
    setState(() {
      for (final entry in changes.entries) {
        if (entry.value == null || entry.value == '') {
          data.remove(entry.key);
        } else {
          data[entry.key] = entry.value;
        }
      }
    });
    unawaited(
      _save().catchError((Object _) {
        if (mounted) _fail(WorkerStrings.of(context).deliverySaveDraftFail);
      }),
    );
  }

  Future<void> _rowPhotos(int at) async {
    final s = WorkerStrings.of(context);
    final item = lines[at];
    final id = item['receiptLineId'] as String;
    final kind = await showModalBottomSheet<ReceiptPhotoKind>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.deliveryRowPhotos,
                    style: Theme.of(ctx).textTheme.headlineSmall,
                  ),
                ),
                CloseButton(onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _thumbnail(item),
              title: Text(item['description'].toString()),
              subtitle: Text(
                [
                  s.deliveryRowOf(at + 1, lines.length),
                  if (item['modelNo'] != null) item['modelNo'],
                ].join(' · '),
              ),
            ),
            const Divider(),
            for (final k in _rowKinds)
              Builder(
                builder: (context) {
                  final (ic, hint) = switch (k) {
                    ReceiptPhotoKind.cartonLabel => (
                      Icons.qr_code_scanner,
                      s.deliveryPhotoLabelHint,
                    ),
                    ReceiptPhotoKind.line => (
                      Icons.inventory_2_outlined,
                      s.deliveryPhotoItemHint,
                    ),
                    ReceiptPhotoKind.piece => (
                      Icons.category_outlined,
                      s.deliveryPhotoPieceHint,
                    ),
                    ReceiptPhotoKind.damage => (
                      Icons.warning_amber,
                      s.deliveryPhotoDamageHint,
                    ),
                    _ => (Icons.image_outlined, s.deliveryPhotoMarkHint),
                  };
                  final count = _count(id, k);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: WorkflowIcon(ic),
                    title: Text(photoKindLabel(s, k.name)),
                    subtitle: Text(hint),
                    trailing: Text(
                      count == 0 ? s.deliveryAdd : s.deliverySavedCount(count),
                    ),
                    onTap: () => Navigator.pop(ctx, k),
                  );
                },
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    final saved = pictures
        .where((p) => p.orderLineId == id && p.kind == kind.name)
        .toList();
    if (saved.isNotEmpty) {
      final add = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              ListTile(
                title: Text(photoKindLabel(s, kind.name)),
                subtitle: Text(item['description'].toString()),
                trailing: const CloseButton(),
              ),
              for (final p in saved)
                FutureBuilder(
                  future: widget.photos?.preview(p),
                  builder: (context, snapshot) => snapshot.data == null
                      ? const Icon(Icons.image_outlined)
                      : Image.memory(
                          snapshot.data!,
                          height: 180,
                          fit: BoxFit.contain,
                        ),
                ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(s.deliveryAddPhoto),
              ),
            ],
          ),
        ),
      );
      if (add != true || !mounted) return;
    }
    await _capture(id, kind, _Page.goods);
  }

  Widget _counter(Map<String, Object?> item) => _CartonStepper(
    key: ValueKey(item['receiptLineId']),
    value: int.tryParse(item['cartons'].toString()) ?? 0,
    label: WorkerStrings.of(context).deliveryCartonsCounted,
    onChanged: (v) => _change(item, 'cartons', v),
  );

  Widget _optionalRow(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback action,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: 48,
    leading: WorkflowIcon(icon),
    title: Text(
      title,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
    ),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
    trailing: const Icon(Icons.chevron_right, size: 20),
    onTap: action,
  );

  Future<void> _rowDetails(int at, {required bool packing}) async {
    final s = WorkerStrings.of(context);
    final original = lines[at];
    final values = Map<String, Object?>.of(original);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => CustomerDeliveryDetailSheet(
        values: values,
        packing: packing,
        productNumber: at + 1,
        measurementSummary:
            CustomerDelivery.volume(original) == null &&
                original['weightBasis'] == null
            ? s.reviewNotAdded
            : '${_volume(original)} · ${_weight(original)}',
      ),
    );
    if (saved == null || !mounted || !repo.active) return;
    // Optional sheet edits are committed together; dismissing leaves the row intact.
    setState(() {
      original.clear();
      original.addAll(values);
      index = at;
      product = original;
    });
    try {
      await _save();
      if (saved == false && mounted) await _go(_Page.measure);
    } catch (_) {
      if (mounted) _fail(s.deliverySaveDraftFail);
    }
  }

  List<Widget> _goods() {
    final s = WorkerStrings.of(context);
    return [
      WorkflowHero(
        title: s.simpleGoodsTitle,
        subtitle: deliveryContext,
        illustration: 'assets/brand/stock-cartons.png',
        illustrationSize: const Size(72, 64),
      ),
      const SizedBox(height: 12),
      for (final (at, item) in lines.indexed) ...[
        WorkflowPanel(
          key: _productKeys.putIfAbsent(
            item['receiptLineId'] as String,
            () => GlobalKey(),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.simpleProduct(at + 1),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (lines.length > 1 &&
                      (item['description'] as String? ?? '').trim().isEmpty &&
                      !pictures.any(
                        (p) => p.orderLineId == item['receiptLineId'],
                      ))
                    IconButton(
                      tooltip: s.simpleRemoveProduct,
                      onPressed: () async {
                        final remove = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(s.simpleRemoveProduct),
                            content: Text(s.simpleRemoveHelp),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(
                                  MaterialLocalizations.of(
                                    ctx,
                                  ).cancelButtonLabel,
                                ),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(s.simpleRemoveProduct),
                              ),
                            ],
                          ),
                        );
                        if (remove == true && mounted && repo.active) {
                          setState(() {
                            lines.removeAt(at);
                            index = index.clamp(0, lines.length - 1);
                          });
                          try {
                            await _save();
                          } catch (_) {
                            if (mounted) _fail(s.deliverySaveDraftFail);
                          }
                        }
                      },
                      icon: const Icon(Icons.delete_outline, size: 19),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _field(s.deliveryDescription, item, 'description'),
              Text(
                s.deliveryCountedCartons,
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 7),
              Align(
                alignment: AlignmentDirectional.center,
                child: _counter(item),
              ),
              const SizedBox(height: 12),
              Text(s.deliveryCondition, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  selectedBackgroundColor: item['condition'] == 'damaged'
                      ? WorkerTone.attention.background
                      : WorkerTone.success.background,
                ),
                segments: [
                  ButtonSegment(
                    value: 'ok',
                    label: Text(s.deliveryConditionOk),
                  ),
                  ButtonSegment(
                    value: 'damaged',
                    label: Text(s.deliveryDamaged),
                  ),
                ],
                selected: {item['condition'] as String? ?? 'ok'},
                onSelectionChanged: (v) => _change(item, 'condition', v.single),
              ),
              if (item['condition'] == 'damaged') ...[
                const SizedBox(height: 10),
                _field(s.deliveryObservation, item, 'observation'),
              ],
              const SizedBox(height: 6),
              const Divider(height: 1),
              _optionalRow(
                Icons.photo_camera_outlined,
                s.deliveryAddPhoto,
                pictures.any((p) => p.orderLineId == item['receiptLineId'])
                    ? s.deliverySavedCount(
                        pictures
                            .where(
                              (p) => p.orderLineId == item['receiptLineId'],
                            )
                            .length,
                      )
                    : s.deliveryOptional,
                () => _rowPhotos(at),
              ),
              const Divider(height: 1),
              _optionalRow(
                Icons.straighten,
                s.simplePacking,
                _packingSummary(item),
                () => _rowDetails(at, packing: true),
              ),
              const Divider(height: 1),
              _optionalRow(
                Icons.more_horiz,
                s.simpleMoreDetails,
                s.simpleMoreDetailsHelp,
                () => _rowDetails(at, packing: false),
              ),
              if (item['declaredCartons'] != null &&
                  item['declaredCartons'] != item['cartons'])
                Text(
                  s.deliveryLabelMismatchHelp,
                  style: TextStyle(
                    fontSize: 12,
                    color: WorkerTone.attention.foreground,
                  ),
                ),
              if (attempted &&
                  !CustomerDelivery.validLine(item) &&
                  (item['description'] as String? ?? '').trim().isNotEmpty)
                Text(
                  s.deliveryCheckRowFail,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton.icon(
        onPressed: busy ? null : _add,
        icon: const Icon(Icons.add),
        label: Text(s.simpleAddProduct),
      ),
    ];
  }

  String _packingSummary(Map<String, Object?> item) {
    final s = WorkerStrings.of(context);
    final details = [
      if (item['unitsPerCarton'] != null)
        '${item['unitsPerCarton']} ${s.piecesPerCarton}',
      if (CustomerDelivery.volume(item) != null) _volume(item),
      if (item['weightBasis'] != null) _weight(item),
    ];
    return details.isEmpty ? s.reviewNotAdded : details.join(' · ');
  }

  List<Widget> _measure() {
    final s = WorkerStrings.of(context);
    final item = product!;
    final dimensions =
        item['cbmBasis'] == null || item['cbmBasis'] == 'per_carton_dimensions';
    final size = item['cbmBasis'] == 'per_carton_dimensions'
        ? '${item['lengthCm'] ?? '—'} × ${item['widthCm'] ?? '—'} × ${item['heightCm'] ?? '—'} cm'
        : _volume(item);
    return [
      WorkflowHero(
        title: s.deliverySizeSection,
        subtitle: s.detailMeasureHint,
        illustration: 'assets/brand/receiving-dimensions.png',
        illustrationSize: const Size(70, 62),
      ),
      const SizedBox(height: 12),
      WorkflowPanel(
        child: Row(
          children: [
            Expanded(
              child: Text(
                (item['description'] as String? ?? '').trim().isEmpty
                    ? s.simpleProduct(index + 1)
                    : item['description'].toString(),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Text(
              s.dispatchCartons(int.tryParse(item['cartons'].toString()) ?? 0),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _measurementPanel(
        icon: Icons.inventory_2_outlined,
        title: s.deliveryCartonSize,
        summary: size,
        open: _sizeOpen,
        toggle: () => setState(() => _sizeOpen = !_sizeOpen),
        children: [
          if (dimensions) ...[
            Image.asset('assets/brand/carton-dimensions.png', height: 100),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final fields = [
                  for (final (label, key) in [
                    (s.deliveryLength, 'lengthCm'),
                    (s.deliveryWidth, 'widthCm'),
                    (s.deliveryHeight, 'heightCm'),
                  ])
                    _field(label, item, key, number: true, suffix: 'cm'),
                ];
                if (MediaQuery.textScalerOf(context).scale(14) > 20 ||
                    constraints.maxWidth < 260) {
                  return Column(children: fields);
                }
                return Row(
                  spacing: 8,
                  children: [
                    for (final field in fields) Expanded(child: field),
                  ],
                );
              },
            ),
          ] else
            _field(
              s.deliveryVolume,
              item,
              'cbmValue',
              number: true,
              suffix: item['cbmBasis'] == 'per_carton' ? 'CBM / carton' : 'CBM',
            ),
          TextButton(
            onPressed: () => setState(() => _sizeOptions = !_sizeOptions),
            child: Text(s.deliveryOtherSizeMethods),
          ),
          if (_sizeOptions)
            _select(
              s.deliveryVolumeBasis,
              item['cbmBasis'] as String?,
              {
                'row_total': s.deliveryBasisRowTotal,
                'per_carton': s.deliveryBasisPerCarton,
                'per_carton_dimensions': s.deliveryBasisDimensions,
                '': s.deliveryBasisUnknown,
              },
              (value) => _basis('cbmBasis', value, [
                'cbmValue',
                'lengthCm',
                'widthCm',
                'heightCm',
              ]),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _measurementPanel(
        icon: Icons.scale_outlined,
        title: s.deliveryGrossWeight,
        summary:
            '${_weight(item)}${item['weightBasis'] == 'per_carton' ? ' · ${s.deliveryBasisPerCarton}' : ''}',
        open: _weightOpen,
        toggle: () => setState(() => _weightOpen = !_weightOpen),
        children: [
          _select(
            s.deliveryWeightBasis,
            item['weightBasis'] as String?,
            {
              'row_total': s.deliveryBasisRowTotal,
              'per_carton': s.deliveryBasisPerCarton,
              '': s.deliveryBasisUnknown,
            },
            (value) => _basis('weightBasis', value, ['weightValue']),
          ),
          _field(
            s.deliveryGrossWeight,
            item,
            'weightValue',
            number: true,
            suffix: 'kg',
          ),
        ],
      ),
    ];
  }

  Widget _measurementPanel({
    required IconData icon,
    required String title,
    required String summary,
    required bool open,
    required VoidCallback toggle,
    required List<Widget> children,
  }) => WorkflowPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: JahezColors.deep),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(summary),
          trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
          onTap: toggle,
        ),
        if (open) ...children,
      ],
    ),
  );

  void _basis(String key, String? value, List<String> clear) {
    final entity = product!;
    for (final k in clear) {
      entity.remove(k);
    }
    _change(entity, key, value);
  }

  String _photoProduct(ReceiptPhoto photo) {
    final s = WorkerStrings.of(context);
    if (photo.orderLineId == null) return s.deliveryWholeDelivery;
    final at = lines.indexWhere(
      (line) => line['receiptLineId'] == photo.orderLineId,
    );
    if (at < 0) return s.deliveryWholeDelivery;
    final name = lines[at]['description'] as String? ?? '';
    return name.trim().isEmpty ? s.simpleProduct(at + 1) : name;
  }

  Widget _savedPhotoPreview(ReceiptPhoto photo, {bool compact = false}) =>
      WorkerPhotoPreview(
        key: ValueKey((photo.id, photo.fileId, compact)),
        compact: compact,
        loadPhoto: () async => widget.photos?.preview(photo),
      );

  List<Widget> _evidence() {
    final strings = WorkerStrings.of(context);
    final lineId = target;
    final kinds = lineId == null ? _deliveryKinds : _rowKinds;
    final savedPhotos = lineId == null
        ? pictures
        : pictures.where((photo) => photo.orderLineId == lineId).toList();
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
      WorkflowSection(strings.deliveryAddPhoto),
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
      if (savedPhotos.isNotEmpty) ...[
        WorkflowSection(strings.deliverySavedCount(savedPhotos.length)),
        for (final photo in savedPhotos) ...[
          WorkflowPanel(
            child: Row(
              children: [
                SizedBox(
                  width: 76,
                  height: 76,
                  child: _savedPhotoPreview(photo, compact: true),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        photoKindLabel(strings, photo.kind),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _photoProduct(photo),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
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
    final s = WorkerStrings.of(context);
    final received = DateTime.parse(data['receivedAt'] as String).toLocal();
    final local = MaterialLocalizations.of(context);
    return [
      WorkflowHero(
        title: s.simpleReviewTitle,
        subtitle: s.simpleReviewHelp,
        illustration: 'assets/brand/receiving-review.png',
        illustrationSize: const Size(68, 64),
      ),
      const SizedBox(height: 12),
      WorkflowPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const WorkflowIcon(Icons.person_outline),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        draft.customer,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (data['shippingMark'] != null)
                        Text(
                          s.deliveryShippingMarkValue(
                            data['shippingMark'].toString(),
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () {
                    editingReview = true;
                    _go(_Page.arrival);
                  },
                  child: Text(s.simpleEdit),
                ),
              ],
            ),
            if (data['customerId'] == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: WorkflowBadge(
                  s.deliveryNameOnlyBadge,
                  tone: WorkerTone.attention,
                ),
              ),
            const Divider(height: 14),
            Text(
              '${local.formatShortDate(received)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(received), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}',
              style: const TextStyle(fontSize: 12, color: JahezColors.muted),
            ),
            if (data['receivingArea'] != null)
              Text(
                '${s.deliveryReceivingArea}: ${data['receivingArea']}',
                style: const TextStyle(fontSize: 12),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                s.deliverySummaryGoods,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              s.deliveryProductItems(lines.length),
              style: const TextStyle(fontSize: 12, color: JahezColors.muted),
            ),
          ],
        ),
      ),
      for (final (at, item) in lines.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: WorkflowPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item['description'].toString(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: s.simpleEdit,
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: () {
                        index = at;
                        _go(_Page.goods);
                      },
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    Text(s.deliveryCartonsValue(item['cartons'] as int)),
                    WorkflowBadge(
                      item['condition'] == 'damaged'
                          ? s.deliveryDamaged
                          : s.deliveryConditionOk,
                      tone: item['condition'] == 'damaged'
                          ? WorkerTone.attention
                          : WorkerTone.success,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${s.simplePacking} · ${_packingSummary(item)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: JahezColors.muted,
                  ),
                ),
                if (item['declaredCartons'] != null &&
                    item['declaredCartons'] != item['cartons'])
                  Text(
                    s.deliveryLabelMismatchHelp,
                    style: TextStyle(
                      fontSize: 12,
                      color: WorkerTone.attention.foreground,
                    ),
                  ),
              ],
            ),
          ),
        ),
      WorkflowPanel(
        color: JahezColors.lavender,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 8,
          children: [
            Text(
              s.deliveryProductItems(lines.length),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              s.deliveryCartonsValue(draft.cartons),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (pictures.isNotEmpty) ...[
        SizedBox(
          height: 88 + MediaQuery.textScalerOf(context).scale(11) * 3,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: pictures.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, at) {
              final photo = pictures[at];
              return SizedBox(
                width: 104,
                child: Column(
                  children: [
                    SizedBox(
                      height: 80,
                      width: 104,
                      child: _savedPhotoPreview(photo, compact: true),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      photoKindLabel(s, photo.kind),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
      OutlinedButton.icon(
        onPressed: () {
          target = null;
          evidenceReturn = _Page.review;
          _go(_Page.evidence);
        },
        icon: const Icon(Icons.camera_alt_outlined),
        label: Text(
          pictures.isEmpty
              ? s.simpleDeliveryEvidence
              : s.deliverySavedCount(pictures.length),
        ),
      ),
      const SizedBox(height: 12),
      WorkflowPanel(
        color: WorkerTone.attention.background,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline,
              color: WorkerTone.attention.foreground,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.simpleOfficeReview,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      if (!online)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            s.deliverySavedDeviceNote,
            style: const TextStyle(fontSize: 12),
          ),
        ),
    ];
  }

  Future<void> _saveAndClose() async {
    try {
      await _save();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) _fail(WorkerStrings.of(context).deliverySaveDraftFail);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final step = page == _Page.arrival
        ? 1
        : page == _Page.review ||
              page == _Page.evidence && evidenceReturn == _Page.review
        ? 3
        : 2;
    final children = switch (page) {
      _Page.arrival => [
        CustomerDeliveryArrival(
          draft: draft,
          repository: repo,
          onChanged: _updateArrival,
        ),
      ],
      _Page.goods => _goods(),
      _Page.measure => _measure(),
      _Page.evidence => _evidence(),
      _Page.review => _review(),
    };
    final (label, VoidCallback action) = switch (page) {
      _Page.arrival => (
        editingReview ? s.simpleReviewTitle : s.simpleNextGoods,
        () {
          if (editingReview) {
            editingReview = false;
            _go(_Page.review);
          } else {
            _toGoods();
          }
        },
      ),
      _Page.goods => (s.simpleReviewTitle, _reviewDelivery),
      _Page.measure => (
        s.deliverySaveMeasure,
        () =>
            CustomerDelivery.validLine({
              ...product!,
              'description': 'measurement',
            })
            ? _go(_Page.goods)
            : _fail(s.deliveryMeasureFail),
      ),
      _Page.evidence => (s.deliveryDone, () => _go(evidenceReturn)),
      _Page.review => (
        online ? s.simpleSendOffice : s.deliverySaveDevice,
        _submit,
      ),
    };
    return PopScope(
      canPop: page == _Page.arrival,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: workerWorkflowBackground,
        appBar: simpleDeliveryAppBar(context, _back, step),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  key: ValueKey(page),
                  controller: page == _Page.goods ? _goodsScroll : null,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                  children: [
                    ...children,
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              WorkflowFooter(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (page == _Page.measure) ...[
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        children: [
                          Text(
                            s.dispatchCartons(
                              int.tryParse(product!['cartons'].toString()) ?? 0,
                            ),
                          ),
                          Text(
                            '${_volume(product!)} · ${_weight(product!)}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    FilledButton(
                      onPressed:
                          busy ||
                              !repo.active ||
                              page == _Page.arrival &&
                                  draft.customer.trim().isEmpty
                          ? null
                          : action,
                      child: Text(label),
                    ),
                    if (page == _Page.goods || page == _Page.review)
                      TextButton(
                        onPressed: busy ? null : _saveAndClose,
                        child: Text(s.simpleSaveDraft),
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
                    ? const Icon(
                        Icons.photo_camera_outlined,
                        size: 26,
                        color: JahezColors.deep,
                      )
                    : FutureBuilder(
                        future: photos?.preview(photo!),
                        builder: (context, snapshot) => snapshot.data == null
                            ? const Icon(Icons.image_outlined, size: 26)
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.memory(
                                  snapshot.data!,
                                  width: 34,
                                  height: 34,
                                  fit: BoxFit.cover,
                                ),
                              ),
                      ),
                if (count > 0)
                  Positioned(
                    top: -4,
                    right: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: JahezColors.deep,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        count.toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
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

class _CartonStepper extends StatefulWidget {
  const _CartonStepper({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
  });
  final int value;
  final String label;
  final ValueChanged<int> onChanged;
  @override
  State<_CartonStepper> createState() => _CartonStepperState();
}

class _CartonStepperState extends State<_CartonStepper> {
  late final controller = TextEditingController(text: widget.value.toString());
  @override
  void didUpdateWidget(_CartonStepper old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value &&
        (int.tryParse(controller.text) ?? 0) != widget.value) {
      controller.value = TextEditingValue(
        text: widget.value.toString(),
        selection: TextSelection.collapsed(
          offset: widget.value.toString().length,
        ),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: JahezColors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: widget.value <= 1
              ? null
              : () => widget.onChanged(widget.value - 1),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 48,
          child: Semantics(
            label: widget.label,
            child: TextField(
              controller: controller,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
              onChanged: (v) => widget.onChanged(int.tryParse(v) ?? 0),
            ),
          ),
        ),
        IconButton(
          onPressed: widget.value >= 2147483647
              ? null
              : () => widget.onChanged((widget.value + 1).clamp(1, 2147483647)),
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}
