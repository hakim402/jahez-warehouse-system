import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../../shared/widgets/product_thumbnail.dart';
import '../../shared/widgets/worker_workflow.dart';

class DispatchCustomerSheet extends StatefulWidget {
  const DispatchCustomerSheet({
    super.key,
    required this.stock,
    required this.selected,
  });

  final List<WorkerStock> stock;
  final String? selected;

  @override
  State<DispatchCustomerSheet> createState() => _DispatchCustomerSheetState();
}

class _DispatchCustomerSheetState extends State<DispatchCustomerSheet> {
  late String? _selected = widget.selected;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final customers = <String, List<WorkerStock>>{};
    for (final row in widget.stock) {
      final id = row.customerId;
      if (id != null && row.cartons > 0) {
        customers.putIfAbsent(id, () => []).add(row);
      }
    }
    final filtered = customers.entries.where((customer) {
      return customer.value.any(
        (row) => [
          row.customerName,
          row.customerMark,
          row.nameFor(language),
        ].nonNulls.any((value) => value.toLowerCase().contains(_query)),
      );
    }).toList();
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .82,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          strings.dispatchSelectCustomer,
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: strings.dispatchCustomerSearch,
                    prefixIcon: const Icon(Icons.search),
                    fillColor: JahezColors.lavender,
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: filtered.isEmpty
                    ? WorkerEmptyScrollView(
                        emptyState: WorkflowEmpty(
                          title: strings.noMatchingStock,
                          message: strings.stockNoMatchesHelp,
                          illustration: WorkerEmptyIllustration.customers,
                        ),
                        children: const [],
                      )
                    : ListView.separated(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final customer = filtered[index];
                          return _customerCard(customer.key, customer.value);
                        },
                      ),
              ),
              WorkflowFooter(
                child: FilledButton(
                  onPressed: customers.containsKey(_selected)
                      ? () => Navigator.pop(context, _selected)
                      : null,
                  child: Text(strings.dispatchSelectCustomer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _customerCard(String id, List<WorkerStock> rows) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final language = Localizations.localeOf(context).languageCode;
    final first = rows.first;
    final name = rows
        .map((row) => row.customerName)
        .nonNulls
        .where((name) => name.trim().isNotEmpty)
        .firstOrNull;
    final mark = first.customerMark;
    final cartons = rows.fold(0, (total, row) => total + row.cartons);
    final selected = _selected == id;
    return Material(
      color: selected ? JahezColors.lavender : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? JahezColors.deep : JahezColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        checked: selected,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          onTap: () => setState(() => _selected = id),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name ?? mark ?? strings.customerMark,
                            style: text.titleMedium,
                          ),
                          if (name != null && mark != null && mark.isNotEmpty)
                            Text(
                              mark,
                              style: text.bodySmall?.copyWith(
                                color: JahezColors.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      fit: FlexFit.tight,
                      child: Text(
                        '${workerNumber(context, cartons)} ${strings.stockCartonUnit(cartons)}',
                        textAlign: TextAlign.end,
                        style: text.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: selected ? JahezColors.deep : JahezColors.muted,
                    ),
                  ],
                ),
                const Divider(height: 24, color: JahezColors.border),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        ProductThumbnail(
                          reference: row.photoUrl,
                          catalog: true,
                          size: 44,
                          fallback: const WorkflowIcon(
                            Icons.inventory_2_outlined,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            row.nameFor(language) ?? strings.stockProduct,
                            style: text.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          fit: FlexFit.tight,
                          child: Text(
                            '${workerNumber(context, row.cartons)} ${strings.stockCartonUnit(row.cartons)}',
                            textAlign: TextAlign.end,
                            style: text.bodySmall?.copyWith(
                              color: JahezColors.muted,
                            ),
                          ),
                        ),
                      ],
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
