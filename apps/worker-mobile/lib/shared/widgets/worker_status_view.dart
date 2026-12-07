import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';

class WorkerStatusView extends StatelessWidget {
  const WorkerStatusView({
    super.key,
    required this.illustration,
    required this.title,
    required this.message,
    required this.infoIcon,
    required this.infoTitle,
    required this.infoMessage,
    required this.action,
    this.badge,
    this.helper,
    this.reference,
    this.feedback,
  });

  final String illustration;
  final String title;
  final String message;
  final IconData infoIcon;
  final String infoTitle;
  final String infoMessage;
  final Widget action;
  final String? badge;
  final String? helper;
  final String? reference;
  final Widget? feedback;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: LayoutBuilder(
          builder: (context, constraints) => CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              illustration,
                              height: (constraints.maxHeight * .34).clamp(
                                140,
                                260,
                              ),
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(height: 16),
                            if (badge case final badge?) ...[
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: JahezColors.lavender,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    badge,
                                    textAlign: TextAlign.center,
                                    style: text.labelLarge?.copyWith(
                                      color: JahezColors.deep,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            Semantics(
                              header: true,
                              liveRegion: true,
                              child: Text(
                                title,
                                textAlign: TextAlign.center,
                                style: text.headlineLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              message,
                              textAlign: TextAlign.center,
                              style: text.bodyLarge?.copyWith(
                                color: JahezColors.muted,
                              ),
                            ),
                            if (helper case final helper?) ...[
                              const SizedBox(height: 12),
                              Text(
                                helper,
                                textAlign: TextAlign.center,
                                style: text.bodyMedium?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: JahezColors.lavender,
                        border: Border.all(color: JahezColors.border),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          children: [
                            Icon(infoIcon, color: JahezColors.deep, size: 28),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(infoTitle, style: text.titleSmall),
                                  const SizedBox(height: 4),
                                  Text(
                                    infoMessage,
                                    style: text.bodyMedium?.copyWith(
                                      color: JahezColors.muted,
                                    ),
                                  ),
                                  if (reference case final reference?) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      reference,
                                      style: text.labelMedium?.copyWith(
                                        color: JahezColors.deep,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (feedback case final feedback?) ...[
                      const SizedBox(height: 12),
                      feedback,
                    ],
                    const SizedBox(height: 20),
                    action,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
