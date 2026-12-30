import 'package:flutter/material.dart';

/// Keeps controls above an empty result and centers it in the space left over.
/// If large text or the keyboard leaves less room, the content still scrolls.
class WorkerEmptyScrollView extends StatelessWidget {
  const WorkerEmptyScrollView({
    super.key,
    required this.children,
    this.emptyState,
    this.padding = EdgeInsets.zero,
    this.controller,
    this.physics,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
  });

  final List<Widget> children;
  final Widget? emptyState;
  final EdgeInsets padding;
  final ScrollController? controller;
  final ScrollPhysics? physics;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;

  @override
  Widget build(BuildContext context) {
    final empty = emptyState;
    if (empty == null) {
      return ListView(
        controller: controller,
        physics: physics,
        padding: padding,
        keyboardDismissBehavior: keyboardDismissBehavior,
        children: children,
      );
    }
    return CustomScrollView(
      controller: controller,
      physics: physics,
      keyboardDismissBehavior: keyboardDismissBehavior,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            padding.left,
            padding.top,
            padding.right,
            0,
          ),
          sliver: SliverList.list(children: children),
        ),
        WorkerEmptySliver(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              padding.left,
              0,
              padding.right,
              padding.bottom,
            ),
            child: Center(child: empty),
          ),
        ),
      ],
    );
  }
}

/// Uses the real laid-out content height, including wrapped large text.
class WorkerEmptySliver extends StatelessWidget {
  const WorkerEmptySliver({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) => SliverToBoxAdapter(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight:
              (constraints.viewportMainAxisExtent -
                      constraints.precedingScrollExtent)
                  .clamp(0, double.infinity),
        ),
        child: Center(child: child),
      ),
    ),
  );
}
