import 'package:flutter/material.dart';
import '../../../../app/worker_theme.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../receiving_header.dart';

Future<T?> openReceivingEditor<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: workerWorkflowBackground,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .85,
          child: child,
        ),
      ),
    );

class ReceivingEditorFrame extends StatelessWidget {
  const ReceivingEditorFrame({
    super.key,
    required this.drawer,
    required this.title,
    required this.product,
    required this.body,
  });
  final bool drawer;
  final String title, product;
  final Widget body;
  @override
  Widget build(BuildContext context) {
    if (!drawer) {
      return Scaffold(
        backgroundColor: workerWorkflowBackground,
        appBar: const ReceivingAppBar(
          step: 2,
          centerTitle: true,
          backgroundColor: workerWorkflowBackground,
        ),
        body: body,
      );
    }
    return Material(
      color: workerWorkflowBackground,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        product,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const CloseButton(),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
