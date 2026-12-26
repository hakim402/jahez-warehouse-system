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

    final hasData = ageView
        ? _ageRows?.isNotEmpty == true
        : available.isNotEmpty;
    final empty = ageView ? lots.isEmpty : rows.isEmpty;
    final placeholder = switch (_filter) {
      _StockFilter.customer => strings.stockSearchCustomerHint,
      _StockFilter.supplier => strings.stockSearchSupplierHint,
      _StockFilter.brand => strings.stockSearchBrandHint,
      _StockFilter.product => strings.stockSearchProductHint,
    };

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
                          _StockHeading(warehouseName: widget.warehouseName),
                          const SizedBox(height: 14),
                          _StockSummary(
                            cartons: _rows == null ? null : cartons,
                            items: _rows == null ? null : available.length,
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            spacing: 9,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _query,
                                  textInputAction: TextInputAction.search,
                                  decoration: InputDecoration(
                                    hintText: placeholder,
                                    prefixIcon: const Icon(
                                      Icons.search,
                                      size: 20,
                                    ),
                                    suffixIcon: _query.text.isEmpty
                                        ? null
                                        : IconButton(
                                            tooltip:
                                                strings.workflowClearSearch,
                                            onPressed: _clearSearch,
                                            icon: const Icon(Icons.close),
                                          ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 12,
                                    ),
                                  ),
                                  onChanged: (value) => setState(
                                    () => _search = value.trim().toLowerCase(),
                                  ),
                                ),
                              ),
                              IconButton.outlined(
                                tooltip: strings.stockSearchBy,
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: JahezColors.deep,
                                  minimumSize: const Size(48, 48),
                                  side: const BorderSide(
                                    color: JahezColors.border,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                ),
                                onPressed: () => _chooseSearchField(filters),
                                icon: const Icon(Icons.tune_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _ViewToggle(
                            selected: _view,
                            onSelect: (view) => setState(() => _view = view),
                          ),
                          if (ageView) ...[
                            const SizedBox(height: 10),
                            Semantics(
                              label: strings.stockAgeMinimumLabel,
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final step in _ageSteps)
                                    ChoiceChip(
                                      label: Text(
                                        step == 0
                                            ? strings.stockAgeAny
                                            : strings.stockAgeThreshold(step),
                                      ),
                                      labelStyle: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: _minAge == step
                                                ? JahezColors.deep
                                                : JahezColors.muted,
                                            fontWeight: FontWeight.w600,
                                          ),
                                      labelPadding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                      ),
                                      side: const BorderSide(
                                        color: JahezColors.border,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      backgroundColor: Colors.white,
                                      selectedColor: JahezColors.lavender,
                                      showCheckmark: false,
                                      selected: _minAge == step,
                                      onSelected: (_) =>
                                          setState(() => _minAge = step),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (failed) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                loaded
                                    ? strings.cachedStock
                                    : strings.serviceUnavailable,
                              ),
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: _refresh,
                                child: Text(strings.retry),
                              ),
                            ),
                          ] else if (!loaded) ...[
                            const SizedBox(height: 12),
                            const LinearProgressIndicator(),
                          ],
                          if (loaded) ...[
                            const SizedBox(height: 12),
                            _StockResultsHeading(
                              ageView: ageView,
                              syncedLabel: ageView && _ageSynced != null
                                  ? strings.receiptLastSync(
                                      DateFormat.yMMMd(
                                        locale,
                                      ).add_jm().format(_ageSynced!.toLocal()),
                                    )
                                  : null,
                            ),
                            if (empty && (!failed || hasData)) ...[
                              const SizedBox(height: 10),
                              _StockEmpty(
                                title: hasData
                                    ? strings.noMatchingStock
                                    : ageView
                                    ? strings.stockAgeEmpty
                                    : strings.workflowStockEmpty,
                                message: hasData
                                    ? strings.stockNoMatchesHelp
                                    : ageView
                                    ? strings.stockAgeHelp
                                    : strings.workflowStockHelp,
                                icon: hasData
                                    ? Icons.search_off
                                    : Icons.inventory_2_outlined,
                                actionLabel: hasData
                                    ? strings.stockClearFilters
                                    : ageView
                                    ? strings.stockViewBalances
                                    : strings.workflowBackHome,
                                onAction: hasData
                                    ? _resetFilters
                                    : ageView
                                    ? () => setState(
                                        () => _view = _StockView.balance,
                                      )
                                    : widget.onHome,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    sliver: SliverList.builder(
                      itemCount: ageView ? lots.length : rows.length,
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: ageView
                            ? StockAgeCard(lot: lots[index])
                            : StockBalanceCard(stock: rows[index]),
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

  void _resetFilters() {
    _query.clear();
    setState(() {
      _filter = _StockFilter.customer;
      _search = '';
      _minAge = 0;
    });
  }

  Future<void> _chooseSearchField(Map<_StockFilter, String> labels) async {
    FocusScope.of(context).unfocus();
    final chosen = await showModalBottomSheet<_StockFilter>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => _StockSearchSheet(labels: labels, initial: _filter),
    );
    if (mounted && chosen != null && chosen != _filter) {
      setState(() => _filter = chosen);
    }
  }
}

class _StockHeading extends StatelessWidget {
  const _StockHeading({required this.warehouseName});

  final String? warehouseName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      spacing: 12,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 5,
            children: [
              Semantics(
                header: true,
                child: Text(
                  WorkerStrings.of(context).stock,
                  style: text.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (warehouseName case final name? when name.isNotEmpty)
                Row(
                  spacing: 6,
                  children: [
                    const Icon(
                      Icons.warehouse_outlined,
                      size: 15,
                      color: JahezColors.muted,
                    ),
                    Expanded(
                      child: Text(
                        name,
                        style: text.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        Image.asset(
          'assets/brand/jahez-icon-brand.png',
          width: 44,
          height: 32,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
      ],
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.selected, required this.onSelect});

  final _StockView selected;
  final ValueChanged<_StockView> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final options = [
      (
        _StockView.balance,
        strings.stockBalancesView,
        Icons.inventory_2_outlined,
      ),
      (_StockView.age, strings.stockAgeView, Icons.schedule_rounded),
    ];
    return Row(
      spacing: 12,
      children: [
        for (final (view, label, icon) in options)
          Expanded(
            child: Builder(
              builder: (context) {
                final active = selected == view;
                final color = active ? JahezColors.deep : JahezColors.muted;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: active ? JahezColors.deep : JahezColors.border,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Semantics(
                    selected: active,
                    child: TextButton.icon(
                      onPressed: () => onSelect(view),
                      icon: Icon(icon, size: 18),
                      label: Text(label, textAlign: TextAlign.center),
                      style: TextButton.styleFrom(
                        foregroundColor: color,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        textStyle: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _StockResultsHeading extends StatelessWidget {
  const _StockResultsHeading({required this.ageView, this.syncedLabel});

  final bool ageView;
  final String? syncedLabel;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final secondaryStyle = text.bodySmall?.copyWith(color: JahezColors.muted);
    final title = Semantics(
      header: true,
      child: Text(
        ageView ? strings.stockReceiptLots : strings.dispatchAvailableStock,
        style: text.titleMedium,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        if (ageView)
          Row(
            spacing: 8,
            children: [
              Expanded(child: title),
              Flexible(
                child: Text(
                  strings.stockAgeOldestFirst,
                  style: secondaryStyle,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          )
        else
          title,
        if (syncedLabel case final synced?)
          Semantics(
            liveRegion: true,
            child: Row(
              spacing: 5,
              children: [
                const Icon(
                  Icons.sync_rounded,
                  size: 15,
                  color: JahezColors.muted,
                ),
                Expanded(child: Text(synced, style: secondaryStyle)),
              ],
            ),
          ),
      ],
    );
  }
}

class _StockEmpty extends StatelessWidget {
  const _StockEmpty({
    required this.title,
    required this.message,
    required this.icon,
    required this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final IconData icon;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return WorkflowPanel(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      child: Column(
        spacing: 7,
        children: [
          WorkflowIcon(icon),
          Text(title, textAlign: TextAlign.center, style: text.titleMedium),
          Text(
            message,
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: JahezColors.muted),
          ),
          if (onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

class _StockSearchSheet extends StatefulWidget {
  const _StockSearchSheet({required this.labels, required this.initial});

  final Map<_StockFilter, String> labels;
  final _StockFilter initial;

  @override
  State<_StockSearchSheet> createState() => _StockSearchSheetState();
}

class _StockSearchSheetState extends State<_StockSearchSheet> {
  late var _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    const icons = {
      _StockFilter.customer: Icons.assignment_outlined,
      _StockFilter.supplier: Icons.warehouse_outlined,
      _StockFilter.brand: Icons.inventory_2_outlined,
      _StockFilter.product: Icons.search,
    };
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.stockSearchBy, style: text.titleLarge),
            const SizedBox(height: 4),
            Text(strings.stockSearchFieldHelp, style: text.bodyMedium),
            const SizedBox(height: 12),
            Material(
              color: Colors.white,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: JahezColors.border),
              ),
              child: Column(
                children: [
                  for (final option in widget.labels.entries) ...[
                    if (option.key != _StockFilter.customer)
                      const Divider(height: 1, color: JahezColors.border),
                    ListTile(
                      selected: _selected == option.key,
                      selectedColor: JahezColors.deep,
                      selectedTileColor: JahezColors.lavender,
                      leading: Icon(icons[option.key], size: 20),
                      title: Text(option.value),
                      trailing: Icon(
                        _selected == option.key
                            ? Icons.check_circle_outline
                            : Icons.radio_button_unchecked,
                        size: 19,
                      ),
                      onTap: () => setState(() => _selected = option.key),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, _selected),
              child: Text(strings.done),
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
            constraints.maxWidth < 264 ||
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
    final narrow = MediaQuery.sizeOf(context).width < 350;
    final illustrationSize = narrow
        ? 48.0
        : primary
        ? 66.0
        : 62.0;
    return Semantics(
      label: semantics,
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
          decoration: BoxDecoration(
            color: primary ? null : JahezColors.lavender,
            gradient: primary
                ? const LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [
                      Color(0xff4320a9),
                      JahezColors.deep,
                      Color(0xff6944da),
                    ],
                  )
                : null,
            border: Border.all(
              color: primary ? JahezColors.deep : JahezColors.border,
            ),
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
                        fontSize: 31,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      style: textTheme.bodySmall?.copyWith(
                        color: primary ? Colors.white : JahezColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Image.asset(
                asset,
                width: illustrationSize,
                height: illustrationSize,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
