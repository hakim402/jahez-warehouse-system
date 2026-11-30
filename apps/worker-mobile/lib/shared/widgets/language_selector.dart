import 'package:flutter/material.dart';

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    super.key,
    required this.locale,
    required this.onChanged,
  }) : _flagsOnly = false;

  const LanguageSelector.flags({
    super.key,
    required this.locale,
    required this.onChanged,
  }) : _flagsOnly = true;

  final Locale locale;
  final ValueChanged<Locale> onChanged;
  final bool _flagsOnly;

  static const _languages = [
    (code: 'en', name: 'English', flag: '🇬🇧', font: 'JahezRoboto'),
    (code: 'ar', name: 'العربية', flag: '🇸🇦', font: 'JahezCairo'),
    (code: 'zh', name: '简体中文', flag: '🇨🇳', font: null),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final buttons = [
      for (final language in _languages)
        _languageButton(
          colors,
          Locale(language.code),
          language.name,
          language.flag,
          language.font,
        ),
    ];

    if (_flagsOnly) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: buttons,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < 260 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        return stack
            ? Column(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: buttons,
              )
            : Row(
                spacing: 8,
                children: [
                  for (final button in buttons) Expanded(child: button),
                ],
              );
      },
    );
  }

  Widget _languageButton(
    ColorScheme colors,
    Locale option,
    String name,
    String flag,
    String? font,
  ) {
    final selected = locale.languageCode == option.languageCode;
    final flagText = Text(flag, style: const TextStyle(fontSize: 26));
    final button = MergeSemantics(
      child: Semantics(
        label: name,
        selected: selected,
        child: OutlinedButton(
          onPressed: () => onChanged(option),
          style: OutlinedButton.styleFrom(
            foregroundColor: _flagsOnly ? null : colors.onSurface,
            backgroundColor: selected
                ? colors.secondaryContainer
                : colors.surface,
            minimumSize: _flagsOnly ? const Size(72, 52) : const Size(0, 82),
            padding: _flagsOnly
                ? const EdgeInsets.symmetric(horizontal: 14)
                : const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
            ),
          ),
          child: ExcludeSemantics(
            child: _flagsOnly
                ? flagText
                : Stack(
                    children: [
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            flagText,
                            const SizedBox(height: 3),
                            Text(
                              name,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: font,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (selected)
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: Icon(
                            Icons.check_circle,
                            size: 15,
                            color: colors.primary,
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
    return _flagsOnly
        ? Tooltip(message: name, excludeFromSemantics: true, child: button)
        : button;
  }
}
