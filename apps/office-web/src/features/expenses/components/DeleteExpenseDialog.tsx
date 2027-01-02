import { useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { deleteExpense, type Expense } from '../expenses-api';

export function DeleteExpenseDialog({ expense, scope, onClose, returnFocus }: { expense: Expense; scope: WarehouseScope; onClose: () => void; returnFocus?: () => HTMLElement | null }) {
  const { t } = useTranslation();
  const cache = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  async function remove() {
    if (busy) return;
    setBusy(true); setError(undefined);
    try {
      await deleteExpense(expense.id, expense.version);
      await Promise.all([cache.invalidateQueries({ queryKey: scope.queryKey('expenses') }), cache.invalidateQueries({ queryKey: ['trash'] })]);
      onClose();
    } catch (failure) {
      setError(failure instanceof ApiError && failure.validationMessage || t('saveFailed'));
    } finally { setBusy(false); }
  }
  return <OfficeDialog title={t('deleteExpense')} onClose={onClose} returnFocus={returnFocus} busy={busy}>
    <div className="office-dialog-body">
      <p>{t('deleteExpenseConfirm', { name: expense.expenseNo })}</p>
      {error && <p className="field-error" role="alert">{error}</p>}
    </div>
    <div className="office-dialog-actions">
      <button className="button" disabled={busy} onClick={onClose}>{t('cancel')}</button>
      <button className="button button-danger" disabled={busy} onClick={() => void remove()}>{t(busy ? 'saving' : 'deleteExpense')}</button>
    </div>
  </OfficeDialog>;
}
