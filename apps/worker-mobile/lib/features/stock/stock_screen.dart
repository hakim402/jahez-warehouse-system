import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../dispatch/dispatch_repository.dart';
import 'stock_balance_card.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key, required this.repository});

  final DispatchRepository repository;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

enum _StockFilter { customer, supplier, brand, product }

class _StockScreenState extends State<StockScreen> {
  List<WorkerStock>? _rows;
  _StockFilter _filter = _StockFilter.customer;
  String _search = '';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final stock = await widget.repository.cachedStock();
      if (mounted) setState(() => _rows = stock);
    } catch (_) {
      // A fresh stock request can recover an unreadable local snapshot.
    }
    await _refresh();
  }

  Future<void> _refresh() async {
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

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final filters = {
      _StockFilter.customer: strings.customerMark,
      _StockFilter.supplier: strings.stockSupplier,
      _StockFilter.brand: strings.stockBrand,
      _StockFilter.product: strings.stockProduct,
    };
    final rows = (_rows ?? []).where((row) {
      final text = switch (_filter) {
        _StockFilter.customer => [
          row.customerMark,
          row.customerName,
        ].nonNulls.join(' '),
        _StockFilter.supplier => row.supplierName,
        _StockFilter.brand => row.group.brand,
        _StockFilter.product => row.nameFor(language),
      };
      return row.cartons > 0 &&
          (_search.isEmpty || text?.toLowerCase().contains(_search) == true);
    }).toList();
    final cartons = rows.fold(0, (total, row) => total + row.cartons);

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  strings.stock,
                                  style: theme.textTheme.headlineLarge
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Image.asset(
                              'assets/brand/jahez-icon-brand.png',
                              width: 42,
                              height: 34,
                              excludeFromSemantics: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _StockSummary(
                          cartons: _rows == null ? null : cartons,
                          items: _rows == null ? null : rows.length,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: strings.searchStock,
                            prefixIcon: const Icon(Icons.search),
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
                                          for (final option in filters.entries)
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
                                                    color: _filter == option.key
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
                        if (_failed) ...[
                          const SizedBox(height: 12),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _rows == null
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
                        ] else if (_rows == null) ...[
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(),
                        ],
                        if (_rows != null) ...[
                          const SizedBox(height: 14),
                          Semantics(
                            header: true,
                            child: Text(
                              strings.dispatchAvailableStock,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          if (rows.isEmpty) ...[
                            const SizedBox(height: 12),
                            Text(strings.noMatchingStock),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                  sliver: SliverList.builder(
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
          constraints: const BoxConstraints(minHeight: 104),
          padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 8, 14),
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
                      style: textTheme.headlineLarge?.copyWith(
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
              Image.asset(asset, width: 64, height: 70, fit: BoxFit.contain),
            ],
          ),
        ),
      ),
    );
  }
}
