import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/generated/worker_strings.dart';
import 'worker_workflow.dart';

const _appInfo = MethodChannel('online.jahez.worker/app-info');

Future<void> openWorkerHelp(
  BuildContext context, {
  required String warehouse,
  Future<DateTime?> Function()? lastChecked,
  bool? connected,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: workerWorkflowBackground,
  builder: (_) => _WorkerHelp(
    warehouse: warehouse,
    lastChecked: lastChecked,
    connected: connected,
  ),
);

class _WorkerHelp extends StatefulWidget {
  const _WorkerHelp({
    required this.warehouse,
    this.lastChecked,
    this.connected,
  });
  final String warehouse;
  final Future<DateTime?> Function()? lastChecked;
  final bool? connected;
  @override
  State<_WorkerHelp> createState() => _WorkerHelpState();
}

class _WorkerHelpState extends State<_WorkerHelp> {
  late final _info = _loadInfo();
  late final _checked = _loadChecked();
  Future<Map<String, Object?>?> _loadInfo() async {
    try {
      return await _appInfo
          .invokeMapMethod<String, Object?>('read')
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    }
  }

  Future<DateTime?> _loadChecked() async {
    try {
      return await widget.lastChecked?.call().timeout(
        const Duration(seconds: 3),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .85,
        ),
        child: FutureBuilder(
          future: (_info, _checked).wait,
          builder: (context, snapshot) {
            final info = snapshot.data?.$1;
            final date = snapshot.data?.$2?.toLocal();
            final version = info?['version'];
            final build = info?['build'];
            final installed = version == null || build == null
                ? s.workerUnavailable
                : '$version ($build)';
            final checked = date == null
                ? s.workerUnavailable
                : '${MaterialLocalizations.of(context).formatShortDate(date)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
            final reference = widget.connected == true
                ? 'SYNC-CONNECTED'
                : widget.connected == false
                ? 'SYNC-CONNECTION-FAILED'
                : 'SYNC-NOT-CHECKED';
            final details =
                'Jahez Worker\n${s.workerAppVersion}: $installed\n${s.warehouse}: ${widget.warehouse}\n${s.workerLastSync}: $checked\n${s.workerSupportReference}: $reference';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
                  child: Row(
                    spacing: 12,
                    children: [
                      const WorkflowIcon(Icons.help_outline),
                      Expanded(
                        child: Text(
                          s.workerAboutHelp,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const CloseButton(),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(s.workerHelpText),
                        const SizedBox(height: 16),
                        WorkflowPanel(
                          child: Column(
                            spacing: 14,
                            children: [
                              for (final row in [
                                (s.workerAppVersion, installed),
                                (s.warehouse, widget.warehouse),
                                (s.workerLastSync, checked),
                                (s.workerSupportReference, reference),
                              ])
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 14,
                                  children: [
                                    Expanded(child: Text(row.$1)),
                                    Flexible(
                                      child: Text(
                                        row.$2,
                                        textAlign: TextAlign.end,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleSmall,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed:
                              snapshot.connectionState == ConnectionState.done
                              ? () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: details),
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(s.workerSupportCopied),
                                      ),
                                    );
                                  }
                                }
                              : null,
                          icon: const Icon(Icons.copy_outlined),
                          label: Text(s.workerCopySupport),
                        ),
                      ],
                    ),
                  ),
                ),
                WorkflowFooter(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(s.done),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
