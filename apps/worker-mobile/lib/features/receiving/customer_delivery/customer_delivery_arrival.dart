import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/worker_theme.dart';
import '../../../shared/widgets/worker_empty_state.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/customer_delivery.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../receiving_repository.dart';

AppBar customerDeliveryArrivalAppBar(BuildContext context, VoidCallback back) {
  final strings = WorkerStrings.of(context);
  return AppBar(
    backgroundColor: Colors.white,
    leading: BackButton(onPressed: back, color: JahezColors.deep),
    titleSpacing: 0,
    title: Text(
      strings.deliveryCustomerDeliveryTitle,
      style: Theme.of(context).textTheme.titleMedium,
    ),
    actions: [
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 16),
        child: Text(
          strings.deliveryStepOf(1, 3),
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    ],
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(36),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, label) in [
              strings.deliveryArrival,
              strings.deliveryGoodsStep,
              strings.deliveryReviewStep,
            ].indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Divider(
                        height: 5,
                        thickness: 3,
                        color: index == 0
                            ? JahezColors.deep
                            : JahezColors.border,
                      ),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: index == 0
                              ? JahezColors.deep
                              : JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class CustomerDeliveryArrival extends StatelessWidget {
  const CustomerDeliveryArrival({
    super.key,
    required this.draft,
    required this.repository,
    required this.onChanged,
  });

  final CustomerDelivery draft;
  final ReceivingRepository repository;
  final ValueChanged<Map<String, Object?>> onChanged;
  static const _automaticMarkKey = '_customerShippingMark';
  Map<String, Object?> get _data => draft.data;

  Future<void> _chooseCustomer(BuildContext context) async {
    final customer = await showModalBottomSheet<_ArrivalCustomer>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ArrivalCustomerPicker(
        repository: repository,
        existingName: _data['proposedCustomerName'] as String?,
      ),
    );
    if (customer == null || !context.mounted || !repository.active) return;
    final mark = _data['shippingMark'] as String?;
    final replaceMark =
        mark == null || mark.trim().isEmpty || mark == _data[_automaticMarkKey];
    onChanged({
      'customerId': customer.id,
      'customerName': customer.id == null ? null : customer.name,
      'proposedCustomerName': customer.id == null ? customer.name : null,
      if (replaceMark) ...{
        'shippingMark': customer.shippingMark,
        _automaticMarkKey: customer.shippingMark,
      },
    });
  }

  Future<void> _editTime(BuildContext context, DateTime old) async {
    final first = DateTime(2000);
    final last = DateTime.now().add(const Duration(days: 1));
    final date = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate: old.isBefore(first) || old.isAfter(last) ? null : old,
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(old),
    );
    if (time != null && context.mounted && repository.active) {
      onChanged({
        'receivedAt': DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ).toUtc().toIso8601String(),
      });
    }
  }

  Future<void> _editTransport(
    BuildContext context,
    Map<String, String> fields,
  ) async {
    final values = {
      for (final key in fields.keys) key: _data[key]?.toString() ?? '',
    };
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final strings = WorkerStrings.of(sheetContext);
        return _ArrivalSheet(
          title: strings.deliveryTransportDetails,
          children: [
            for (final field in fields.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  initialValue: values[field.key],
                  decoration: InputDecoration(labelText: field.value),
                  onChanged: (value) => values[field.key] = value,
                ),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(sheetContext, true),
              child: Text(strings.save),
            ),
          ],
        );
      },
    );
    if (saved == true && context.mounted && repository.active) {
      onChanged(values.map((key, value) => MapEntry(key, value.trim())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final received = DateTime.parse(_data['receivedAt'] as String).toLocal();
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(received),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final customer = draft.customer;
    final transport = {
      'sender': strings.deliverySender,
      'carrier': strings.deliveryCarrier,
      'trackingReference': strings.deliveryTracking,
      'workerNote': strings.deliveryArrivalNote,
    };
    final hasTransport = transport.keys.any(
      (key) => (_data[key] as String?)?.trim().isNotEmpty == true,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        WorkflowPanel(
          color: const Color(0xff302443),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        strings.deliveryStepArrivalTitle,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (repository.warehouseName case final warehouse?)
                      Text(
                        warehouse,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: const Color(0xffe9def7),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                Icons.warehouse_outlined,
                size: 42,
                color: Color(0xffc9b6e1),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                strings.deliveryCustomerCard,
                style: theme.textTheme.titleLarge,
              ),
            ),
            Text(strings.deliveryRequired, style: theme.textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 8),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: WorkflowIcon(
              customer.isEmpty ? Icons.search : Icons.person_outline,
            ),
            title: Text(
              customer.isEmpty ? strings.deliveryChooseCustomerTitle : customer,
            ),
            subtitle: Text(
              customer.isEmpty
                  ? strings.deliverySearchHint
                  : _data['customerId'] != null
                  ? strings.deliveryKnown
                  : strings.deliveryNameOnlyBadge,
            ),
            trailing: Icon(
              customer.isEmpty ? Icons.chevron_right : Icons.edit_outlined,
              color: JahezColors.deep,
            ),
            onTap: () => _chooseCustomer(context),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          strings.deliveryReceivingDetails,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        WorkflowPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: ValueKey(_data[_automaticMarkKey]),
                initialValue: _data['shippingMark'] as String?,
                decoration: InputDecoration(
                  labelText: strings.deliveryShippingMark,
                  hintText: strings.deliveryShippingMarkHint,
                ),
                onChanged: (value) => onChanged({'shippingMark': value}),
              ),
              const SizedBox(height: 10),
              TextFormField(
                initialValue: _data['receivingArea'] as String?,
                decoration: InputDecoration(
                  labelText: strings.deliveryReceivingArea,
                  hintText: strings.deliveryReceivingAreaHint,
                ),
                onChanged: (value) => onChanged({'receivingArea': value}),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                dense: true,
                leading: const Icon(Icons.person_outline),
                title: Text(strings.deliveryReceivedBy),
                subtitle: Text(
                  repository.workerName ?? strings.deliverySignedWorker,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: const Icon(Icons.schedule),
                title: Text(strings.deliveryArrivalTime),
                subtitle: Text(
                  '${localizations.formatShortDate(received)} · $time',
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editTime(context, received),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(strings.deliveryTransportDetails),
            subtitle: Text(
              hasTransport
                  ? strings.deliveryTransportAdded
                  : strings.deliveryOptional,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _editTransport(context, transport),
          ),
        ),
      ],
    );
  }
}

class _ArrivalCustomer {
  const _ArrivalCustomer(this.name, {this.id, this.shippingMark});
  final String name;
  final String? id;
  final String? shippingMark;
}

class _ArrivalCustomerPicker extends StatefulWidget {
  const _ArrivalCustomerPicker({required this.repository, this.existingName});
  final ReceivingRepository repository;
  final String? existingName;

  @override
  State<_ArrivalCustomerPicker> createState() => _ArrivalCustomerPickerState();
}

class _ArrivalCustomerPickerState extends State<_ArrivalCustomerPicker> {
  Timer? _debounce;
  Future<List<Map<String, Object?>>>? _results;
  bool _nameOnly = false;
  bool _waiting = false;
  String _query = '';
  late String _name = widget.existingName ?? '';

  bool get _online => widget.repository.sync.lastCheckSucceeded == true;

  @override
  void initState() {
    super.initState();
    _nameOnly = widget.existingName != null;
    if (_online && !_nameOnly) _results = _search('');
  }

  Future<List<Map<String, Object?>>> _search(String query) async =>
      widget.repository.customers(query);

  void _queueSearch(String value) {
    _debounce?.cancel();
    setState(() {
      _query = value;
      _results = null;
      _waiting = true;
    });
    _debounce = Timer(const Duration(milliseconds: 250), () {
      setState(() {
        _results = _search(_query.trim());
        _waiting = false;
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return _ArrivalSheet(
      title: _nameOnly
          ? strings.deliveryEnterName
          : strings.deliveryChooseCustomerTitle,
      footer: _nameOnly
          ? null
          : FilledButton.tonalIcon(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () {
                _debounce?.cancel();
                FocusScope.of(context).unfocus();
                setState(() {
                  _waiting = false;
                  _name = _query;
                  _nameOnly = true;
                });
              },
              label: Text(strings.deliveryEnterNameOnly),
            ),
      children: _nameOnly
          ? [
              TextFormField(
                key: const ValueKey('arrival-customer-name'),
                initialValue: _name,
                decoration: InputDecoration(
                  labelText: strings.deliveryNameOnDelivery,
                ),
                onChanged: (value) => setState(() => _name = value),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(strings.deliveryNameOnlyBadge),
              ),
              FilledButton(
                onPressed: _name.trim().isEmpty
                    ? null
                    : () => Navigator.pop(
                        context,
                        _ArrivalCustomer(_name.trim()),
                      ),
                child: Text(strings.deliveryUseName),
              ),
              if (_online)
                TextButton(
                  onPressed: () => setState(() {
                    _nameOnly = false;
                    _results = _search(_query.trim());
                  }),
                  child: Text(strings.deliveryChooseCustomerTitle),
                ),
            ]
          : [
              if (_online) ...[
                TextFormField(
                  key: const ValueKey('arrival-customer-search'),
                  initialValue: _query,
                  inputFormatters: [LengthLimitingTextInputFormatter(200)],
                  decoration: InputDecoration(
                    labelText: strings.deliverySearchHint,
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: _queueSearch,
                ),
                FutureBuilder(
                  future: _results,
                  builder: (context, snapshot) {
                    if (_waiting ||
                        snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: LinearProgressIndicator(),
                      );
                    }
                    if (snapshot.hasError) {
                      return Text(strings.deliveryLookupOffline);
                    }
                    final results = snapshot.data ?? const [];
                    if (results.isEmpty) {
                      return WorkerEmptyState(
                        title: strings.deliveryNoCustomers,
                        illustration: WorkerEmptyIllustration.customers,
                      );
                    }
                    return Column(
                      children: [
                        for (final item in results)
                          if (item['id'] case final String id)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const WorkflowIcon(Icons.person_outline),
                              title: Text(item['name'] as String),
                              subtitle: item['shippingMark'] is String
                                  ? Text(item['shippingMark'] as String)
                                  : null,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(
                                context,
                                _ArrivalCustomer(
                                  item['name'] as String,
                                  id: id,
                                  shippingMark: item['shippingMark'] as String?,
                                ),
                              ),
                            ),
                      ],
                    );
                  },
                ),
              ] else
                Text(strings.deliveryLookupOffline),
            ],
    );
  }
}

class _ArrivalSheet extends StatelessWidget {
  const _ArrivalSheet({
    required this.title,
    required this.children,
    this.footer,
  });
  final String title;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 14,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const CloseButton(),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(child: ListView(shrinkWrap: true, children: children)),
          if (footer case final action?) ...[const SizedBox(height: 8), action],
        ],
      ),
    ),
  );
}
