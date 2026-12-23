import { Check, ChevronDown, Globe } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { languages, officeLanguage, rememberBrowserLanguage, type Language } from '../../app/i18n';

export function LanguageMenu({ showIcon = true, disabled, onChange, className, contentClassName }: {
  showIcon?: boolean; disabled?: boolean; onChange?: (language: Language) => void;
  className?: string; contentClassName?: string;
}) {
  const { t, i18n } = useTranslation();
  const selected = officeLanguage(i18n.resolvedLanguage);

  function choose(language: string) {
    const next = officeLanguage(language);
    if (onChange) onChange(next);
    else {
      rememberBrowserLanguage(next);
      void i18n.changeLanguage(next);
    }
  }

  return (
    <DropdownMenu.Root dir={i18n.dir()}>
      <DropdownMenu.Trigger className={className ? 'menu-trigger ' + className : 'menu-trigger'}
        aria-label={t('language')} title={languages[selected].label} disabled={disabled}>
        {showIcon && <Globe size={15} aria-hidden="true" />}
        <span lang={selected} dir={languages[selected].direction}>{languages[selected].label}</span>
        <ChevronDown size={14} aria-hidden="true" />
      </DropdownMenu.Trigger>
      <DropdownMenu.Portal>
        <DropdownMenu.Content className={contentClassName ? 'menu-content ' + contentClassName : 'menu-content'}
          align="end" sideOffset={8} collisionPadding={12}>
          <DropdownMenu.Label className="menu-label">{t('language')}</DropdownMenu.Label>
          <DropdownMenu.RadioGroup value={selected} onValueChange={choose}>
            {(Object.keys(languages) as Language[]).map((language) => (
              <DropdownMenu.RadioItem key={language} value={language} className="menu-item">
                <span lang={language} dir={languages[language].direction}>{languages[language].label}</span>
                <DropdownMenu.ItemIndicator><Check size={15} aria-hidden="true" /></DropdownMenu.ItemIndicator>
              </DropdownMenu.RadioItem>
            ))}
          </DropdownMenu.RadioGroup>
        </DropdownMenu.Content>
      </DropdownMenu.Portal>
    </DropdownMenu.Root>
  );
}
