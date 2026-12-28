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
      color: const Color(0xfffff0eb),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              switch (Localizations.localeOf(
                                context,
                              ).languageCode) {
                                'ar' => 'اختر نوع التسليم',
                                'zh' => '选择交货类型',
                                _ => 'Choose delivery type',
                              },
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
    final document = Image.asset(
      'assets/brand/home-delivery-note.png',
      fit: BoxFit.contain,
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
        dimension: 85,
        child: Stack(
          alignment: Alignment.center,
          children: [
            document,
            if (!reduceMotion)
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
