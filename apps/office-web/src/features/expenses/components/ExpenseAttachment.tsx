import { useTranslation } from 'react-i18next';
import { MessageSquareText } from 'lucide-react';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { FileThumbnail } from '../../files/components/FileThumbnail';
import { useOfficeFile } from '../../files/files-api';
import type { Expense } from '../expenses-api';
import styles from '../pages/ExpensesPage.module.css';

export function ExpenseAttachment({ item, scope, onPreview }: {
  item: Expense;
  scope: WarehouseScope;
  onPreview: (trigger: HTMLElement) => void;
}) {
  const fileId = item.invoiceFileId ?? '';
  const metadata = useOfficeFile(scope, fileId);
  if (!fileId) return <span className={styles.noteIcon}><MessageSquareText size={16} aria-hidden="true" /></span>;
  return <FileThumbnail scope={scope} fileId={fileId} id={'expense-thumbnail-' + item.id}
    name={metadata.data?.originalName ?? item.expenseNo}
    isImage={Boolean(metadata.data?.contentType.startsWith('image/'))} onPreview={onPreview} />;
}

export function ExpenseEvidenceCaption({ item, scope }: { item: Expense; scope: WarehouseScope }) {
  const { t } = useTranslation();
  const type = useOfficeFile(scope, item.invoiceFileId ?? '').data?.contentType;
  const label = !item.invoiceFileId ? 'exceptionNoted' : type?.startsWith('image/') ? 'expenseInvoicePhoto' :
    type === 'application/pdf' ? 'expenseInvoicePdf' : 'expenseInvoiceAttached';
  return <span className={styles.secondary}>{t(label)}</span>;
}
