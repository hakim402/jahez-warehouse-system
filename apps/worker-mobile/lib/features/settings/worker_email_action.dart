import 'package:flutter/material.dart';

import '../../api/worker_api.dart';
import '../../app/session/session_controller.dart';
import '../../l10n/generated/worker_strings.dart';

class WorkerEmailAction extends StatelessWidget {
  const WorkerEmailAction({super.key, required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      icon: const Icon(Icons.mail_outline),
      label: Text(WorkerStrings.of(context).signInEmail),
      onPressed: () {
        final scope = session.receivingScope;
        if (scope == null) return;
        showDialog<void>(
          context: context,
          builder: (_) => _EmailDialog(session, scope),
        );
      },
    );
  }
}

class _EmailDialog extends StatefulWidget {
  const _EmailDialog(this.session, this.scope);

  final SessionController session;
  final String scope;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  WorkerEmailStatus? _status;
  bool _loading = false;
  bool _failure = false;
  bool _editing = false;
  int? _errorStatus;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run([Future<void> Function()? action]) async {
    if (_loading || widget.session.receivingScope != widget.scope) return;
    setState(() {
      _loading = true;
      _failure = false;
      _errorStatus = null;
    });
    try {
      if (action != null) await action();
      final status = await widget.session.getSignInEmail(widget.scope);
      if (!mounted) return;
      setState(() {
        _status = status;
        _email.text =
            status.pending ?? status.suggested ?? status.verified ?? '';
        _editing = false;
      });
      _code.clear();
    } catch (error) {
      if (mounted) {
        setState(() {
          _failure = true;
          _errorStatus = error is ApiFailure ? error.status : null;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        if (widget.session.receivingScope != widget.scope) {
          return AlertDialog(
            title: Text(strings.sessionEnded),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.cancel),
              ),
            ],
          );
        }
        final status = _status;
        final pending = status?.pending;
        final confirming = pending != null && !_editing;
        final available = status?.available ?? false;
        final canSubmit = confirming || available;
        final error = switch (_errorStatus) {
          409 => strings.signInEmailConflict,
          429 => strings.signInEmailCooldown,
          503 => strings.signInEmailUnavailable,
          400 when confirming => strings.signInEmailInvalidCode,
          _ => strings.signInEmailFailed,
        };
        return AlertDialog(
          title: Text(strings.signInEmail),
          scrollable: true,
          content: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading) const LinearProgressIndicator(),
                if (status?.verified case final verified?) ...[
                  Text(strings.signInEmailVerified),
                  SelectableText(verified, textDirection: TextDirection.ltr),
                  const SizedBox(height: 12),
                ],
                if (confirming) ...[
                  Text(strings.signInEmailSent),
                  SelectableText(pending, textDirection: TextDirection.ltr),
                  TextFormField(
                    controller: _code,
                    enabled: !_loading,
                    textDirection: TextDirection.ltr,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: strings.signInEmailCode,
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? strings.signInEmailInvalidCode
                        : null,
                  ),
                  if (available)
                    TextButton(
                      onPressed: _loading
                          ? null
                          : () => setState(() {
                              _editing = true;
                              _failure = false;
                            }),
                      child: Text(strings.signInEmailNewCode),
                    ),
                ] else if (available) ...[
                  TextFormField(
                    controller: _email,
                    enabled: !_loading,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(labelText: strings.signInEmail),
                    validator: (value) => (value ?? '').contains('@')
                        ? null
                        : strings.signInEmailInvalid,
                  ),
                  TextFormField(
                    controller: _password,
                    enabled: !_loading,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: strings.signInEmailCurrentPassword,
                    ),
                    validator: (value) =>
                        (value ?? '').isEmpty ? strings.passwordRequired : null,
                  ),
                ] else if (status != null)
                  Text(strings.signInEmailUnavailable),
                if (_failure)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
            if (status == null && _failure)
              TextButton(
                onPressed: _loading ? null : _run,
                child: Text(strings.retry),
              ),
            if (canSubmit)
              FilledButton(
                onPressed: _loading
                    ? null
                    : () {
                        if (!_form.currentState!.validate()) return;
                        if (confirming) {
                          final code = _code.text.trim();
                          _run(
                            () => widget.session.confirmSignInEmail(
                              widget.scope,
                              code,
                            ),
                          );
                        } else {
                          final email = _email.text.trim();
                          final password = _password.text;
                          _password.clear();
                          _run(
                            () => widget.session.requestSignInEmail(
                              widget.scope,
                              email,
                              password,
                            ),
                          );
                        }
                      },
                child: Text(
                  confirming
                      ? strings.signInEmailVerify
                      : strings.signInEmailSendCode,
                ),
              ),
          ],
        );
      },
    );
  }
}
