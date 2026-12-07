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

    if (!_segmented) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < buttons.length; index++) ...[
                if (index > 0) Divider(height: 1, color: colors.outlineVariant),
                buttons[index],
              ],
            ],
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < 260 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        final options = stack
            ? Column(
                spacing: 0,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: buttons,
              )
            : Row(
                spacing: 0,
                children: [
                  for (final button in buttons) Expanded(child: button),
                ],
              );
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
    return MergeSemantics(
      child: Semantics(
        label: name,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          onPressed: () => onChanged(option),
          style: TextButton.styleFrom(
            foregroundColor: colors.onSurface,
            backgroundColor: selected
                ? colors.secondaryContainer
                : colors.surface,
            minimumSize: const Size(0, 54),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Text(flag, style: const TextStyle(fontSize: 26)),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    name,
                    style: TextStyle(
                      fontFamily: font,
                      fontSize: 16,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 22,
                  color: selected ? colors.primary : colors.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
