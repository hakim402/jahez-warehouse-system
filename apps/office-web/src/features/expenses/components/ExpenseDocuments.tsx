import { FileText } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { DocumentSharing } from '../../reports/components/DocumentSharing';
import { ExpensePdfDocument } from '../../reports/components/ExportDocuments';
import type { Expense } from '../expenses-api';
import styles from './ExpenseDocuments.module.css';

export function ExpenseDocuments({ scope, expense }: { scope: WarehouseScope; expense: Expense }) {
  const { t } = useTranslation();
  return <ExpensePdfDocument scope={scope} expenseId={expense.id} expenseVersion={expense.version} layout={pdf =>
    <section className={styles.documents} aria-labelledby="expense-documents">
      <header className={styles.heading}>
        <div className={styles.title}><FileText size={22} aria-hidden="true" /><div>
          <h2 id="expense-documents">{t('documentExpensePdf')}</h2><p>{t('documentExpensePdfHelp')}</p>
        </div></div>
        <div className={styles.status}>{pdf.status}{pdf.regenerate}</div>
      </header>
      {pdf.job ? <DocumentSharing key={pdf.job.id} scope={scope} kind="expense" recordId={expense.id}
        reference={expense.expenseNo} job={pdf.job} number={expense.customerWhatsAppNumber} email={expense.customerEmail}
        compact documentActions={<div className={styles.actions}>{pdf.actions}</div>} /> : pdf.actions}
      {pdf.feedback}
    </section>} />;
}
