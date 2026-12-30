import 'package:flutter/material.dart';

import '../../../../api/worker_review.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../shared/widgets/product_thumbnail.dart';
import '../../../../shared/widgets/worker_empty_state.dart';
import '../../../../shared/widgets/worker_workflow.dart';

class KnownProductSearchScreen extends StatefulWidget {
  const KnownProductSearchScreen({
    super.key,
    required this.rows,
    required this.search,
  });
  final List<Map<String, Object?>> rows;
  final Future<List<Map<String, Object?>>> Function(String) search;

  @override
  State<KnownProductSearchScreen> createState() =>
      _KnownProductSearchScreenState();
}

class _KnownProductSearchScreenState extends State<KnownProductSearchScreen> {
  final _query = TextEditingController();
  late Future<List<Map<String, Object?>>> _results = Future.value(widget.rows);

  void _search(String query) => setState(() {
    _results = query.isEmpty
        ? Future.value(widget.rows)
        : Future<List<Map<String, Object?>>>.sync(() => widget.search(query));
    // FutureBuilder attaches on the next frame; keep immediate failures handled.
    _results.ignore();
  });

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        foregroundColor: JahezColors.deep,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(20) > 30
            ? 104
            : 56,
        title: Text(
          s.findKnownProduct,
          maxLines: 2,
          style: text.titleLarge?.copyWith(fontSize: 20),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  child: TextField(
                    key: const ValueKey('known-product-query'),
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    style: text.bodyMedium,
                    onChanged: _search,
                    onSubmitted: _search,
                    decoration: InputDecoration(
                      hintText: s.catalogSearchHint,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 22,
                        color: JahezColors.deep,
                      ),
                      suffixIcon: IconButton(
                        tooltip: s.catalogClearSearch,
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: _query.text.isEmpty
                            ? null
                            : () {
                                _query.clear();
                                _search('');
                              },
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: FutureBuilder<List<Map<String, Object?>>>(
                    future: _results,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Text(
                              s.catalogUnavailable,
                              textAlign: TextAlign.center,
                              style: text.bodyMedium,
                            ),
                          ),
                        );
                      }
                      final rows = snapshot.data ?? [];
                      return WorkerEmptyScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        emptyState: rows.isEmpty
                            ? WorkerEmptyState(
                                title: s.emptyCatalogTitle,
                                message: s.emptyCatalogHelp,
                                illustration: WorkerEmptyIllustration.catalog,
                              )
                            : null,
                        children: [
                          if (rows.isNotEmpty) ...[
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 12,
                              runSpacing: 6,
                              children: [
                                Text(
                                  s.dispatchProductsCount(rows.length),
                                  style: text.labelLarge?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                                Text(
                                  s.catalogTapToSelect,
                                  style: text.bodySmall?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            for (final row in rows) ...[
                              _CatalogResultCard(
                                row: row,
                                onSelect: () => Navigator.pop(context, row),
                              ),
                              const SizedBox(height: 10),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.info_outline,
                                  color: JahezColors.deep,
                                  size: 17,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    s.catalogSelectionHint,
                                    style: text.bodySmall?.copyWith(
                                      color: JahezColors.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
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

class _CatalogResultCard extends StatelessWidget {
  const _CatalogResultCard({required this.row, required this.onSelect});
  final Map<String, Object?> row;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    final name =
        ReviewProduct(
          row,
        ).nameFor(Localizations.localeOf(context).languageCode) ??
        s.stockProduct;
    final model = row['modelNo'] as String?;
    return WorkflowPanel(
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: ColoredBox(
                    color: JahezColors.lavender,
                    child: ProductThumbnail(
                      reference: row['photoUrl'] as String?,
                      size: 56,
                      catalog: true,
                      fallback: Image.asset(
                        'assets/brand/queue-cartons-icon.png',
                        width: 56,
                        height: 56,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: text.titleMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (model?.trim().isNotEmpty == true) ...[
                        const SizedBox(height: 5),
                        Text(
                          s.receivingModel(model!),
                          style: text.bodySmall?.copyWith(
                            fontSize: 12,
                            color: JahezColors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    color: JahezColors.deep,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(5),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: Colors.white,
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
