import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../dispatch/dispatch_repository.dart';
import 'stock_balance_card.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({
    super.key,
    required this.repository,
    required this.warehouseName,
  });

  final DispatchRepository repository;
  final String warehouseName;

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
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Image.asset(
                          'assets/brand/jahez-icon-brand.png',
                          width: 40,
                          height: 34,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          strings.stock,
                          style: theme.textTheme.headlineMedium,
                        ),
                        Text(
                          widget.warehouseName,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: strings.searchStock,
                            prefixIcon: const Icon(Icons.search),
                            fillColor: JahezColors.lavender,
                          ),
                          onChanged: (value) => setState(
                            () => _search = value.trim().toLowerCase(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            spacing: 6,
                            children: [
                              for (final option in filters.entries)
                                ChoiceChip(
                                  label: Text(option.value),
                                  labelStyle: theme.textTheme.labelLarge
                                      ?.copyWith(
                                        color: _filter == option.key
                                            ? Colors.white
                                            : JahezColors.ink,
                                      ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  labelPadding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  backgroundColor: JahezColors.lavender,
                                  selectedColor: JahezColors.deep,
                                  side: BorderSide.none,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  showCheckmark: false,
                                  selected: _filter == option.key,
                                  onSelected: (_) =>
                                      setState(() => _filter = option.key),
                                ),
                            ],
                          ),
                        ),
                        if (_failed) ...[
                          Text(
                            _rows == null
                                ? strings.serviceUnavailable
                                : strings.cachedStock,
                          ),
                          TextButton(
                            onPressed: _refresh,
                            child: Text(strings.retry),
                          ),
                        ] else if (_rows == null)
                          const LinearProgressIndicator(),
                        if (_rows != null) ...[
                          const SizedBox(height: 12),
                          if (rows.isEmpty)
                            Text(strings.noMatchingStock)
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    strings.stockResultItems(rows.length),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    strings.stockResultCartons(cartons),
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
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
