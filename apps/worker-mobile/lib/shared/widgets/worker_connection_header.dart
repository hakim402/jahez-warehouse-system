import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';

class WorkerConnectionHeader extends StatelessWidget {
  const WorkerConnectionHeader({super.key, required this.connected});

  static const horizontalInset = 12.0;

  final bool? connected;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final (label, color) = switch (connected) {
      true => (strings.homeOnline, const Color(0xff00875a)),
      false => (strings.homeSyncUnavailable, const Color(0xffa35d00)),
      null => (strings.homeCheckingConnection, JahezColors.muted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: horizontalInset),
      child: Row(
        spacing: 12,
        children: [
          Image.asset(
            'assets/brand/jahez-icon-brand.png',
            width: 60,
            height: 47,
            excludeFromSemantics: true,
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .09),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Icon(Icons.circle, size: 10, color: color),
                      Flexible(
                        child: Text(
                          label,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
