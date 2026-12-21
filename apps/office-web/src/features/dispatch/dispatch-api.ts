import { useQuery } from '@tanstack/react-query';
import { ApiError } from '../../api/client';
import { authenticatedBlob, authenticatedJson } from '../../app/session';
import { useWarehouseScope } from '../../app/use-warehouse-scope';

export type DispatchSummary = {
  id: string;
  dispatchNo: string;
  customerId: string;
  customerName: string | null;
  customerMark: string | null;
  destination: string | null;
  dispatchedAt: string;
  dispatchedBy: string;
  cartons: number;
  cbm: number | null;
  weightKg: number | null;
};

export type DispatchAllocation = {
  receiptId?: string;
  receiptLineId: string;
  receiptNo: string;
  receivedAt: string;
  cartons: number;
  qty?: number | null;
};

export type DispatchLine = {
  id: string;
  supplierId: string | null;
  supplierName: string | null;
  brand: string | null;
  productId: string | null;
  product: {
    nameAr: string | null;
    nameEn: string | null;
    nameCn: string | null;
    modelNo: string | null;
    sku?: string | null;
    photoUrl?: string | null;
  };
  cartons: number;
  qty: number | null;
  cbm: number | null;
  weightKg: number | null;
  allocations: DispatchAllocation[];
};

export type DispatchDetail = {
  id: string;
  dispatchNo: string;
  warehouseId: string;
  status: 'confirmed';
  customerId: string;
  customerName: string | null;
  customerMark: string | null;
  destination: string | null;
  dispatchedAt: string;
  dispatchedBy: string;
  dispatcherName?: string | null;
  lines: DispatchLine[];
  totals: {
    cartons: number;
    cbm: number | null;
    weightKg: number | null;
  };
};

type DispatchListResponse = {
  warehouseId: string;
  dispatches: DispatchSummary[];
  page: number;
  hasMore: boolean;
};

type DispatchFilters = { search: string; customerId: string; from: string; before: string };

export function useDispatchScope() {
  const scope = useWarehouseScope();

  return {
    ...scope,
    listKey: scope.queryKey('dispatch'),
    detailKey: (id: string) => scope.queryKey('dispatch-detail', id),
  };
}

export function useDispatches(scope: ReturnType<typeof useDispatchScope>, page: number, filters: DispatchFilters) {
  return useQuery({
    queryKey: [...scope.listKey, page, filters],
    enabled: scope.canRead && Boolean(scope.warehouseId),
    refetchInterval: 30_000,
    queryFn: async ({ signal }) => {
      const warehouseId = scope.warehouseId;
      if (!warehouseId) throw new ApiError(404);
      const params = new URLSearchParams({ warehouseId, page: String(page) });
      for (const [key, value] of Object.entries(filters)) if (value) params.set(key, value);
      const response = await authenticatedJson<DispatchListResponse>('/dispatches?' + params, { signal });
      if (response.warehouseId !== warehouseId) throw new ApiError(404);
      return response;
    },
  });
}

export function useDispatch(scope: ReturnType<typeof useDispatchScope>, id: string) {
  return useQuery({
    queryKey: scope.detailKey(id),
    enabled: scope.canRead && Boolean(scope.warehouseId) && Boolean(id),
    queryFn: async ({ signal }) => {
      const warehouseId = scope.warehouseId;
      if (!warehouseId) throw new ApiError(404);
      const dispatch = await authenticatedJson<DispatchDetail>(
        '/dispatches/' + encodeURIComponent(id) + '?' + new URLSearchParams({ warehouseId }),
        { signal },
      );
      // A valid dispatch from another assigned warehouse must not appear in this warehouse view.
      if (dispatch.warehouseId !== warehouseId) throw new ApiError(404);
      return dispatch;
    },
  });
}

export function getPickingList(id: string, warehouseId: string, signal: AbortSignal) {
  return authenticatedBlob('/dispatches/' + encodeURIComponent(id) + '/picking-list?' +
    new URLSearchParams({ warehouseId }), { signal });
}
