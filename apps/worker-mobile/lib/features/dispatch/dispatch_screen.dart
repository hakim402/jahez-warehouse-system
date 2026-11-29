import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../api/worker_api.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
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
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              key: ValueKey(_stage),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                if (_stage == _Stage.select || _stage == _Stage.review) ...[
                  LinearProgressIndicator(
                    value: _stage == _Stage.select ? .5 : 1,
                  ),
                  const SizedBox(height: 8),
                  Text(strings.dispatchStage(_stage == _Stage.select ? 1 : 2)),
                  const SizedBox(height: 16),
                ],
                if (_error)
                  Text(
                    _locked
                        ? strings.dispatchRetryHelp
                        : strings.unexpectedResponse,
                  ),
                if (_offline && _stage == _Stage.select)
                  Text(
                    _hasCache
                        ? strings.cachedStock
                        : strings.serviceUnavailable,
                  ),
                if (_needsRefresh || (_offline && _stage == _Stage.select))
                  TextButton(
                    onPressed: _submitting ? null : _refresh,
                    child: Text(strings.retry),
                  ),
                ...switch (_stage) {
                  _Stage.select => _selection(language),
                  _Stage.review => _review(language),
                  _Stage.shortage => _shortages(language),
                  _Stage.packing => _packingList(language),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _selection(String language) {
    final customers = _customers;
    final strings = _strings;
    return [
      if (customers.isEmpty && _hasCache) Text(strings.noDispatchStock),
      if (customers.isNotEmpty)
        InputDecorator(
          decoration: InputDecoration(labelText: strings.customerMark),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _customer,
              isExpanded: true,
              hint: Text(strings.selectCustomerMark),
              items: [
                for (final customer in customers.entries)
                  DropdownMenuItem(
                    value: customer.key,
                    child: Text(
                      customer.value,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _submitting ? null : _selectCustomer,
            ),
          ),
        ),
      if (_customer != null) ...[
        const SizedBox(height: 16),
        Text(
          strings.selectDispatchCartons,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final row in _groups.values) _quantityCard(row, language),
        const SizedBox(height: 12),
        Text(strings.dispatchSelected(_total)),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _submitting ? null : () => _save(review: false),
          child: Text(strings.saveDraftAction),
        ),
        FilledButton(
          onPressed: !_valid || _submitting ? null : () => _save(review: true),
          child: Text(strings.reviewDispatch),
        ),
      ],
    ];
  }

  Widget _quantityCard(WorkerStock row, String language) {
    final strings = _strings;
    final selected = _selected[row.group]?.cartons ?? 0;
    final available = _available(row);
    return Card(
      color: JahezColors.lavender,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.nameFor(language) ?? strings.stockItem,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (row.supplierAndBrand case final details?) Text(details),
            Text(strings.dispatchAvailable(available)),
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: strings.decreaseCartons,
                  icon: const Icon(Icons.remove),
                  onPressed: selected == 0 || _submitting
                      ? null
                      : () => _setCartons(row, selected - 1),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting || (selected == 0 && available == 0)
                        ? null
                        : () => _editQuantity(row, selected, available),
                    child: Semantics(
                      label: strings.editCartons,
                      child: Text(workerNumber(context, selected)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: strings.increaseCartons,
                  icon: const Icon(Icons.add),
                  onPressed: selected >= available || _submitting
                      ? null
                      : () => _setCartons(row, selected + 1),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _review(String language) => [
    if (_customers[_customer] case final label?) Text(label),
    _summary(
      _strings.shipmentSummary,
      _selected.values.map(
        (line) => (stock: line.stock, cartons: line.cartons),
      ),
      _total,
      language,
    ),
    Text(_locked ? _strings.dispatchRetryHelp : _strings.dispatchStockChecked),
    const SizedBox(height: 12),
    FilledButton(
      onPressed: _submitting ? null : _confirm,
      child: Text(_locked ? _strings.retry : _strings.confirmDispatch),
    ),
    Text(_strings.dispatchOnlineRequired),
    if (!_locked)
      TextButton(
        onPressed: _submitting
            ? null
            : () => setState(() => _stage = _Stage.select),
        child: Text(_strings.editSelection),
      ),
  ];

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
    return [
      Text(packing.number, style: Theme.of(context).textTheme.headlineMedium),
      if (packing.customerLabel case final label?) Text(label),
      if (packing.destination case final destination?)
        ListTile(
          title: Text(_strings.dispatchDestination),
          trailing: Text(destination),
        ),
      _summary(
        _strings.packedGoods,
        packing.lines.map((line) => (stock: line, cartons: line.cartons)),
        packing.cartons,
        language,
      ),
      FilledButton(
        onPressed: _submitting
            ? null
            : () async {
                setState(() => _submitting = true);
                try {
                  await _repository.dismiss(packing);
                  if (mounted) Navigator.pop(context);
                } catch (_) {
                  if (mounted) {
                    setState(() {
                      _error = true;
                      _submitting = false;
                    });
                  }
                }
              },
        child: Text(_strings.backToHome),
      ),
    ];
  }

  Widget _summary(
    String title,
    Iterable<({WorkerStock stock, int cartons})> lines,
    int total,
    String language,
  ) => Card(
    color: JahezColors.lavender,
    child: Column(
      children: [
        ListTile(
          title: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final line in lines)
          ListTile(
            title: Text(line.stock.nameFor(language) ?? _strings.stockItem),
            subtitle: line.stock.supplierAndBrand == null
                ? null
                : Text(line.stock.supplierAndBrand!),
            trailing: Text(_strings.dispatchCartons(line.cartons)),
          ),
        ListTile(
          title: Text(_strings.dispatchTotal),
          trailing: Text(_strings.dispatchCartons(total)),
        ),
      ],
    ),
  );
}
