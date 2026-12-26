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
    if (!expired && !blocked) {
      return _WorkerLoadingScreen(
        signingOut: session.phase == SessionPhase.signingOut,
      );
    }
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
                child: const Icon(
                  Icons.info_outline,
                  size: 36,
                  color: JahezColors.deep,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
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

class _WorkerLoadingScreen extends StatelessWidget {
  const _WorkerLoadingScreen({required this.signingOut});

  final bool signingOut;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    const alignment = Alignment(0, -.08);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: alignment,
              child: IgnorePointer(
                child: Transform.scale(
                  scaleX: 1.8,
                  child: const SizedBox.square(
                    dimension: 216,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: .5,
                          colors: [
                            Color(0xfff4efff),
                            Color(0xfffaf8ff),
                            Color(0x00ffffff),
                          ],
                          stops: [0, .48, 1],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Align(
                    alignment: alignment,
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            signingOut
                                ? strings.signOut
                                : strings.checkingSession,
                            style: text.headlineMedium?.copyWith(fontSize: 27),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          const _SessionLoadingBar(),
                          if (!signingOut) ...[
                            const SizedBox(height: 13),
                            Text(
                              strings.preparingWorkerSession,
                              style: text.bodyMedium?.copyWith(
                                color: JahezColors.muted,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionLoadingBar extends StatefulWidget {
  const _SessionLoadingBar();

  @override
  State<_SessionLoadingBar> createState() => _SessionLoadingBarState();
}

class _SessionLoadingBarState extends State<_SessionLoadingBar>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1650),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = .5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(8));
    return ExcludeSemantics(
      child: SizedBox(
        key: const ValueKey('session-loading-bar'),
        width: 150,
        height: 5,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: JahezColors.border,
            borderRadius: radius,
          ),
          child: AnimatedBuilder(
            animation: _controller,
            child: const FractionallySizedBox(
              widthFactor: .35,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    colors: [JahezColors.brand, JahezColors.deep],
                  ),
                ),
              ),
            ),
            builder: (context, child) => Align(
              alignment: AlignmentDirectional(
                Curves.easeInOut.transform(_controller.value) * 2 - 1,
                0,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
