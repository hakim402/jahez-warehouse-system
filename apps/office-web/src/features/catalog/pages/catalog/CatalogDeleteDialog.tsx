import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../../api/client';
import { useRecordFormat } from '../../../../shared/format-record';
import { OfficeDialog } from '../../../../shared/ui/OfficeDialog';
import { deleteCatalogRecord, partyName, productName, type Party, type Product } from '../../catalog-api';

export function CatalogDeleteDialog({ record, queryKey, onClose, returnFocus }: {
  record: Party | Product;
  queryKey: readonly unknown[];
  onClose: () => void;
  returnFocus?: () => HTMLElement | null;
}) {
  const { t } = useTranslation();
  const { language } = useRecordFormat();
  const name = 'type' in record ? partyName(record, language) : productName(record, language) || record.modelNo;
  const cache = useQueryClient();
  const mutation = useMutation({
    mutationFn: () => deleteCatalogRecord(record),
    onSuccess: async () => {
      await Promise.all([cache.invalidateQueries({ queryKey }), cache.invalidateQueries({ queryKey: ['trash'] })]);
      onClose();
    },
  });
  return <OfficeDialog returnFocus={returnFocus} title={t('deleteCatalogRecordTitle')} busy={mutation.isPending} onClose={onClose}>
    <div className="office-dialog-body">
      <strong><bdi>{name}</bdi></strong>
      <p>{t('deleteCatalogRecordWarning')}</p>
      {mutation.error && <p className="field-error" role="alert">{t(mutation.error instanceof ApiError && mutation.error.status === 409
        ? 'deleteCatalogRecordInUse' : 'deleteCatalogRecordFailed')}</p>}
    </div>
    <div className="office-dialog-actions">
      <button type="button" className="button" disabled={mutation.isPending} onClick={onClose}>{t('cancel')}</button>
      <button type="button" className="button button-danger" disabled={mutation.isPending} onClick={() => mutation.mutate()}>
        {t(mutation.isPending ? 'deletingCatalogRecord' : 'moveToTrash')}
      </button>
    </div>
  </OfficeDialog>;
}
