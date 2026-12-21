import type { LucideIcon } from 'lucide-react';
import { useId, type ComponentProps, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { FilterSelect } from './FilterSelect';
import { SearchField } from './ListControls';
import styles from './ListFilterBar.module.css';

export function ListFilterBar({ id, children }: { id?: string; children: ReactNode }) {
  return <div id={id} className={styles.bar}>{children}</div>;
}

export function ListSearch(props: ComponentProps<typeof SearchField>) {
  const { t } = useTranslation();
  const id = useId();
  return <div className={styles.search}><label htmlFor={id}>{t('listSearch')}</label><SearchField {...props} id={id} /></div>;
}

export function ListFilter({ icon: Icon, className, ...props }: ComponentProps<typeof FilterSelect> & {
  icon: LucideIcon; className?: string;
}) {
  const id = useId();
  return <div className={className ? styles.field + ' ' + className : styles.field}>
    <label htmlFor={id}>{props.label}</label>
    <div className={styles.picker}><Icon size={16} aria-hidden="true" /><FilterSelect {...props} id={id} /></div>
  </div>;
}
