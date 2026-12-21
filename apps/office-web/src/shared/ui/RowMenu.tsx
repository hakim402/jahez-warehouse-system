import { Ellipsis } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import type { ReactNode, Ref } from 'react';
import { useTranslation } from 'react-i18next';
import styles from './RowMenu.module.css';

export function RowMenu({ id, label, children, disabled, triggerRef }: {
  id: string;
  label: string;
  children: ReactNode;
  disabled?: boolean;
  triggerRef?: Ref<HTMLButtonElement>;
}) {
  const { i18n } = useTranslation();
  return <DropdownMenu.Root dir={i18n.dir()}>
    <DropdownMenu.Trigger type="button" id={id} className={'icon-button ' + styles.trigger} ref={triggerRef}
      aria-label={label} disabled={disabled}><Ellipsis size={19} aria-hidden="true" /></DropdownMenu.Trigger>
    <DropdownMenu.Portal><DropdownMenu.Content className={'menu-content ' + styles.menu} align="end" sideOffset={4} collisionPadding={10}>
      {children}
    </DropdownMenu.Content></DropdownMenu.Portal>
  </DropdownMenu.Root>;
}
