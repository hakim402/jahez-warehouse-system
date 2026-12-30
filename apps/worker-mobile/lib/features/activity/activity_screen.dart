import 'package:flutter/material.dart';

import '../../shared/widgets/product_thumbnail.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../../api/stock_movement.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import 'activity_repository.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.repository});

  final ActivityRepository repository;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityEntry {
  const _ActivityEntry.day(this.label) : movement = null;
  const _ActivityEntry.row(this.movement) : label = null;

  final String? label;
  final StockMovement? movement;
}

class _ActivityScreenState extends State<ActivityScreen> {
  final _scroll = ScrollController();
  List<StockMovement>? _movements;
  String? _cursor;
  bool _failed = false;
  bool _refreshing = false;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 240) _loadMore();
  }

  Future<void> _load() async {
    try {
      final page = await widget.repository.movements();
      if (!mounted) return;
      setState(() {
        _movements = page.movements;
        _cursor = page.nextCursor;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await _load();
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore || _refreshing) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.repository.movements(cursor: cursor);
      if (!mounted) return;
      setState(() {
        _movements = [...?_movements, ...page.movements];
        _cursor = page.nextCursor;
      });
    } catch (_) {
      // Keep the loaded rows; reaching the end again retries the same cursor.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _dayLabel(BuildContext context, DateTime day) {
    final strings = WorkerStrings.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final difference = today.difference(day).inDays;
    if (difference == 0) return strings.activityToday;
    if (difference == 1) return strings.activityYesterday;
    return MaterialLocalizations.of(context).formatMediumDate(day);
  }

  List<_ActivityEntry> _entries(
    BuildContext context,
    List<StockMovement> movements,
  ) {
    final entries = <_ActivityEntry>[];
    DateTime? day;
    for (final movement in movements) {
      final local = movement.createdAt.toLocal();
      final current = DateTime(local.year, local.month, local.day);
      if (day == null || current != day) {
        day = current;
        entries.add(_ActivityEntry.day(_dayLabel(context, current)));
      }
      entries.add(_ActivityEntry.row(movement));
    }
    return entries;
  }

  Future<void> _openDetails(StockMovement movement) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (context) => _MovementDetails(movement: movement),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = WorkerStrings.of(context);
    final movements = _movements;
    final entries = _entries(context, movements ?? const []);
    return ColoredBox(
      color: workerWorkflowBackground,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: movements != null && movements.isEmpty && !_failed
                  ? WorkerEmptyScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                      emptyState: WorkflowEmpty(
                        title: strings.activityNoMovements,
                        message: strings.workflowActivityHelp,
                        illustration: WorkerEmptyIllustration.activity,
                      ),
                      children: [
                        _ActivityHeader(
                          failed: false,
                          loaded: true,
                          onRefresh: _refresh,
                        ),
                      ],
                    )
                  : ListView.builder(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                      itemCount: entries.length + 2,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return _ActivityHeader(
                            failed: _failed,
                            loaded: movements != null,
                            onRefresh: _refresh,
                          );
                        }
                        if (index == entries.length + 1) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: _loadingMore
                                ? const LinearProgressIndicator()
                                : _cursor == null
                                ? const SizedBox.shrink()
                                : TextButton(
                                    onPressed: _refreshing ? null : _loadMore,
                                    child: Text(strings.officeMore),
                                  ),
                          );
                        }
                        final entry = entries[index - 1];
                        final movement = entry.movement;
                        if (movement == null) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      entry.label!,
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                ),
                                if (index == 1)
                                  IconButton.outlined(
                                    onPressed: _refreshing ? null : _refresh,
                                    tooltip: strings.activityRefresh,
                                    style: IconButton.styleFrom(
                                      foregroundColor: JahezColors.deep,
                                      backgroundColor: Colors.white,
                                      side: const BorderSide(
                                        color: JahezColors.border,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 22,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _MovementCard(
                            movement: movement,
                            onTap: () => _openDetails(movement),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityHeader extends StatelessWidget {
  const _ActivityHeader({
    required this.failed,
    required this.loaded,
    required this.onRefresh,
  });

  final bool failed;
  final bool loaded;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        WorkflowPanel(
          color: JahezColors.lavender,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final headingStyle = theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              );
              final label = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(strings.activity, style: headingStyle),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.workflowActivitySubtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: JahezColors.muted,
                    ),
                  ),
                ],
              );
              final illustration = Image.asset(
                'assets/brand/activity-history.png',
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
        if (!loaded && !failed)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: LinearProgressIndicator(),
          ),
        if (failed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.serviceUnavailable,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: JahezColors.muted,
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: onRefresh,
                    child: Text(strings.retry),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MovementCard extends StatelessWidget {
  const _MovementCard({required this.movement, required this.onTap});

  final StockMovement movement;
  final VoidCallback onTap;

  String _quantity(BuildContext context) =>
      '${movement.cartons < 0 ? '−' : '+'}'
      '${workerNumber(context, movement.cartons.abs())}';

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final title = switch (movement.kind) {
      StockMovementKind.receipt => strings.activityStockReceived,
      StockMovementKind.dispatch => strings.activityStockDispatched,
      StockMovementKind.adjust => strings.activityStockAdjusted,
    };
    final secondary = switch (movement.kind) {
      StockMovementKind.dispatch => movement.customerLabel,
      _ => movement.reason,
    };
    final productLine = [
      movement.nameFor(language),
      secondary,
    ].nonNulls.join(' · ');
    final reference = movement.reference;
    final local = movement.createdAt.toLocal();
    final quantityColor = switch (movement.kind) {
      StockMovementKind.dispatch => JahezColors.deep,
      StockMovementKind.adjust =>
        movement.cartons < 0 ? const Color(0xffc7771a) : JahezColors.brand,
      StockMovementKind.receipt => WorkerTone.success.foreground,
    };
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: JahezColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProductThumbnail(
                reference: movement.photoUrl,
                size: 40,
                fallback: Container(
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: movement.kind == StockMovementKind.adjust
                        ? const Color(0xfffff1e4)
                        : JahezColors.lavender,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Image.asset(
                    switch (movement.kind) {
                      StockMovementKind.receipt =>
                        'assets/brand/activity-received.png',
                      StockMovementKind.dispatch =>
                        'assets/brand/activity-dispatched.png',
                      StockMovementKind.adjust =>
                        'assets/brand/activity-adjusted.png',
                    },
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (reference != null)
                      Text(
                        reference,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    if (productLine.isNotEmpty)
                      Text(
                        productLine,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatTimeOfDay(TimeOfDay.fromDateTime(local)),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: JahezColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      _quantity(context),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: quantityColor,
                      ),
                    ),
                  ),
                  Text(
                    strings.stockCartonUnit(movement.cartons.abs()),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: JahezColors.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Icon(
                    Icons.chevron_right,
                    size: 22,
                    color: JahezColors.muted,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MovementDetails extends StatelessWidget {
  const _MovementDetails({required this.movement});

  final StockMovement movement;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final local = movement.createdAt.toLocal();
    final cartons = movement.cartons.abs();
    final product = movement.nameFor(language);
    final rows = <(String, String)>[
      if (product != null) (strings.activityProduct, product),
      (
        strings.activityCartons,
        '${movement.cartons < 0 ? '−' : '+'}'
            '${workerNumber(context, cartons)} '
            '${strings.stockCartonUnit(cartons)}',
      ),
      if (movement.quantity != null)
        (strings.activityQuantity, workerNumber(context, movement.quantity!)),
      if (movement.supplierName != null)
        (strings.stockSupplier, movement.supplierName!),
      if (movement.customerLabel != null)
        (strings.customerMark, movement.customerLabel!),
      if (movement.reason != null) (strings.activityReason, movement.reason!),
      (
        strings.activityTime,
        '${MaterialLocalizations.of(context).formatMediumDate(local)} · '
            '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(local))}',
      ),
    ];
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ProductThumbnail(
                  reference: movement.photoUrl,
                  size: 56,
                  fallback: Container(
                    width: 56,
                    height: 56,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: movement.kind == StockMovementKind.adjust
                          ? const Color(0xfffff1e4)
                          : JahezColors.lavender,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Image.asset(
                      switch (movement.kind) {
                        StockMovementKind.receipt =>
                          'assets/brand/activity-received.png',
                        StockMovementKind.dispatch =>
                          'assets/brand/activity-dispatched.png',
                        StockMovementKind.adjust =>
                          'assets/brand/activity-adjusted.png',
                      },
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        switch (movement.kind) {
                          StockMovementKind.receipt =>
                            strings.activityStockReceived,
                          StockMovementKind.dispatch =>
                            strings.activityStockDispatched,
                          StockMovementKind.adjust =>
                            strings.activityStockAdjusted,
                        },
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (movement.reference != null)
                        Text(
                          movement.reference!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        row.$1,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Text(
                        row.$2,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(strings.done),
            ),
          ],
        ),
      ),
    );
  }
}
