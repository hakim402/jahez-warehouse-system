import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../dispatch/dispatch_repository.dart';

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
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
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
                        Text(
                          strings.stock,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Text(widget.warehouseName),
                        const SizedBox(height: 12),
                        TextField(
                          decoration: InputDecoration(
                            labelText: strings.searchStock,
                            prefixIcon: const Icon(Icons.search),
                          ),
                          onChanged: (value) => setState(
                            () => _search = value.trim().toLowerCase(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final option in filters.entries)
                              ChoiceChip(
                                label: Text(option.value),
                                selected: _filter == option.key,
                                onSelected: (_) =>
                                    setState(() => _filter = option.key),
                              ),
                          ],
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
                        if (_rows != null && rows.isEmpty)
                          Text(strings.noMatchingStock),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      final subtitle = [
                        row.customerLabel,
                        row.supplierName,
                        row.group.brand,
                      ].nonNulls.toSet().join(' · ');
                      return Card(
                        color: JahezColors.lavender,
                        child: ListTile(
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text(
                            row.nameFor(language) ?? strings.stockItem,
                          ),
                          subtitle: Text(
                            [
                              if (subtitle.isNotEmpty) subtitle,
                              strings.dispatchCartons(row.cartons),
                            ].join('\n'),
                          ),
                          trailing: row.cbm == null
                              ? null
                              : Text(
                                  strings.cbmValue(
                                    workerNumber(context, row.cbm!),
                                  ),
                                ),
                        ),
                      );
                    },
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
