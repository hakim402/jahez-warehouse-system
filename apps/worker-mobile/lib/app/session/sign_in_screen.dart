import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/language_selector.dart';
import '../worker_config.dart';
import '../worker_theme.dart';
import 'session_controller.dart';
import 'session_screen.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.session,
    required this.locale,
    required this.onLocaleChanged,
  });

  final SessionController session;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _hidePassword = true;

  Future<void> _submit() async {
    if (widget.session.phase != SessionPhase.signedOut ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final password = _password.text;
    _password.clear();
    await widget.session.signIn(_phone.text, password);
  }

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Column(
          children: [
            ColoredBox(
              color: JahezColors.deep,
              child: SizedBox(
                height: MediaQuery.paddingOf(context).top,
                width: double.infinity,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SignInHero(strings: WorkerStrings.of(context)),
                    SafeArea(
                      top: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 448),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                            child: _buildForm(context),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final signingIn = widget.session.phase == SessionPhase.signingIn;
    final issue = sessionIssueText(strings, widget.session.issue);
    final warehouse =
        widget.session.config.warehouseId == WorkerConfig.yiwuWarehouseId
        ? strings.shortWarehouseLabel
        : strings.warehouse;

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warehouse_outlined,
                color: JahezColors.deep,
                size: 20,
              ),
              const SizedBox(width: 8),
              Flexible(child: Text(warehouse, style: textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _phone,
            enabled: !signingIn,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: strings.phoneNumber,
              hintText: strings.phoneHint,
              prefixIcon: const Icon(Icons.phone_iphone),
              prefixIconColor: JahezColors.deep,
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? strings.phoneRequired
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _password,
            enabled: !signingIn,
            obscureText: _hidePassword,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: strings.password,
              hintText: strings.passwordHint,
              prefixIcon: const Icon(Icons.lock_outline),
              prefixIconColor: JahezColors.deep,
              suffixIcon: IconButton(
                tooltip: _hidePassword
                    ? strings.showPassword
                    : strings.hidePassword,
                onPressed: signingIn
                    ? null
                    : () => setState(() => _hidePassword = !_hidePassword),
                icon: Icon(
                  _hidePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
            validator: (value) => value == null || value.isEmpty
                ? strings.passwordRequired
                : null,
          ),
          if (issue != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                issue,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _SignInButton(
            label: strings.signIn,
            signingIn: signingIn,
            onPressed: _submit,
          ),
          const SizedBox(height: 40),
          Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  strings.language,
                  style: textTheme.labelMedium?.copyWith(
                    color: JahezColors.muted,
                  ),
                ),
              ),
              const Expanded(child: Divider()),
            ],
          ),
          const SizedBox(height: 10),
          LanguageSelector.flags(
            locale: widget.locale,
            onChanged: widget.onLocaleChanged,
          ),
          const SizedBox(height: 18),
          Text(
            strings.sharedDeviceHelp,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: JahezColors.muted),
          ),
        ],
      ),
    );
  }
}

class _SignInHero extends StatelessWidget {
  const _SignInHero({required this.strings});

  final WorkerStrings strings;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return CustomPaint(
      painter: const _SignInHeaderPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 36, 24, 60),
        child: Column(
          children: [
            Image.asset(
              'assets/brand/jahez-master-white.png',
              height: 64,
              fit: BoxFit.contain,
              semanticLabel: strings.appName,
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                strings.signInWelcome,
                textAlign: TextAlign.center,
                style: textTheme.headlineMedium?.copyWith(color: Colors.white),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              strings.signInToContinue,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignInHeaderPainter extends CustomPainter {
  const _SignInHeaderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final edge = Path()
      ..lineTo(0, height - 14)
      ..cubicTo(
        width * .22,
        height - 47,
        width * .6,
        height + 16,
        width,
        height - 20,
      )
      ..lineTo(width, 0)
      ..close();
    canvas.save();
    canvas.clipPath(edge);
    const gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [JahezColors.deep, JahezColors.brand],
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = gradient.createShader(Offset.zero & size),
    );
    final wave = Path()
      ..moveTo(0, height * .66)
      ..cubicTo(
        width * .32,
        height * .37,
        width * .55,
        height * 1.08,
        width,
        height * .52,
      )
      ..lineTo(width, height)
      ..lineTo(0, height)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = JahezColors.deep.withValues(alpha: .28),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignInHeaderPainter oldDelegate) => false;
}

class _SignInButton extends StatelessWidget {
  const _SignInButton({
    required this.label,
    required this.signingIn,
    required this.onPressed,
  });

  final String label;
  final bool signingIn;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const gradient = LinearGradient(
      colors: [JahezColors.brand, JahezColors.deep],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: signingIn ? null : gradient,
        borderRadius: BorderRadius.circular(10),
      ),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: JahezColors.lavender,
        ),
        onPressed: signingIn ? null : onPressed,
        child: signingIn
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(label),
      ),
    );
  }
}
