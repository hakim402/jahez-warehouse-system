import 'package:flutter/material.dart';
import '../../../../app/worker_theme.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../receiving_header.dart';

Future<T?> openReceivingEditor<T>(
  BuildContext context,
  Widget child, {
  double heightFactor = .85,
  bool constrainHeight = true,
  bool allowAccidentalDismissal = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: allowAccidentalDismissal,
  enableDrag: allowAccidentalDismissal,
  showDragHandle: allowAccidentalDismissal,
  backgroundColor: constrainHeight ? workerWorkflowBackground : Colors.white,
  builder: (context) {
    final content = constrainHeight
        ? SizedBox(
            height:
                MediaQuery.sizeOf(context).height *
                (MediaQuery.textScalerOf(context).scale(14) > 20
                    ? .85
                    : heightFactor),
            child: child,
          )
        : child;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: allowAccidentalDismissal
          ? content
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Flutter's built-in handle still permits dragging with enableDrag=false.
                // Keep the visual handle while transactional entry closes explicitly.
                SizedBox(
                  height: 48,
                  child: Center(
                    child: ExcludeSemantics(
                      child: Container(
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(
                          color: JahezColors.muted,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
                content,
              ],
            ),
    );
  },
);

class ReceivingEditorFrame extends StatelessWidget {
  const ReceivingEditorFrame({
    super.key,
    required this.drawer,
    required this.title,
    required this.product,
    required this.body,
    this.closeEnabled = true,
    this.leading,
    this.backgroundColor = workerWorkflowBackground,
  });
  final Widget? leading;
  final Color backgroundColor;
  final bool drawer;
  final bool closeEnabled;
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
      color: backgroundColor,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                ?leading,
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
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: closeEnabled ? () => Navigator.pop(context) : null,
                  style: leading == null
                      ? null
                      : IconButton.styleFrom(
                          backgroundColor: const Color(0xFFF0EBFC),
                        ),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
