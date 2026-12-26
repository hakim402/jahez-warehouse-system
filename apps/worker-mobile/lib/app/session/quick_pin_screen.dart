import 'package:flutter/material.dart';

import '../../l10n/generated/worker_strings.dart';
import '../worker_theme.dart';
import 'session_controller.dart';
import 'sign_in_screen.dart';

enum _PinAction { lock, change, disable }

class QuickPinSettings extends StatelessWidget {
  const QuickPinSettings({super.key, required this.session});

  final SessionController session;

  Future<void> _open(BuildContext context) async {
    var action = _PinAction.change;
    if (session.hasQuickPin) {
      final strings = WorkerStrings.of(context);
      final selected = await _pinSheet<_PinAction>(context, (context) {
        return _SheetContent(
          title: strings.quickPinEnabled,
          message: strings.quickPinDescription,
          children: [
            FilledButton(
              onPressed: () => Navigator.pop(context, _PinAction.lock),
              child: Text(strings.quickPinLockNow),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, _PinAction.change),
              child: Text(strings.quickPinChange),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, _PinAction.disable),
              child: Text(strings.quickPinDisable),
            ),
          ],
        );
      });
      if (!context.mounted || selected == null) return;
      action = selected;
      if (action == _PinAction.lock) {
        session.lockQuickPin();
        return;
      }
    }
    final confirmed = await _pinSheet<bool>(
      context,
      (_) => _PasswordSheet(
        session: session,
        disable: action == _PinAction.disable,
      ),
    );
    if (!context.mounted || confirmed != true || action == _PinAction.disable) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => QuickPinScreen(session: session)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: JahezColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListTile(
        onTap: () => _open(context),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        leading: const _PinIcon(size: 46),
        title: Text(
          strings.quickPinName,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Text(strings.quickPinDescription),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              session.hasQuickPin ? strings.quickPinOn : strings.quickPinOff,
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
  }
}

Future<T?> _pinSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: builder,
    );

class _SheetContent extends StatelessWidget {
  const _SheetContent({
    required this.title,
    required this.message,
    required this.children,
  });

  final String title;
  final String message;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                children: [
                  const _PinIcon(icon: Icons.verified_user_outlined),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(title, style: theme.titleLarge),
                        Text(
                          message,
                          style: theme.bodyMedium?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet({required this.session, required this.disable});

  final SessionController session;
  final bool disable;

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _hidden = true;
  bool _busy = false;
  bool _failed = false;

  Future<void> _verify() async {
    if (_busy ||
        _password.text.isEmpty ||
        (widget.session.needsPinIdentifier &&
            _identifier.text.trim().isEmpty)) {
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
    });
    final verified = await widget.session.verifyQuickPinPassword(
      _identifier.text,
      _password.text,
    );
    if (!mounted) return;
    final saved =
        verified &&
        (!widget.disable || await widget.session.updateQuickPin(null));
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return _SheetContent(
      title: strings.quickPinVerify,
      message: widget.disable
          ? strings.quickPinDisableHelp
          : strings.quickPinVerifyHelp,
      children: [
        if (widget.session.needsPinIdentifier)
          TextField(
            controller: _identifier,
            enabled: !_busy,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: strings.signInIdentifier),
          ),
        TextField(
          controller: _password,
          enabled: !_busy,
          obscureText: _hidden,
          onSubmitted: (_) => _verify(),
          decoration: InputDecoration(
            labelText: strings.password,
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              tooltip: _hidden ? strings.showPassword : strings.hidePassword,
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        if (_failed)
          Semantics(
            liveRegion: true,
            child: Text(
              strings.quickPinVerifyFailed,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        FilledButton(
          onPressed: _busy ? null : _verify,
          child: Text(strings.quickPinContinue),
        ),
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
      ],
    );
  }
}

class QuickPinScreen extends StatefulWidget {
  const QuickPinScreen({super.key, required this.session, this.onUsePassword});

  final SessionController session;
  final VoidCallback? onUsePassword;

  @override
  State<QuickPinScreen> createState() => _QuickPinScreenState();
}

class _QuickPinScreenState extends State<QuickPinScreen> {
  String _digits = '';
  String? _firstPin;
  String? _error;
  bool _busy = false;

  bool get _unlocking => widget.onUsePassword != null;

  Future<void> _enter(String digit) async {
    if (_busy || _digits.length == 6) return;
    setState(() {
      _digits += digit;
      _error = null;
    });
    if (_digits.length != 6) return;
    final strings = WorkerStrings.of(context);
    if (!_unlocking && _firstPin == null) {
      setState(() {
        _firstPin = _digits;
        _digits = '';
      });
      return;
    }
    if (!_unlocking && _firstPin != _digits) {
      setState(() {
        _digits = '';
        _error = strings.quickPinMismatch;
      });
      return;
    }

    setState(() => _busy = true);
    final pin = _digits;
    if (_unlocking) {
      final result = await widget.session.unlockQuickPin(pin);
      if (!mounted) return;
      _error = switch (result) {
        PinUnlockResult.incorrect => strings.quickPinIncorrect(
          widget.session.pinAttemptsRemaining,
        ),
        PinUnlockResult.unavailable => strings.quickPinUnavailable,
        PinUnlockResult.passwordRequired || PinUnlockResult.unlocked => null,
      };
    } else {
      final saved = await widget.session.updateQuickPin(pin);
      if (!mounted) return;
      if (saved) {
        Navigator.pop(context);
        return;
      }
      _error = strings.quickPinUnavailable;
    }
    setState(() {
      _busy = false;
      _digits = '';
    });
  }

  void _back() {
    if (_busy) return;
    if (_firstPin == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _firstPin = null;
        _digits = '';
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context).textTheme;
    final lockedOut = _unlocking && widget.session.pinAttemptsRemaining == 0;
    final title = _unlocking
        ? strings.quickPinEnter
        : _firstPin == null
        ? strings.quickPinCreate
        : strings.quickPinConfirm;
    final message = _unlocking
        ? strings.quickPinUnlockHelp
        : _firstPin == null
        ? strings.quickPinCreateHelp
        : strings.quickPinConfirmHelp;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _unlocking
          ? null
          : AppBar(
              leading: BackButton(onPressed: _busy ? null : _back),
              automaticallyImplyLeading: false,
              actions: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 20),
                  child: Text(strings.quickPinStep(_firstPin == null ? 1 : 2)),
                ),
              ],
            ),
      body: Stack(
        children: [
          if (_unlocking) const WorkerAuthRelief(),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                  children: [
                    if (_unlocking) ...[
                      WorkerSignInBrand(appName: strings.appName),
                      const SizedBox(height: 62),
                    ] else
                      const SizedBox(height: 16),
                    const Center(child: _PinIcon(size: 66)),
                    const SizedBox(height: 16),
                    Text(
                      lockedOut ? strings.quickPinLocked : title,
                      textAlign: TextAlign.center,
                      style: theme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      lockedOut ? strings.quickPinLockedHelp : message,
                      textAlign: TextAlign.center,
                      style: theme.bodyMedium?.copyWith(
                        color: JahezColors.muted,
                      ),
                    ),
                    if (!lockedOut) ...[
                      const SizedBox(height: 22),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(
                            6,
                            (index) => Flexible(
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                width: 41,
                                height: 46,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: JahezColors.lavender.withValues(
                                    alpha: .45,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: index == _digits.length
                                        ? JahezColors.deep
                                        : JahezColors.border,
                                  ),
                                ),
                                child: index < _digits.length
                                    ? const Icon(
                                        Icons.circle,
                                        size: 10,
                                        color: JahezColors.deep,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: _error == null ? 24 : null,
                        child: _busy
                            ? const Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : Semantics(
                                liveRegion: true,
                                child: Text(
                                  _error ?? '',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 306),
                          child: _PinPad(
                            onDigit: _busy ? null : _enter,
                            onClear: _busy
                                ? null
                                : () => setState(() => _digits = ''),
                            onDelete: _busy || _digits.isEmpty
                                ? null
                                : () => setState(() {
                                    _digits = _digits.substring(
                                      0,
                                      _digits.length - 1,
                                    );
                                  }),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : widget.onUsePassword ??
                                () => Navigator.pop(context),
                      child: Text(
                        _unlocking
                            ? strings.quickPinUsePassword
                            : strings.cancel,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinPad extends StatelessWidget {
  const _PinPad({
    required this.onDigit,
    required this.onClear,
    required this.onDelete,
  });

  final ValueChanged<String>? onDigit;
  final VoidCallback? onClear;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final keys = List.generate(12, (index) {
      if (index == 9) {
        return TextButton(
          onPressed: onClear,
          child: Text(strings.quickPinClear),
        );
      }
      if (index == 11) {
        return IconButton(
          tooltip: strings.quickPinDeleteDigit,
          onPressed: onDelete,
          icon: const Icon(Icons.backspace_outlined, size: 20),
        );
      }
      final digit = index == 10 ? '0' : '${index + 1}';
      return TextButton(
        style: TextButton.styleFrom(
          backgroundColor: JahezColors.lavender,
          foregroundColor: JahezColors.ink,
          textStyle: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        onPressed: onDigit == null ? null : () => onDigit!(digit),
        child: Text(digit),
      );
    });
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        spacing: 9,
        children: [
          for (var row = 0; row < 4; row++)
            Row(
              spacing: 9,
              children: [
                for (var column = 0; column < 3; column++)
                  Expanded(
                    child: SizedBox(height: 51, child: keys[row * 3 + column]),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PinIcon extends StatelessWidget {
  const _PinIcon({this.size = 56, this.icon = Icons.lock_outline_rounded});
  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: JahezColors.lavender,
      borderRadius: BorderRadius.circular(size / 4),
    ),
    child: Icon(icon, size: size * .44, color: JahezColors.deep),
  );
}
