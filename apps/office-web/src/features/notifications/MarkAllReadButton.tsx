import { CheckCheck } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import styles from './Notifications.module.css';

export function MarkAllReadButton({ disabled, pending, onClick }: {
  disabled: boolean;
  pending: boolean;
  onClick: () => void;
}) {
  const { t } = useTranslation();
  return <button type="button" className={styles.markAllRead}
    disabled={disabled || pending} aria-busy={pending} onClick={onClick}>
    <CheckCheck size={16} aria-hidden="true" />
    <span>{t('staffMarkAllRead')}</span>
  </button>;
}
