import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { useRecordFormat } from '../../../shared/format-record';
import type { Expense } from '../expenses-api';
import styles from '../pages/ExpensesPage.module.css';

export const defaultExpenseFilters = { category: '', customer: '', evidence: '', from: '', to: '', oldest: false };
export type ExpenseFilters = typeof defaultExpenseFilters;
export type ExpenseFilterOption = { value: string; label: string };

export function matchesExpense(row: Expense, filters: ExpenseFilters) {
  const { category, customer, evidence, from, to } = filters;
  return (!category || row.categoryId === category) && (!customer || row.customerId === customer) &&
    (!evidence || Boolean(row.invoiceFileId) === (evidence === 'invoice')) &&
    (!from || row.expenseDate >= from) && (!to || row.expenseDate <= to);
}

export function ExpenseFilterSheet({ initial, rows, categories, customers, evidenceOptions, onApply, onClose }: {
  initial: ExpenseFilters;
  rows: Expense[];
  categories: ExpenseFilterOption[];
  customers: ExpenseFilterOption[];
  evidenceOptions: ExpenseFilterOption[];
  onApply: (filters: ExpenseFilters) => void;
  onClose: () => void;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [draft, setDraft] = useState(initial);
  const invalid = Boolean(draft.from && draft.to && draft.from > draft.to);
  const count = rows.filter(row => matchesExpense(row, draft)).length;
  const dropdown = (label: string, key: 'category' | 'customer' | 'evidence', options: ExpenseFilterOption[]) =>
    <label>{label}<select className="text-input" value={draft[key]}
      onChange={event => setDraft({ ...draft, [key]: event.target.value })}>
      {options.map(option => <option key={option.value} value={option.value}>{option.label}</option>)}
    </select></label>;

  return <OfficeDialog bottomSheet title={t('expenseMoreFilters')} onClose={onClose}>
    <form onSubmit={event => { event.preventDefault(); if (!invalid) onApply(draft); }}>
      <div className={'office-dialog-body ' + styles.sheetFields}>
        {dropdown(t('category'), 'category', categories)}
        {dropdown(t('customer'), 'customer', customers)}
        {dropdown(t('invoiceEvidence'), 'evidence', evidenceOptions)}
        <div className={styles.dates}>
          <label>{t('fromDate')}<input type="date" className="text-input" value={draft.from} max={draft.to || undefined}
            onChange={event => setDraft({ ...draft, from: event.target.value })} /></label>
          <label>{t('toDate')}<input type="date" className="text-input" value={draft.to} min={draft.from || undefined}
            onChange={event => setDraft({ ...draft, to: event.target.value })} /></label>
        </div>
        {invalid && <p role="alert" className="field-error">{t('dateRangeInvalid')}</p>}
        <label>{t('expenseSortBy')}<select className="text-input" value={draft.oldest ? 'oldest' : 'newest'}
          onChange={event => setDraft({ ...draft, oldest: event.target.value === 'oldest' })}>
          <option value="newest">{t('newestFirst')}</option><option value="oldest">{t('oldestFirst')}</option>
        </select></label>
      </div>
      <div className={'office-dialog-actions ' + styles.sheetFooter}>
        <button type="button" className="button" onClick={() => setDraft(defaultExpenseFilters)}>{t('expenseReset')}</button>
        <button type="submit" disabled={invalid} className="button button-primary">
          {t('expenseShowResults', { number: format.quantity(count) })}
        </button>
      </div>
    </form>
  </OfficeDialog>;
}
