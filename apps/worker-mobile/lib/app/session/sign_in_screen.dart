import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/language_selector.dart';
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

class _SignInScreenState extends State<SignInScreen>
    with SingleTickerProviderStateMixin {
  final _form = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final _fade = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeOutCubic,
  );
  late final _slide = Tween<Offset>(
    begin: const Offset(0, 0.018),
    end: Offset.zero,
  ).animate(_fade);
  bool _entered = false;
  bool _hidePassword = true;
  bool _showValidation = false;
  bool _saveCredentials = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else if (!_entered) {
      _entrance.forward();
    }
    _entered = true;
  }

  Future<void> _submit() async {
    if (widget.session.phase != SessionPhase.signedOut) return;
    final valid = _form.currentState!.validate();
    setState(() => _showValidation = !valid);
    if (!valid) return;
    FocusScope.of(context).unfocus();
    final password = _password.text;
    final saveCredentials = _saveCredentials;
    if (!saveCredentials) _password.clear();
    var authenticated = false;
    await widget.session.signIn(
      _identifier.text,
      password,
      onAuthenticated: () {
        authenticated = true;
        TextInput.finishAutofillContext(shouldSave: saveCredentials);
        if (mounted) _password.clear();
      },
    );
    if (!authenticated) TextInput.finishAutofillContext(shouldSave: false);
    if (mounted) _password.clear();
  }

  @override
  void dispose() {
    _fade.dispose();
    _entrance.dispose();
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const WorkerAuthRelief(),
                SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
                      child: FadeTransition(
                        opacity: _fade,
                        child: SlideTransition(
                          position: _slide,
                          child: _buildForm(context, constraints.maxHeight),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, double height) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final signingIn = widget.session.phase == SessionPhase.signingIn;
    final issue = sessionIssueText(strings, widget.session.issue);
    final labelStyle = textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    const outline = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
      borderSide: BorderSide(color: JahezColors.border),
    );
    const fieldStyle = InputDecoration(
      filled: true,
      fillColor: Color(0xfffaf9fd),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: outline,
      enabledBorder: outline,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: JahezColors.deep, width: 1.5),
      ),
      prefixIconColor: JahezColors.muted,
      suffixIconColor: JahezColors.muted,
      hintStyle: TextStyle(color: JahezColors.muted, fontSize: 15),
      errorMaxLines: 3,
    );
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: _form,
        autovalidateMode: _showValidation
            ? AutovalidateMode.always
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkerSignInBrand(appName: strings.appName),
            SizedBox(height: (height - 700).clamp(20.0, 110.0) + 10),
            Semantics(
              header: true,
              child: Text(
                strings.signInWelcome,
                style: textTheme.headlineLarge?.copyWith(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.7,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.signInToContinue,
              style: textTheme.bodyLarge?.copyWith(
                color: JahezColors.muted,
                fontSize: 15,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            ExcludeSemantics(
              child: Text(strings.signInIdentifier, style: labelStyle),
            ),
            const SizedBox(height: 8),
            Semantics(
              label: strings.signInIdentifier,
              child: TextFormField(
                controller: _identifier,
                enabled: !signingIn,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.username],
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                style: textTheme.bodyLarge,
                decoration: fieldStyle.copyWith(
                  hintText: strings.signInIdentifierHint,
                  prefixIcon: const Icon(Icons.person_outline, size: 20),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? strings.signInIdentifierRequired
                    : null,
              ),
            ),
            const SizedBox(height: 22),
            ExcludeSemantics(child: Text(strings.password, style: labelStyle)),
            const SizedBox(height: 8),
            Semantics(
              label: strings.password,
              child: TextFormField(
                controller: _password,
                enabled: !signingIn,
                obscureText: _hidePassword,
                autofillHints: const [AutofillHints.password],
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                style: textTheme.bodyLarge,
                decoration: fieldStyle.copyWith(
                  hintText: strings.passwordHint,
                  prefixIcon: const Icon(Icons.lock_outline, size: 20),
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
                      size: 22,
                    ),
                  ),
                ),
                validator: (value) => value == null || value.isEmpty
                    ? strings.passwordRequired
                    : null,
              ),
            ),
            CheckboxListTile(
              value: _saveCredentials,
              title: Text(
                strings.saveSignInCredentials,
                style: textTheme.bodyMedium,
              ),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: signingIn
                  ? null
                  : (value) =>
                        setState(() => _saveCredentials = value ?? false),
            ),
            if (issue != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  issue,
                  style: textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: signingIn ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: signingIn
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: strings.checkingSession,
                      ),
                    )
                  : Text(strings.signIn),
            ),
            const SizedBox(height: 24),
            LanguageSelector.segmented(
              locale: widget.locale,
              onChanged: widget.onLocaleChanged,
            ),
            const SizedBox(height: 30),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.laptop_mac_outlined,
                  size: 17,
                  color: JahezColors.muted,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    strings.sharedDeviceHelp,
                    style: textTheme.bodySmall?.copyWith(
                      color: JahezColors.muted,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class WorkerSignInBrand extends StatelessWidget {
  const WorkerSignInBrand({super.key, required this.appName});

  final String appName;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: appName,
      image: true,
      child: ExcludeSemantics(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/brand/jahez-icon-brand.png',
                  width: 58,
                  height: 44,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'JAHEZ',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontFamily: 'JahezRoboto',
                          fontSize: 19,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const Text(
                        'TRADE CO.',
                        style: TextStyle(
                          fontFamily: 'JahezRoboto',
                          fontSize: 11,
                          letterSpacing: 1.1,
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WorkerAuthRelief extends StatelessWidget {
  const WorkerAuthRelief({super.key});

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    top: 0,
    end: 0,
    width: 210,
    height: 240,
    child: IgnorePointer(
      child: ExcludeSemantics(
        child: CustomPaint(
          painter: _SignInRelief(
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
        ),
      ),
    ),
  );
}

class _SignInRelief extends CustomPainter {
  const _SignInRelief({required this.rtl});

  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    canvas.scale(size.width / 210, size.height / 240);
    final outer = Path()
      ..moveTo(36, 0)
      ..cubicTo(40, 72, 65, 104, 126, 135)
      ..cubicTo(172, 158, 199, 173, 210, 222)
      ..lineTo(210, 0)
      ..close();
    canvas.drawShadow(outer, const Color(0x36625b78), 12, false);
    canvas.drawPath(
      outer,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xfff3eef8), Colors.white],
          stops: [0, 0.6, 1],
        ).createShader(const Rect.fromLTWH(30, 0, 180, 220)),
    );
    final inner = Path()
      ..moveTo(64, 0)
      ..cubicTo(68, 64, 86, 90, 143, 121)
      ..cubicTo(180, 143, 205, 159, 210, 195)
      ..lineTo(210, 0)
      ..close();
    canvas.drawShadow(inner, const Color(0x33625b78), 7, false);
    canvas.drawPath(
      inner,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [JahezColors.border, Color(0xfffaf8fc), Colors.white],
          stops: [0, 0.65, 1],
        ).createShader(const Rect.fromLTWH(64, 0, 146, 195)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignInRelief oldDelegate) => rtl != oldDelegate.rtl;
}
