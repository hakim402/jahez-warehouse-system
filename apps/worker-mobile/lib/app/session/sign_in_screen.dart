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
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                children: [_buildForm(context)],
              ),
            ),
          ),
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

    final labelStyle = textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    const fieldStyle = InputDecoration(
      filled: true,
      fillColor: Color(0xfff7f7f9),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SignInHero(warehouse: warehouse, appName: strings.appName),
          const SizedBox(height: 22),
          Semantics(
            header: true,
            child: Text(
              strings.signIn,
              style: textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(strings.phoneNumber, style: labelStyle),
          const SizedBox(height: 6),
          TextFormField(
            controller: _phone,
            enabled: !signingIn,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: fieldStyle.copyWith(hintText: strings.phoneHint),
            validator: (value) => value == null || value.trim().isEmpty
                ? strings.phoneRequired
                : null,
          ),
          const SizedBox(height: 14),
          Text(strings.password, style: labelStyle),
          const SizedBox(height: 6),
          TextFormField(
            controller: _password,
            enabled: !signingIn,
            obscureText: _hidePassword,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: fieldStyle.copyWith(
              hintText: strings.passwordHint,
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
          const SizedBox(height: 28),
          FilledButton(
            onPressed: signingIn ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xff5122bd),
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: signingIn
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(strings.signIn, style: const TextStyle(fontSize: 21)),
          ),
          const SizedBox(height: 28),
          LanguageSelector.segmented(
            locale: widget.locale,
            onChanged: widget.onLocaleChanged,
          ),
          const SizedBox(height: 26),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.laptop_mac_outlined,
                size: 18,
                color: JahezColors.muted,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  strings.sharedDeviceHelp,
                  style: textTheme.bodySmall?.copyWith(
                    color: JahezColors.muted,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SignInHero extends StatelessWidget {
  const _SignInHero({required this.warehouse, required this.appName});

  final String warehouse;
  final String appName;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xfff1ecfe),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 2.4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Image.asset(
                        'assets/brand/jahez-master-brand.png',
                        semanticLabel: appName,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Image.asset(
                      'assets/brand/sign-in-cartons.png',
                      excludeFromSemantics: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xffdbd0f6)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 22,
                  color: JahezColors.deep,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    warehouse,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: const Color(0xff392271),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
