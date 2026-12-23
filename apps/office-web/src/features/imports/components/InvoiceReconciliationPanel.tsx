import type { ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { useRecordFormat } from '../../../shared/format-record';
import type { InvoiceReconciliation } from '../imports-api';
import styles from '../pages/Imports.module.css';

const rows = ['totalAmount', 'deposit', 'freight', 'balance'] as const;

export function InvoiceReconciliationPanel({ reconciliation, pending, failed, retry, acknowledged, onAcknowledge, currency, children }: {
  reconciliation?: InvoiceReconciliation;
  pending: boolean;
  failed: boolean;
  retry: () => void;
  acknowledged: boolean;
  onAcknowledge: (checked: boolean) => void;
  currency: string;
  children: ReactNode;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const amount = (value: string | number | null) => value === null || value === '' ? '—'
    : Number.isFinite(Number(value)) ? format.amount(Number(value)) : value;
  return <section className={'surface ' + styles.panel} aria-labelledby="invoice-reconciliation">
    <div className={styles.heading}>
      <h2 id="invoice-reconciliation">{t('importReconciliation')}</h2>
      {currency && <bdi className="muted-text">{currency}</bdi>}
    </div>
    {children}
    {pending && <p role="status">{t('importReconciliationPending')}</p>}
    {failed && <div className={styles.heading}>
      <p role="alert">{t('loadFailed')}</p>
      <button type="button" className="button" onClick={retry}>{t('retry')}</button>
    </div>}
    {reconciliation && <>
      <table className={styles.reconciliationTable}>
        <thead><tr>
          <th scope="col"><span className="sr-only">{t('importField.amount')}</span></th>
          <th scope="col">{t('importReconciliationSource')}</th>
          <th scope="col">{t('importReconciliationCalculated')}</th>
        </tr></thead>
        <tbody>{rows.map(key => <tr key={key}>
          <th scope="row">{key === 'totalAmount' ? t('importCalculatedTotal') : t('importField.' + key)}</th>
          <td><bdi>{amount(reconciliation.source[key])}</bdi></td>
          <td><bdi>{amount(reconciliation.calculated[key])}</bdi></td>
        </tr>)}</tbody>
      </table>
      <p className="muted-text">{t('importReconciliationHelp')}</p>
      {reconciliation.issues.length > 0 && <ul className={styles.reconciliationIssues}>
        {reconciliation.issues.map(issue => <li key={issue.code + ':' + (issue.line ?? '')} data-blocking={issue.blocking}>
          {issue.line !== undefined && <strong>{t('importLine', { number: format.quantity(issue.line + 1) })} · </strong>}
          {t('importReconciliationIssue.' + issue.code)}
        </li>)}
      </ul>}
      {reconciliation.reviewKey && <label className={styles.check}>
        <input type="checkbox" checked={acknowledged} onChange={event => onAcknowledge(event.target.checked)} />
        {t('importReconciliationConfirm')}
      </label>}
    </>}
  </section>;
}
