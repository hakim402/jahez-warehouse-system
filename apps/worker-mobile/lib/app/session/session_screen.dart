import 'package:flutter/material.dart';

import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_status_view.dart';
import '../worker_theme.dart';
import 'session_controller.dart';

String? sessionIssueText(WorkerStrings strings, SessionIssue? issue) =>
    switch (issue) {
      SessionIssue.configuration => strings.configurationError,
      SessionIssue.credentials => strings.invalidCredentials,
      SessionIssue.company => strings.companyRequired,
      SessionIssue.worker => strings.workerRequired,
      SessionIssue.warehouse => strings.warehouseDenied,
      SessionIssue.unavailable => strings.serviceUnavailable,
      SessionIssue.unexpected => strings.unexpectedResponse,
      SessionIssue.storage => strings.storageError,
      SessionIssue.privateData => strings.draftStorageError,
      SessionIssue.serverSignOut => strings.signOutLocalOnly,
      null => null,
    };

class SessionFrame extends StatelessWidget {
  const SessionFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [JahezColors.lavender, Colors.white, JahezColors.lavender],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 48)
                        .clamp(0, double.infinity)
                        .toDouble(),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key, required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final issue = sessionIssueText(strings, session.issue);
    final expired = session.phase == SessionPhase.expired;
    final blocked =
        session.phase == SessionPhase.blocked ||
        session.phase == SessionPhase.storageBlocked;
    final loading = !expired && !blocked;
    if (expired || (blocked && session.issue == SessionIssue.storage)) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: WorkerStatusView(
              illustration: expired
                  ? 'assets/brand/session-recovery.png'
                  : 'assets/brand/status-error.png',
              badge: expired ? strings.sessionEndedBadge : null,
              title: expired ? strings.signInAgain : strings.storageAccessTitle,
              message: expired
                  ? strings.sessionEnded
                  : strings.storageAccessMessage,
              helper: expired ? null : strings.statusRetryHint,
              infoIcon: expired ? Icons.schedule : Icons.info_outline,
              infoTitle: expired
                  ? strings.sharedDeviceProtection
                  : strings.statusHelpTitle,
              infoMessage: expired
                  ? (session.idleLimit == SessionController.sessionLifetime
                        ? strings.sessionWeeklyProtection
                        : strings.sessionIdleProtection(
                            session.idleLimit.inMinutes,
                          ))
                  : strings.statusHelpMessage,
              action: expired
                  ? FilledButton.icon(
                      onPressed: session.dismissExpired,
                      icon: const Icon(Icons.arrow_back),
                      label: Text(strings.goToSignIn),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: session.retry,
                          icon: const Icon(Icons.refresh),
                          label: Text(strings.retry),
                        ),
                        if (session.phase == SessionPhase.blocked) ...[
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: session.signOut,
                            child: Text(strings.switchWorker),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      );
    }
    return SessionFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: JahezColors.border,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: loading
                    ? const SizedBox(
                        width: 32,
                        height: 32,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : Icon(
                        Icons.info_outline,
                        size: 36,
                        color: JahezColors.deep,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (loading)
            Text(
              strings.checkingSession,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          if (issue != null) ...[
            const SizedBox(height: 8),
            Text(issue, textAlign: TextAlign.center),
          ],
          if (blocked) ...[
            const SizedBox(height: 24),
            FilledButton(onPressed: session.retry, child: Text(strings.retry)),
          ],
          if (session.phase == SessionPhase.blocked) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: session.signOut,
              child: Text(strings.switchWorker),
            ),
          ],
        ],
      ),
    );
  }
}
