import 'package:flutter/material.dart';

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    super.key,
    required this.locale,
    required this.onChanged,
  }) : _segmented = false;

  const LanguageSelector.segmented({
    super.key,
    required this.locale,
    required this.onChanged,
  }) : _segmented = true;

  final Locale locale;
  final ValueChanged<Locale> onChanged;
  final bool _segmented;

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

    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < 260 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        final options = stack
            ? Column(
                spacing: _segmented ? 0 : 8,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: buttons,
              )
            : Row(
                spacing: _segmented ? 0 : 8,
                children: [
                  for (final button in buttons) Expanded(child: button),
                ],
              );
        if (!_segmented) return options;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.secondaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(padding: const EdgeInsets.all(4), child: options),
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
    if (_segmented) {
      return Semantics(
        selected: selected,
        child: TextButton(
          onPressed: () => onChanged(option),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            foregroundColor: selected
                ? colors.primary
                : colors.onSurfaceVariant,
            backgroundColor: selected ? colors.surface : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            name,
            style: TextStyle(
              fontFamily: font,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      );
    }
    final flagText = Text(flag, style: const TextStyle(fontSize: 26));
    return MergeSemantics(
      child: Semantics(
        label: name,
        selected: selected,
        child: OutlinedButton(
          onPressed: () => onChanged(option),
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.onSurface,
            backgroundColor: selected
                ? colors.secondaryContainer
                : colors.surface,
            minimumSize: const Size(0, 82),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
            ),
          ),
          child: ExcludeSemantics(
            child: Stack(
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
  }
}
