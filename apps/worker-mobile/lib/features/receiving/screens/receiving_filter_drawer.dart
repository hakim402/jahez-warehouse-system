import 'package:flutter/material.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';

typedef ReceivingFilterOption = ({String value, String label, IconData icon});
List<ReceivingFilterOption> receivingFilterOptions(WorkerStrings s) => [
  (value: 'all', label: s.receivingAllRecords, icon: Icons.layers_outlined),
  (value: 'todo', label: s.receiveTasks, icon: Icons.inventory_2_outlined),
  (value: 'draft', label: s.receiveDrafts, icon: Icons.edit_note_outlined),
  (value: 'pending', label: s.receivePending, icon: Icons.sync_outlined),
  (value: 'history', label: s.receiveHistory, icon: Icons.history),
];

Future<String?> openReceivingFilters(BuildContext context, String current) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _ReceivingFilters(initial: current),
    );

class _ReceivingFilters extends StatelessWidget {
  const _ReceivingFilters({required this.initial});
  final String initial;
  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.receivingFilterRecords,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    style: IconButton.styleFrom(
                      backgroundColor: JahezColors.lavender,
                    ),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: JahezColors.deep),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                children: [
                  for (final option in receivingFilterOptions(s))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Material(
                        color: initial == option.value
                            ? JahezColors.lavender
                            : Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: initial == option.value
                                ? JahezColors.deep
                                : Colors.transparent,
                          ),
                        ),
                        child: Semantics(
                          selected: initial == option.value,
                          button: true,
                          child: ListTile(
                            key: ValueKey('receiving-filter-${option.value}'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 1,
                            ),
                            title: Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: JahezColors.lavender,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    option.icon,
                                    color: JahezColors.deep,
                                    size: 21,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    option.label,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ),
                              ],
                            ),
                            trailing: Icon(
                              initial == option.value
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: initial == option.value
                                  ? JahezColors.deep
                                  : JahezColors.muted,
                            ),
                            onTap: () => Navigator.pop(context, option.value),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
