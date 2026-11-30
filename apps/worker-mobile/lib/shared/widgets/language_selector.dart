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
    if (_flagsOnly) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: _languages.map((language) {
          final selected = locale.languageCode == language.code;
          return Semantics(
            label: language.name,
            selected: selected,
            child: Tooltip(
              message: language.name,
              excludeFromSemantics: true,
              child: OutlinedButton(
                onPressed: () => onChanged(Locale(language.code)),
                style: OutlinedButton.styleFrom(
                  backgroundColor: selected
                      ? colors.secondaryContainer
                      : colors.surface,
                  minimumSize: const Size(72, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: BorderSide(
                    color: selected ? colors.primary : colors.outlineVariant,
                  ),
                ),
                child: ExcludeSemantics(
                  child: Text(
                    language.flag,
                    style: const TextStyle(fontSize: 26),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      );
    }
    return SegmentedButton<String>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: Colors.white,
        backgroundColor: colors.secondaryContainer,
        selectedForegroundColor: colors.primary,
        side: BorderSide(color: colors.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
        minimumSize: const Size(0, 48),
      ),
      segments: [
        for (final language in _languages)
          ButtonSegment(
            value: language.code,
            label: Text(
              language.name,
              style: TextStyle(fontFamily: language.font),
            ),
          ),
      ],
      selected: {locale.languageCode},
      onSelectionChanged: (value) => onChanged(Locale(value.single)),
    );
  }
}
