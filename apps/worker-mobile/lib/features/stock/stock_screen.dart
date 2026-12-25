import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../shared/widgets/worker_workflow.dart';
import '../../api/dispatch.dart';
import '../../api/stock_age.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../dispatch/dispatch_repository.dart';
import 'stock_age_card.dart';
import 'stock_balance_card.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({
    super.key,
    required this.repository,
    this.warehouseName,
    this.onHome,
  });

  final DispatchRepository repository;
  final String? warehouseName;
  final VoidCallback? onHome;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

enum _StockFilter { customer, supplier, brand, product }

enum _StockView { balance, age }

class _StockScreenState extends State<StockScreen> {
  static const _ageSteps = [0, 30, 60, 90];

  List<WorkerStock>? _rows;
  List<StockAgeLot>? _ageRows;
  DateTime? _ageSynced;
  _StockFilter _filter = _StockFilter.customer;
  _StockView _view = _StockView.balance;
  int _minAge = 0;
  final _query = TextEditingController();
  String _search = '';
  bool _failed = false;
  bool _ageFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _query.clear();
    setState(() => _search = '');
  }

  Future<void> _load() async {
    try {
      final stock = await widget.repository.cachedStock();
      if (mounted) setState(() => _rows = stock);
    } catch (_) {
      // A fresh stock request can recover an unreadable local snapshot.
    }
    try {
      final cached = await widget.repository.cachedAge();
      if (mounted && cached != null) {
        setState(() {
          _ageRows = cached.$1;
          _ageSynced = cached.$2;
        });
      }
    } catch (_) {
      // A fresh age request can recover an unreadable local snapshot.
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    await Future.wait([_refreshBalances(), _refreshAge()]);
  }

  Future<void> _refreshBalances() async {
    try {
      final stock = await widget.repository.refreshStock();
      if (mounted) {
        setState(() {
          _rows = stock;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _refreshAge() async {
    try {
      final (rows, synced) = await widget.repository.refreshAge();
      if (mounted) {
        setState(() {
          _ageRows = rows;
          _ageSynced = synced;
          _ageFailed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _ageFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final locale = Localizations.localeOf(context).toString();
    final ageView = _view == _StockView.age;
    final filters = {
      _StockFilter.customer: strings.customerMark,
      _StockFilter.supplier: strings.stockSupplier,
      _StockFilter.brand: strings.stockBrand,
      _StockFilter.product: strings.stockProduct,
    };
    final available = (_rows ?? []).where((row) => row.cartons > 0).toList();
    final rows = available.where((row) {
      final text = switch (_filter) {
        _StockFilter.customer => [
          row.customerMark,
          row.customerName,
        ].nonNulls.join(' '),
        _StockFilter.supplier => row.supplierName,
        _StockFilter.brand => row.group.brand,
        _StockFilter.product => row.nameFor(language),
      };
      return _search.isEmpty || text?.toLowerCase().contains(_search) == true;
    }).toList();
    final cartons = available.fold(0, (total, row) => total + row.cartons);
    final lots = (_ageRows ?? []).where((lot) {
      if (_minAge > 0 && (lot.daysInStorage ?? -1) < _minAge) return false;
      final text = switch (_filter) {
        _StockFilter.customer => [
          lot.customerMark,
          lot.customerName,
        ].nonNulls.join(' '),
        _StockFilter.supplier => lot.supplierName,
        _StockFilter.brand => lot.brand,
        _StockFilter.product => lot.nameFor(language),
      };
      return _search.isEmpty || text?.toLowerCase().contains(_search) == true;
    }).toList();
    final loaded = ageView ? _ageRows != null : _rows != null;
    final failed = ageView ? _ageFailed : _failed;

    return ColoredBox(
      color: workerWorkflowBackground,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          WorkflowBrandBar(name: strings.workerBrandName),
                          WorkflowHeading(
                            strings.stock,
                            subtitle: widget.warehouseName,
                          ),
                          _ViewToggle(
                            ageView: ageView,
                            onSelect: (view) => setState(() => _view = view),
                          ),
                          const SizedBox(height: 12),
                          if (ageView) ...[
                            if (_ageSynced != null)
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  strings.receiptLastSync(
                                    DateFormat
                                        .yMMMd(locale)
                                        .add_jm()
                                        .format(_ageSynced!.toLocal()),
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                              )
                            else if (_ageRows == null)
                              const LinearProgressIndicator(),
                            const SizedBox(height: 12),
                          ] else
                            _StockSummary(
                              cartons: _rows == null ? null : cartons,
                              items: _rows == null ? null : available.length,
                            ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _query,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: strings.searchStock,
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _search.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: strings.workflowClearSearch,
                                      onPressed: _clearSearch,
                                      icon: const Icon(Icons.close),
                                    ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                            ),
                            onChanged: (value) => setState(
                              () => _search = value.trim().toLowerCase(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            strings.stockSearchBy,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: JahezColors.muted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: JahezColors.lavender,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: LayoutBuilder(
                              builder: (context, constraints) =>
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minWidth: constraints.maxWidth,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            for (final option
                                                in filters.entries)
                                              ChoiceChip(
                                                label: Text(option.value),
                                                labelStyle: theme
                                                    .textTheme
                                                    .labelMedium
                                                    ?.copyWith(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          _filter == option.key
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                      color:
                                                          _filter == option.key
                                                          ? JahezColors.deep
                                                          : JahezColors.ink,
                                                    ),
                                                padding: const EdgeInsets.all(
                                                  2,
                                                ),
                                                labelPadding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                    ),
                                                backgroundColor:
                                                    JahezColors.lavender,
                                                selectedColor: Colors.white,
                                                side: BorderSide(
                                                  color: _filter == option.key
                                                      ? JahezColors.deep
                                                      : Colors.transparent,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(11),
                                                ),
                                                showCheckmark: false,
                                                selected: _filter == option.key,
                                                onSelected: (_) => setState(
                                                  () => _filter = option.key,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                            ),
                          ),
                          if (ageView) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  strings.stockAgeMinimumLabel,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        for (final step in _ageSteps)
                                          Padding(
                                            padding:
                                                const EdgeInsetsDirectional.only(
                                                  end: 6,
                                                ),
                                            child: ChoiceChip(
                                              label: Text(
                                                step == 0
                                                    ? strings.stockAgeAny
                                                    : '$step+',
                                              ),
                                              labelStyle: theme
                                                  .textTheme
                                                  .labelMedium
                                                  ?.copyWith(
                                                    fontSize: 13,
                                                    fontWeight:
                                                        _minAge == step
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                                    color: _minAge == step
                                                        ? JahezColors.deep
                                                        : JahezColors.ink,
                                                  ),
                                              padding: const EdgeInsets.all(2),
                                              labelPadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              backgroundColor:
                                                  JahezColors.lavender,
                                              selectedColor: Colors.white,
                                              side: BorderSide(
                                                color: _minAge == step
                                                    ? JahezColors.deep
                                                    : Colors.transparent,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(11),
                                              ),
                                              showCheckmark: false,
                                              selected: _minAge == step,
                                              onSelected: (_) => setState(
                                                () => _minAge = step,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (failed) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                !loaded
                                    ? strings.serviceUnavailable
                                    : strings.cachedStock,
                              ),
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: _refresh,
                                child: Text(strings.retry),
                              ),
                            ),
                          ] else if (!loaded && !ageView) ...[
                            const SizedBox(height: 12),
                            const LinearProgressIndicator(),
                          ],
                          if (loaded) ...[
                            const SizedBox(height: 14),
                            Semantics(
                              header: true,
                              child: Text(
                                ageView
                                    ? strings.stockAgeOldestFirst
                                    : strings.dispatchAvailableStock,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if ((ageView ? lots : rows).isEmpty &&
                                (!failed ||
                                    (ageView
                                        ? _ageRows!.isNotEmpty
                                        : available.isNotEmpty))) ...[
                              const SizedBox(height: 12),
                              Builder(
                                builder: (context) {
                                  final hasData = ageView
                                      ? _ageRows!.isNotEmpty
                                      : available.isNotEmpty;
                                  return WorkflowEmpty(
                                    title: hasData
                                        ? strings.noMatchingStock
                                        : ageView
                                        ? strings.stockAgeEmpty
                                        : strings.workflowStockEmpty,
                                    message: hasData
                                        ? strings.workflowSearchStockHelp
                                        : ageView
                                        ? strings.stockAgeHelp
                                        : strings.workflowStockHelp,
                                    icon: hasData
                                        ? Icons.search_off
                                        : ageView
                                        ? Icons.hourglass_bottom_outlined
                                        : Icons.inventory_2_outlined,
                                    actionLabel: hasData
                                        ? strings.workflowClearSearch
                                        : strings.workflowBackHome,
                                    onAction: hasData
                                        ? _clearSearch
                                        : widget.onHome,
                                  );
                                },
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    sliver: ageView
                        ? SliverList.builder(
                            itemCount: lots.length,
                            itemBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: StockAgeCard(lot: lots[index]),
                            ),
                          )
                        : SliverList.builder(
                            itemCount: rows.length,
                            itemBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: StockBalanceCard(stock: rows[index]),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.ageView, required this.onSelect});

  final bool ageView;
  final ValueChanged<_StockView> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final options = {
      _StockView.balance: strings.stockBalancesView,
      _StockView.age: strings.stockAgeView,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: JahezColors.lavender,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(
          children: [
            for (final option in options.entries)
              Expanded(
                child: ChoiceChip(
                  label: Text(
                    option.value,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: (option.key == _StockView.age) == ageView
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: (option.key == _StockView.age) == ageView
                        ? JahezColors.deep
                        : JahezColors.ink,
                  ),
                  padding: const EdgeInsets.all(2),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: JahezColors.lavender,
                  selectedColor: Colors.white,
                  side: BorderSide(
                    color: (option.key == _StockView.age) == ageView
                        ? JahezColors.deep
                        : Colors.transparent,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                  showCheckmark: false,
                  selected: (option.key == _StockView.age) == ageView,
                  onSelected: (_) => onSelect(option.key),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StockSummary extends StatelessWidget {
  const _StockSummary({required this.cartons, required this.items});

  final int? cartons;
  final int? items;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final cartonText = cartons == null ? '—' : workerNumber(context, cartons!);
    final itemText = items == null ? '—' : workerNumber(context, items!);
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 320 ||
            MediaQuery.textScalerOf(context).scale(14) > 19 ||
            cartonText.length > 7 ||
            itemText.length > 7;
        final width = stacked
            ? constraints.maxWidth
            : (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: width,
              child: _StockMetric(
                value: cartonText,
                label: strings.stockTotalCartons,
                semantics: cartons == null
                    ? '${strings.stockTotalCartons}: —'
                    : strings.stockResultCartons(cartons!),
                asset: 'assets/brand/stock-cartons.png',
                primary: true,
              ),
            ),
            SizedBox(
              width: width,
              child: _StockMetric(
                value: itemText,
                label: strings.stockItemsLabel,
                semantics: items == null
                    ? '${strings.stockItemsLabel}: —'
                    : strings.stockResultItems(items!),
                asset: 'assets/brand/stock-items.png',
                primary: false,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StockMetric extends StatelessWidget {
  const _StockMetric({
    required this.value,
    required this.label,
    required this.semantics,
    required this.asset,
    required this.primary,
  });

  final String value;
  final String label;
  final String semantics;
  final String asset;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final foreground = primary ? Colors.white : JahezColors.ink;
    return Semantics(
      label: semantics,
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 82),
          padding: const EdgeInsetsDirectional.fromSTEB(11, 9, 8, 9),
          decoration: BoxDecoration(
            color: primary ? JahezColors.deep : JahezColors.lavender,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      value,
                      style: textTheme.headlineMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      style: textTheme.bodySmall?.copyWith(color: foreground),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Image.asset(asset, width: 53, height: 49, fit: BoxFit.contain),
            ],
          ),
        ),
      ),
    );
  }
}
