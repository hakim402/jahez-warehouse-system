import { X, type LucideIcon } from 'lucide-react';
import { Dialog } from 'radix-ui';
import { useRef, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';

export function OfficeDialog({ title, children, onClose, busy = false, closeDisabled = false, wide = false, returnFocus,
  className, icon: Icon }: {
  returnFocus?: () => HTMLElement | null;
  title: string;
  children: ReactNode;
  onClose: () => void;
  busy?: boolean;
  closeDisabled?: boolean;
  wide?: boolean;
  className?: string;
  icon?: LucideIcon;
}) {
  const { t } = useTranslation();
  const trigger = useRef(document.activeElement instanceof HTMLElement ? document.activeElement : null);
  return (
    <Dialog.Root open onOpenChange={(open) => { if (!open && !busy && !closeDisabled) onClose(); }}>
      <Dialog.Portal>
        <Dialog.Overlay className="office-dialog-overlay" />
        <Dialog.Content className={className ? 'office-dialog ' + className : 'office-dialog'} data-wide={wide ? 'true' : undefined}
          aria-describedby={undefined} aria-busy={busy}
          onCloseAutoFocus={(event) => {
            event.preventDefault();
            const target = returnFocus?.() ?? trigger.current;
            if (target?.isConnected) target.focus();
            else document.getElementById('office-content')?.focus();
          }}>
          <div className="office-dialog-heading">
            <Dialog.Title>{Icon && <Icon size={18} aria-hidden="true" />}{title}</Dialog.Title>
            <Dialog.Close aria-label={t('close')} className="icon-button" disabled={busy || closeDisabled}>
              <X size={18} aria-hidden="true" />
            </Dialog.Close>
          </div>
          {children}
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
