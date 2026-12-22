import type { LucideIcon } from 'lucide-react';
import { useId, type ReactNode } from 'react';
import styles from './LabeledField.module.css';

type FieldAttributes = {
  id: string;
  className: string;
  placeholder?: string;
  'aria-invalid'?: true;
  'aria-describedby'?: string;
};

export function LabeledField({ label, error, hint, hiddenLabel, control = 'text', placeholder, icon: Icon, children }: {
  label: string;
  error?: string;
  hint?: string;
  hiddenLabel?: boolean;
  control?: 'text' | 'native' | 'custom';
  placeholder?: string;
  icon?: LucideIcon;
  children: (attributes: FieldAttributes) => ReactNode;
}) {
  const id = useId();
  const hintId = hint ? id + '-hint' : undefined;
  const errorId = error ? id + '-error' : undefined;
  const inset = !hiddenLabel && control !== 'custom';
  const name = <label className={hiddenLabel ? 'sr-only' : inset ? styles.name : undefined} htmlFor={id}>{label}</label>;
  const input = children({
    id, className: 'text-input', placeholder: control === 'text' ? placeholder ?? label : undefined,
    'aria-invalid': error ? true : undefined,
    'aria-describedby': [hintId, errorId].filter(Boolean).join(' ') || undefined,
  });
  return (
    <div className="field">
      {inset ? <div className={Icon ? styles.control + ' ' + styles.withIcon : styles.control}>
        {Icon && <Icon className={styles.icon} size={16} aria-hidden="true" />}
        {name}
        {input}
      </div> : <>{name}{input}</>}
      {hint && <span id={hintId} className={styles.hint}>{hint}</span>}
      {error && <span id={errorId} className="field-error">{error}</span>}
    </div>
  );
}
