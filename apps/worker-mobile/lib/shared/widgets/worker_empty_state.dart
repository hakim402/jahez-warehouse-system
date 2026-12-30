import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';

/// Page-specific artwork for the shared, successfully loaded empty state.
enum WorkerEmptyIllustration {
  inbox('inbox-caught-up.png', scale: 1.3),
  receiving('activity-received.png'),
  stock('stock-items.png'),
  stockAge('activity-history.png'),
  activity('activity-adjusted.png'),
  dispatch('dispatch-truck-transparent.png'),
  sync('status-success.png'),
  customers('dispatch-customer.png'),
  catalog('queue-cartons-icon.png');

  const WorkerEmptyIllustration(this.file, {this.scale = 1});
  final String file;
  final double scale;
  String get asset => 'assets/brand/$file';
}

class WorkerEmptyState extends StatefulWidget {
  const WorkerEmptyState({
    super.key,
    required this.title,
    required this.illustration,
    this.message,
    this.actionLabel,
    this.onAction,
    this.completed = false,
  });

  final String title;
  final String? message;
  final WorkerEmptyIllustration illustration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool completed;

  @override
  State<WorkerEmptyState> createState() => _WorkerEmptyStateState();
}

class _WorkerEmptyStateState extends State<WorkerEmptyState>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
      _motion.value = 0;
    } else {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      alignment: Alignment.center,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                height: 124,
                width: 200,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 124,
                      height: 124,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [JahezColors.lavender, Color(0x00F4F1FF)],
                        ),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: _motion,
                      builder: (context, child) => Transform.translate(
                        offset: Offset(
                          0,
                          -4 * math.sin(_motion.value * math.pi * 2),
                        ),
                        child: child,
                      ),
                      child: Transform.scale(
                        scale: widget.illustration.scale,
                        child: Image.asset(
                          widget.illustration.asset,
                          width: 156,
                          height:
                              widget.illustration ==
                                  WorkerEmptyIllustration.inbox
                              ? 128
                              : 108,
                          cacheWidth: 468,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    if (widget.completed)
                      PositionedDirectional(
                        end: 30,
                        top: 16,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 650),
                          curve: Curves.easeOutBack,
                          builder: (context, value, child) =>
                              Transform.scale(scale: value, child: child),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE6F5ED),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFFAF9FD),
                                width: 3,
                              ),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              color: Color(0xFF176048),
                              size: 14,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(
                widget.title,
                textAlign: TextAlign.center,
                style: text.titleLarge?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (widget.message != null) ...[
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 270),
                child: Text(
                  widget.message!,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: JahezColors.muted,
                    height: 1.5,
                  ),
                ),
              ),
            ],
            if (widget.onAction != null && widget.actionLabel != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: 220,
                child: OutlinedButton(
                  onPressed: widget.onAction,
                  child: Text(widget.actionLabel!, textAlign: TextAlign.center),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
