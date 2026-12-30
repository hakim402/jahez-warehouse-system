import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';

/// The inbox has finished loading successfully, with no matching requests.
class OfficeInboxEmpty extends StatefulWidget {
  const OfficeInboxEmpty({
    super.key,
    required this.newOnly,
    required this.onShowAll,
  });

  final bool newOnly;
  final VoidCallback onShowAll;

  @override
  State<OfficeInboxEmpty> createState() => _OfficeInboxEmptyState();
}

class _OfficeInboxEmptyState extends State<OfficeInboxEmpty>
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
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 26),
      child: Column(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              height: 205,
              width: 270,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 180,
                    height: 180,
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
                        -7 * math.sin(_motion.value * math.pi * 2),
                      ),
                      child: child,
                    ),
                    child: Transform.scale(
                      scale: 1.55,
                      child: Image.asset(
                        'assets/brand/inbox-caught-up.png',
                        width: 230,
                        height: 190,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    end: 42,
                    top: 24,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 650),
                      curve: Curves.easeOutBack,
                      builder: (context, value, child) =>
                          Transform.scale(scale: value, child: child),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE6F5ED),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFFFAF9FD),
                            width: 4,
                          ),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          color: Color(0xFF176048),
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.newOnly ? s.workflowInboxCaughtUp : s.officeNoRequests,
            textAlign: TextAlign.center,
            style: text.titleLarge?.copyWith(
              fontSize: 23,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 270),
            child: Text(
              widget.newOnly ? s.workflowInboxUnreadHelp : s.workflowInboxHelp,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(
                color: JahezColors.muted,
                height: 1.6,
              ),
            ),
          ),
          if (widget.newOnly) ...[
            const SizedBox(height: 22),
            SizedBox(
              width: 270,
              child: OutlinedButton(
                onPressed: widget.onShowAll,
                child: Text(s.workflowInboxShowAll),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
