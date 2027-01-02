import { ApiError } from '../../api/client';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { authenticatedBlob, authenticatedJson } from '../../app/session';
import { downloadBlob } from '../../shared/files/download-blob';
import type { WarehouseScope } from '../../app/use-warehouse-scope';
import type { ExportJob, ReportFilters, ReportKind } from './report-types';

export function useExportHistory(scope: WarehouseScope, enabled = true) {
  return useQuery({
    queryKey: scope.queryKey('exports'),
    enabled: enabled && Boolean(scope.warehouseId),
    queryFn: ({ signal }) => authenticatedJson<{ exports: ExportJob[] }>(
      '/exports?warehouseId=' + encodeURIComponent(scope.warehouseId!), { signal },
    ),
    refetchOnMount: 'always',
    refetchOnWindowFocus: 'always',
    refetchInterval: ({ state }) => {
      if (state.error instanceof ApiError && [401, 403, 404].includes(state.error.status)) return false;
      return state.data?.exports.some(job => job.status === 'queued' || job.status === 'processing') ? 3000 : false;
    },
  });
}

export function createExport(warehouseId: string, kind: ReportKind, filters: ReportFilters) {
  return authenticatedJson<ExportJob>('/exports', { method: 'POST', json: { warehouseId, kind, filters } });
}

export function getExportFile(job: ExportJob, signal: AbortSignal) {
  return authenticatedBlob('/exports/' + encodeURIComponent(job.id) + '/file', { signal });
}

export function exportFileName(job: ExportJob) {
  return job.fileName?.replace(/[\\/]/g, '_') || job.id + (job.kind === 'receipt_voucher' || job.kind === 'purchase_order_pdf' || job.kind === 'expense_pdf' || job.kind === 'order_expenses_pdf' ? '.pdf' : '.xlsx');
}

export async function downloadExport(job: ExportJob, signal: AbortSignal) {
  const blob = await getExportFile(job, signal);
  if (signal.aborted) return;
  downloadBlob(blob, exportFileName(job));
}

export function useEnqueueExport(scope: WarehouseScope) {
  const cache = useQueryClient();
  return useMutation({
    mutationFn: ({ kind, filters }: { kind: ReportKind; filters: ReportFilters }) => createExport(scope.warehouseId!, kind, filters),
    onSuccess: job => {
      const key = scope.queryKey('exports');
      cache.setQueryData<{ exports: ExportJob[] }>(key, previous => ({
        ...previous, exports: [job, ...(previous?.exports ?? []).filter(item => item.id !== job.id)].slice(0, 100),
      }));
      void cache.invalidateQueries({ queryKey: key });
      if (job.kind === 'receipt_voucher') {
        const voucher = scope.queryKey('receipt-approval-voucher', job.filters.receiptId);
        cache.setQueryData(voucher, job);
        void cache.invalidateQueries({ queryKey: voucher });
        void cache.invalidateQueries({ queryKey: scope.queryKey('receipt-approval-delivery', job.filters.receiptId) });
      }
    },
  });
}
