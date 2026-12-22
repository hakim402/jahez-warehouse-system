import { ChevronRight, type LucideIcon } from 'lucide-react';
import { useId, type ReactNode, type Ref } from 'react';
import styles from './SettingsPage.module.css';

export function AccountSecurityRow({ icon: Icon, title, detail, actionLabel, onClick, disabled, buttonRef }: {
  icon: LucideIcon;
  title: ReactNode;
  detail?: ReactNode;
  actionLabel?: string;
  onClick: () => void;
  disabled?: boolean;
  buttonRef: Ref<HTMLButtonElement>;
}) {
  const detailId = useId();
  return <button ref={buttonRef} type="button" className={styles.securityRow}
    aria-label={actionLabel} aria-describedby={actionLabel && detail ? detailId : undefined}
    aria-haspopup="dialog" disabled={disabled} onClick={onClick}>
    <span className={styles.securityIcon} aria-hidden="true"><Icon size={17} /></span>
    <span><strong>{title}</strong>{detail && <span id={detailId} className={styles.securityDetail}>{detail}</span>}</span>
    <ChevronRight className={styles.securityChevron} size={16} aria-hidden="true" />
  </button>;
}
