import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';

class DeliveryNoteCard extends StatelessWidget {
  const DeliveryNoteCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    return Material(
      color: JahezColors.lavender,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: JahezColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.homeDeliveryWithoutOrder,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.homeDeliveryNoteHelp,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              strings.homeCaptureDeliveryNote,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: JahezColors.deep,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Icon(
                            Icons.chevron_right,
                            color: JahezColors.deep,
                            size: 19,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const _NoteScanner(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoteScanner extends StatelessWidget {
  const _NoteScanner();

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const document = Icon(
      Icons.document_scanner_outlined,
      color: JahezColors.deep,
      size: 65,
    );
    const scanLine = DecoratedBox(
      decoration: BoxDecoration(
        color: JahezColors.brand,
        borderRadius: BorderRadius.all(Radius.circular(2)),
        boxShadow: [BoxShadow(color: JahezColors.brand, blurRadius: 5)],
      ),
      child: SizedBox(width: 57, height: 2),
    );

    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 68,
        child: Stack(
          alignment: Alignment.center,
          children: [
            document,
            if (reduceMotion)
              scanLine
            else
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeInOut,
                child: scanLine,
                builder: (context, progress, line) => Transform.translate(
                  offset: Offset(0, 42 * progress - 21),
                  child: Opacity(
                    opacity: ((1 - progress) * 4).clamp(0.0, 1.0),
                    child: line,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
