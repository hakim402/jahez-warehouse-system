import { useQueries } from '@tanstack/react-query';
import { ApiError } from '../../api/client';
import { authenticatedJson } from '../../app/session';
import type { WarehouseScope } from '../../app/use-warehouse-scope';
import { useOrders } from '../orders/order-api';
import { useWarehouseReviews, type WarehouseReview } from '../receiving/reviews/review-api';

type ReceiptReference = { id: string; receiptNo: string; warehouseId: string; orderId: string; stockState: string };

function useReceiptReferences(scope: WarehouseScope, ids: string[]) {
  return useQueries({ queries: ids.map(id => ({
    queryKey: scope.queryKey('export-receipt-reference', id),
    enabled: Boolean(scope.warehouseId),
    queryFn: async ({ signal }: { signal: AbortSignal }) => {
      const receipt = await authenticatedJson<ReceiptReference>('/receipts/' + encodeURIComponent(id), { signal });
      if (receipt.warehouseId !== scope.warehouseId || receipt.stockState !== 'released') throw new ApiError(404);
      const { receiptNo, orderId } = receipt;
      return { id, receiptNo, orderId };
    },
  })) });
}

export function useExportReceiptReferences(scope: WarehouseScope, ids: string[]) {
  const results = useReceiptReferences(scope, ids);
  return new Map(results.flatMap(result => !result.isError && result.data ? [[result.data.id, result.data.receiptNo] as const] : []));
}

export function useApprovedReceiptOptions(scope: WarehouseScope, enabled: boolean, preselected?: string) {
  const reviews = useWarehouseReviews(enabled ? scope.warehouseId ?? '' : '');
  const released = new Map<string, WarehouseReview>();
  for (const page of reviews.data?.pages ?? []) {
    for (const item of page.reviews) {
      if (item.stockState === 'released' && item.status === 'approved') released.set(item.receiptId, item);
    }
  }
  const ids = [...released.values()].sort((a, b) => b.arrivedAt.localeCompare(a.arrivedAt)).map(item => item.receiptId);
  if (enabled && preselected && !ids.includes(preselected)) ids.unshift(preselected);
  const matches = useReceiptReferences(scope, ids);
  const orders = useOrders(scope, enabled && ids.length > 0);
  const orderRefs = new Map(orders.data?.map(item => [item.id, item.orderNo]));
  const options = matches.flatMap(result => result.data && !result.isError ? [{
    id: result.data.id, label: [result.data.receiptNo, orderRefs.get(result.data.orderId)].filter(Boolean).join(' · '),
  }] : []);
  return {
    options, next: reviews.hasNextPage, loadingMore: reviews.isFetchingNextPage,
    loadMore: reviews.fetchNextPage, loading: reviews.isPending || matches.some(result => result.isPending),
    error: reviews.isError || matches.some(result => result.isError && !(result.error instanceof ApiError && result.error.status === 404)),
    retry: () => Promise.all([reviews.refetch(), ...matches.filter(result => result.isError).map(result => result.refetch())]),
  };
}
