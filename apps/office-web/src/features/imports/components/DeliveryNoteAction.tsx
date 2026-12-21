import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useNavigate } from 'react-router';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { importDetailPath, updateDeliveryNote } from '../imports-api';

type DeliveryNoteActionInput = {
  scope: WarehouseScope;
  fileId: string;
  importId?: string;
  action: 'start' | 'retry' | 'retake';
};

export function useDeliveryNoteAction({ scope, fileId, importId, action }: DeliveryNoteActionInput) {
  const cache = useQueryClient();
  const navigate = useNavigate();
  return useMutation({
    mutationFn: async () => {
      const note = await updateDeliveryNote(fileId, action === 'retake' ? 'retake' : 'extract');
      if (note.warehouseId !== scope.warehouseId) throw new ApiError(404);
      return note;
    },
    onSuccess: (note) => {
      if (action !== 'retake' && note.importId) {
        void navigate(importDetailPath(note.importId, note.warehouseId));
      }
    },
    onSettled: () => {
      void cache.invalidateQueries({ queryKey: scope.queryKey('delivery-notes') });
      void cache.invalidateQueries({ queryKey: scope.queryKey('imports') });
      void cache.invalidateQueries({ queryKey: scope.queryKey('import-counts') });
      if (importId) void cache.invalidateQueries({ queryKey: scope.queryKey('import', importId) });
    },
  });
}

export function DeliveryNoteAction({ disabled, ...input }: DeliveryNoteActionInput & { disabled?: boolean }) {
  const { t } = useTranslation();
  const mutation = useDeliveryNoteAction(input);
  const { action } = input;
  const label = action === 'start' ? 'deliveryNoteExtract' : action === 'retry' ? 'retry' : 'deliveryNoteRetake';
  return <>
    <button type="button" className="button" disabled={disabled || mutation.isPending}
      onClick={() => mutation.mutate()}>{t(mutation.isPending ? 'saving' : label)}</button>
    {mutation.isError && <p className="field-error" role="alert">{t('deliveryNoteActionError')}</p>}
  </>;
}
