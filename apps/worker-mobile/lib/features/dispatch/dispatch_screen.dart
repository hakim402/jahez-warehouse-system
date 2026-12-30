import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/widgets/product_thumbnail.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../../api/dispatch.dart';
import '../../api/worker_api.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import 'dispatch_quantity_card.dart';
import 'dispatch_customer_sheet.dart';
import 'dispatch_repository.dart';

class DispatchScreen extends StatefulWidget {
  const DispatchScreen({super.key, required this.repository});

  final DispatchRepository repository;

  @override
  State<DispatchScreen> createState() => _DispatchScreenState();
}

enum _Stage { select, review, shortage, packing }

class _DispatchScreenState extends State<DispatchScreen> {
  List<WorkerStock> _stock = [];
  final _selected = <StockGroup, DispatchSelection>{};
  final _shortageLimits = <StockGroup, int>{};
  String? _customer;
  DispatchShortage? _shortage;
  DispatchPacking? _packing;
  _Stage _stage = _Stage.select;
  bool _loading = true;
  bool _submitting = false;
  bool _locked = false;
  bool _offline = false;
  bool _hasCache = false;
  bool _needsRefresh = false;
  bool _error = false;

  DispatchRepository get _repository => widget.repository;
  WorkerStrings get _strings => WorkerStrings.of(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await _repository.draft();
      final stock = await _repository.cachedStock();
      if (!mounted) return;
      setState(() {
        _stock = stock ?? [];
        _hasCache = stock != null;
        if (saved != null) {
          _customer = saved.draft.customerId;
          _selected.addEntries(
            saved.draft.lines.map((line) => MapEntry(line.stock.group, line)),
          );
          _locked = saved.operation != null;
          _packing = saved.packing;
          _stage = _packing != null
              ? _Stage.packing
              : _locked
              ? _Stage.review
              : _Stage.select;
        }
        _loading = !_hasCache && saved == null;
      });
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _refresh() async {
    try {
      final stock = await _repository.refreshStock();
      if (!mounted) return;
      setState(() {
        _stock = stock;
        _offline = false;
        _hasCache = true;
        _needsRefresh = false;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _offline = true;
          _loading = false;
        });
      }
    }
  }

  Map<String, String> get _customers => {
    for (final row in _stock)
      if (row.customerId != null && row.cartons > 0)
        row.customerId!: row.customerLabel ?? _strings.customerMark,
    if (_customer != null &&
        !_stock.any((row) => row.customerId == _customer && row.cartons > 0))
      _customer!:
          _selected.values.firstOrNull?.stock.customerLabel ??
          _strings.customerMark,
  };

  Map<StockGroup, WorkerStock> get _groups => {
    for (final line in _selected.values) line.stock.group: line.stock,
    for (final row in _stock)
      if (row.customerId == _customer &&
          (row.cartons > 0 || _selected.containsKey(row.group)))
        row.group: row,
  };

  int _available(WorkerStock row) {
    final available =
        _stock.any(
              (stock) =>
                  stock.customerId == row.customerId &&
                  stock.group == row.group,
            ) ||
            !_hasCache
        ? row.cartons
        : 0;
    return math.max(
      0,
      math.min(
        available,
        _shortageLimits[row.group] ?? DispatchDraft.maxCartonsPerLine,
      ),
    );
  }

  int get _total => _selected.values.fold(0, (sum, line) => sum + line.cartons);

  bool get _valid =>
      _total > 0 &&
      !_needsRefresh &&
      _selected.values.every(
        (line) => line.cartons <= _available(_groups[line.stock.group]!),
      );

  void _selectCustomer(String? customer) => setState(() {
    if (_customer == customer) return;
    _customer = customer;
    _selected.clear();
    _shortageLimits.clear();
    _error = false;
  });

  void _setCartons(WorkerStock stock, int cartons) => setState(() {
    if (cartons == 0) {
      _selected.remove(stock.group);
    } else {
      _selected[stock.group] = DispatchSelection(stock, cartons);
    }
    _error = false;
  });

  Future<void> _save({required bool review}) async {
    final customer = _customer;
    if (customer == null || _submitting) return;
    setState(() {
      _submitting = true;
      _error = false;
    });
    try {
      await _repository.save(
        DispatchDraft(customerId: customer, lines: _selected.values),
      );
      if (!mounted) return;
      if (review) {
        setState(() => _stage = _Stage.review);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_strings.savedDraft)));
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirm() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = false;
    });
    try {
      final result = await _repository.confirm();
      if (!mounted) return;
      setState(() {
        _packing = result;
        _stage = _Stage.packing;
      });
      await _refresh();
    } on DispatchShortage catch (error) {
      if (!mounted) return;
      final lines = _selected.values.toList();
      setState(() {
        _shortage = error;
        _locked = false;
        _needsRefresh = true;
        _shortageLimits.addEntries(
          error.lines.map(
            (line) => MapEntry(lines[line.index].stock.group, line.available),
          ),
        );
        _stage = _Stage.shortage;
      });
      await _refresh();
    } catch (error) {
      final saved = await _repository.draft().catchError((Object _) => null);
      if (!mounted) return;
      setState(() {
        _locked = saved?.operation != null;
        _error = true;
        if (error is ApiFailure && error.unavailable) _offline = true;
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _editQuantity(
    WorkerStock row,
    int cartons,
    int available,
  ) async {
    final count = await showDialog<int>(
      context: context,
      builder: (_) =>
          CartonQuantityDialog(initial: cartons, maximum: available),
    );
    if (mounted && count != null) _setCartons(row, count);
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final title = switch (_stage) {
      _Stage.select => strings.selectDispatch,
      _Stage.review => strings.confirmDispatch,
      _Stage.shortage => strings.dispatchStockChanged,
      _Stage.packing => strings.packingList,
    };
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(strings.dispatch)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final language = Localizations.localeOf(context).languageCode;
    final selecting = _stage == _Stage.select;
    final reviewing = _stage == _Stage.review;
    final empty =
        selecting && _customers.isEmpty && _hasCache && !_offline && !_error;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        foregroundColor: JahezColors.deep,
        scrolledUnderElevation: 0,
        centerTitle: selecting || reviewing,
        title: selecting || reviewing
            ? Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: JahezColors.lavender,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  strings.dispatchStage(reviewing ? 2 : 1),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: JahezColors.deep,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            : Text(title),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: WorkerEmptyScrollView(
                    emptyState: empty
                        ? WorkflowEmpty(
                            title: strings.workflowDispatchEmpty,
                            message: strings.workflowDispatchHelp,
                            illustration: WorkerEmptyIllustration.dispatch,
                          )
                        : null,
                    key: ValueKey(_stage),
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                    children: [
                      if (selecting || reviewing)
                        _dispatchHeader(reviewing: reviewing),
                      if (_error && !(reviewing && _locked))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _locked
                                ? strings.dispatchRetryHelp
                                : strings.unexpectedResponse,
                          ),
                        ),
                      if (_offline && selecting)
                        Text(
                          _hasCache
                              ? strings.cachedStock
                              : strings.serviceUnavailable,
                        ),
                      if (_needsRefresh || (_offline && selecting))
                        TextButton(
                          onPressed: _submitting ? null : _refresh,
                          child: Text(strings.retry),
                        ),
                      ...switch (_stage) {
                        _Stage.select => _selection(),
                        _Stage.review => _review(language),
                        _Stage.shortage => _shortages(language),
                        _Stage.packing => _packingList(language),
                      },
                    ],
                  ),
                ),
                if (reviewing || (selecting && _customer != null))
                  _dispatchActions(reviewing: reviewing)
                else if (_stage == _Stage.packing)
                  WorkflowFooter(
                    child: FilledButton.icon(
                      onPressed: _submitting ? null : _backToHome,
                      icon: const Icon(Icons.home_outlined),
                      label: Text(strings.backToHome),
                    ),
                  )
                else if (empty)
                  WorkflowFooter(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.home_outlined),
                      label: Text(strings.workflowBackHome),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dispatchHeader({required bool reviewing}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorkflowPanel(
          color: JahezColors.lavender,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final text = Theme.of(context).textTheme;
              final label = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      reviewing ? _strings.confirmDispatch : _strings.dispatch,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    reviewing
                        ? _strings.dispatchReviewHint
                        : _strings.dispatchFromStock,
                    style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                  ),
                ],
              );
              final illustration = Image.asset(
                'assets/brand/dispatch-truck-transparent.png',
                width: 80,
                height: 72,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              );
              if (constraints.maxWidth < 290 ||
                  MediaQuery.textScalerOf(context).scale(24) > 36) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    label,
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: illustration,
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: label),
                  const SizedBox(width: 8),
                  illustration,
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final step in [1, 2])
              Container(
                margin: const EdgeInsetsDirectional.only(end: 5),
                width: 35,
                height: 3,
                decoration: BoxDecoration(
                  color: step == 1 || reviewing
                      ? JahezColors.deep
                      : JahezColors.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  List<Widget> _selection() {
    final customers = _customers;
    final strings = _strings;
    final text = Theme.of(context).textTheme;
    final groups = _groups;
    return [
      if (customers.isNotEmpty)
        Material(
          color: const Color(0xfffff0eb),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('dispatch-customer-selector'),
            onTap: _submitting ? null : _chooseCustomer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _customerCardContent(
                customers[_customer] ?? strings.selectCustomerMark,
              ),
            ),
          ),
        ),
      if (_customer != null) ...[
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                strings.dispatchAvailableStock,
                style: text.titleMedium,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                strings.dispatchProductsCount(groups.length),
                textAlign: TextAlign.end,
                style: text.bodyMedium?.copyWith(color: JahezColors.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final row in groups.values) _quantityCard(row),
      ],
    ];
  }

  Future<void> _chooseCustomer() async {
    final customer = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      constraints: const BoxConstraints(maxWidth: 620),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => DispatchCustomerSheet(stock: _stock, selected: _customer),
    );
    if (mounted && !_submitting && customer != null) _selectCustomer(customer);
  }

  Widget _customerCardContent(String action) {
    final text = Theme.of(context).textTheme;
    final customerStock = _stock.where((row) => row.customerId == _customer);
    final customerName = customerStock
        .map((row) => row.customerName)
        .nonNulls
        .where((name) => name.trim().isNotEmpty)
        .firstOrNull;
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _customer == null
                    ? _strings.dispatchForCustomer
                    : customerName ?? action,
                style: text.titleMedium,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      _customer == null
                          ? action
                          : '$action · ${_strings.dispatchChangeCustomer}',
                      style: text.titleSmall?.copyWith(
                        color: JahezColors.deep,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(
                    Icons.chevron_right,
                    color: JahezColors.deep,
                    size: 19,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Image.asset(
          'assets/brand/dispatch-customer.png',
          width: 85,
          height: 85,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
      ],
    );
  }

  Widget _quantityCard(WorkerStock row) {
    final selected = _selected[row.group]?.cartons ?? 0;
    final available = _available(row);
    return DispatchQuantityCard(
      key: ValueKey(row.group),
      stock: row,
      cartons: selected,
      available: available,
      onDecrease: selected == 0 || _submitting
          ? null
          : () => _setCartons(row, selected - 1),
      onEdit: _submitting || (selected == 0 && available == 0)
          ? null
          : () => _editQuantity(row, selected, available),
      onIncrease: selected >= available || _submitting
          ? null
          : () => _setCartons(row, selected + 1),
    );
  }

  Widget _dispatchActions({required bool reviewing}) {
    final strings = _strings;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: JahezColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  reviewing
                      ? strings.dispatchTotalToDispatch
                      : strings.dispatchSelected(_total),
                  style: text.titleMedium,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  reviewing
                      ? strings.dispatchCartons(_total)
                      : strings.dispatchProductsCount(_selected.length),
                  textAlign: TextAlign.end,
                  style: reviewing
                      ? text.titleMedium?.copyWith(color: JahezColors.deep)
                      : text.bodyMedium?.copyWith(color: JahezColors.muted),
                ),
              ),
            ],
          ),
          if (reviewing) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.wifi, size: 18, color: JahezColors.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.dispatchOnlineRequired,
                    style: text.bodySmall?.copyWith(color: JahezColors.muted),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (_submitting) const LinearProgressIndicator(),
          FilledButton(
            onPressed: _submitting || (!reviewing && !_valid)
                ? null
                : reviewing
                ? _confirm
                : () => _save(review: true),
            style: FilledButton.styleFrom(
              minimumSize: Size(0, reviewing ? 52 : 46),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 24),
                Expanded(
                  child: Text(
                    reviewing
                        ? (_locked ? strings.retry : strings.confirmDispatch)
                        : strings.reviewDispatch,
                    textAlign: TextAlign.center,
                  ),
                ),
                const Icon(Icons.arrow_forward),
              ],
            ),
          ),
          if (!reviewing || !_locked) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: _submitting
                  ? null
                  : reviewing
                  ? () => setState(() => _stage = _Stage.select)
                  : () => _save(review: false),
              icon: Icon(
                reviewing ? Icons.edit_outlined : Icons.save_outlined,
                size: 20,
              ),
              label: Text(
                reviewing ? strings.editSelection : strings.saveDraftAction,
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _review(String language) {
    final strings = _strings;
    final text = Theme.of(context).textTheme;
    final lines = _selected.values.toList();
    final customerName = lines
        .map((line) => line.stock.customerName)
        .nonNulls
        .where((name) => name.trim().isNotEmpty)
        .firstOrNull;
    return [
      if (_customers[_customer] case final label?) ...[
        _customerSummary(label, customerName),
        const SizedBox(height: 24),
      ],
      Row(
        children: [
          Expanded(
            child: Text(strings.shipmentSummary, style: text.titleMedium),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              strings.dispatchProductsCount(lines.length),
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(color: JahezColors.muted),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: JahezColors.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              for (var index = 0; index < lines.length; index++) ...[
                if (index > 0)
                  const Divider(height: 1, color: JahezColors.border),
                _reviewLine(lines[index], language),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: JahezColors.lavender,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              _locked ? Icons.hourglass_top_rounded : Icons.info_outline,
              size: 20,
              color: JahezColors.deep,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _locked
                    ? strings.dispatchRetryHelp
                    : strings.dispatchStockChecked,
                style: text.bodyMedium?.copyWith(color: JahezColors.muted),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _customerSummary(String label, String? customerName) {
    final strings = _strings;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xfffff0eb),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.dispatchCustomer,
                  style: text.bodySmall?.copyWith(color: JahezColors.muted),
                ),
                if (customerName != null && customerName != label) ...[
                  const SizedBox(height: 4),
                  Text(
                    customerName,
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  label,
                  style: text.titleMedium?.copyWith(color: JahezColors.deep),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Image.asset(
            'assets/brand/dispatch-customer.png',
            width: 80,
            height: 72,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ],
      ),
    );
  }

  Widget _reviewLine(DispatchSelection line, String language) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(14) > 18;
          final quantity = Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: JahezColors.lavender,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _strings.dispatchCartons(line.cartons),
              style: text.bodyMedium?.copyWith(
                color: JahezColors.deep,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProductThumbnail(
                reference: line.stock.photoUrl,
                size: 64,
                fallback: Image.asset(
                  'assets/brand/queue-cartons-icon.png',
                  width: 64,
                  height: 64,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.stock.nameFor(language) ?? _strings.stockItem,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (line.stock.supplierAndBrand case final details?) ...[
                      const SizedBox(height: 4),
                      Text(
                        details,
                        style: text.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                    if (compact) ...[const SizedBox(height: 8), quantity],
                  ],
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: quantity,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  List<Widget> _shortages(String language) {
    final lines = _selected.values.toList();
    return [
      if (_customers[_customer] case final label?) Text(label),
      Text(_strings.dispatchReviewShortage),
      for (final shortage in _shortage!.lines)
        Card(
          child: ListTile(
            leading: const Icon(Icons.warning_amber_rounded),
            title: Text(
              lines[shortage.index].stock.nameFor(language) ??
                  _strings.stockItem,
            ),
            subtitle: Text(
              [
                _strings.dispatchSelected(shortage.requested),
                _strings.dispatchAvailable(math.max(0, shortage.available)),
                _strings.dispatchCartonsShort(
                  shortage.requested - math.max(0, shortage.available),
                ),
              ].join('\n'),
            ),
          ),
        ),
      FilledButton(
        onPressed: _submitting
            ? null
            : () => setState(() => _stage = _Stage.select),
        child: Text(_strings.editSelection),
      ),
    ];
  }

  List<Widget> _packingList(String language) {
    final packing = _packing!;
    final customerName =
        packing.customerName ??
        _selected.values
            .where((line) => line.stock.customerId == packing.customerId)
            .map((line) => line.stock.customerName)
            .nonNulls
            .where((name) => name.trim().isNotEmpty)
            .firstOrNull;
    final strings = _strings;
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: 12),
      WorkflowPanel(
        color: WorkerTone.success.background,
        child: Row(
          children: [
            Icon(
              Icons.check_circle,
              color: WorkerTone.success.foreground,
              size: 32,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      strings.dispatchConfirmed,
                      style: text.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    packing.number,
                    style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Image.asset(
              'assets/brand/dispatch-truck-transparent.png',
              width: 64,
              height: 64,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (packing.customerLabel case final label?) ...[
        _customerSummary(label, customerName),
        const SizedBox(height: 24),
      ],
      if (packing.destination case final destination?)
        ListTile(
          title: Text(strings.dispatchDestination),
          trailing: Text(destination),
        ),
      Row(
        children: [
          Expanded(child: Text(strings.packedGoods, style: text.titleMedium)),
          const SizedBox(width: 12),
          Flexible(
            fit: FlexFit.tight,
            child: Text(
              strings.dispatchProductsCount(packing.lines.length),
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(color: JahezColors.muted),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      WorkflowPanel(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < packing.lines.length; index++) ...[
              if (index > 0)
                const Divider(height: 1, color: JahezColors.border),
              _reviewLine(
                DispatchSelection(
                  packing.lines[index],
                  packing.lines[index].cartons,
                ),
                language,
              ),
            ],
            const Divider(height: 1, color: JahezColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.dispatchTotalDispatched,
                      style: text.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    fit: FlexFit.tight,
                    child: Text(
                      strings.dispatchCartons(packing.cartons),
                      textAlign: TextAlign.end,
                      style: text.titleMedium?.copyWith(
                        color: JahezColors.deep,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Future<void> _backToHome() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _repository.dismiss(_packing!);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = true;
          _submitting = false;
        });
      }
    }
  }
}
