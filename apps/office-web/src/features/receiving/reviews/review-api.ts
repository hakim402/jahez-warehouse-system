import { useCallback } from 'react';
import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/react-query';
import { authenticatedJson, useSession } from '../../../app/session';
import { getManagedUser, useAssignmentWarehouses } from '../../settings/settings-api';

export const reviewStatuses = ['new', 'under_review', 'returned', 'resolved', 'approved'] as const;
export type ReviewStatus = typeof reviewStatuses[number];
export type ReviewStockState = 'held' | 'released' | 'posted';
export type ReviewAction = 'opened' | 'viewed' | 'returned' | 'replied' | 'resolved' | 'reassigned' | 'approved' | 'identity_resolved' | 'customer_confirmed';
export type ReviewSourceFilter = '' | 'customer_delivery' | 'purchase_order';
export type ReviewFilter = 'all' | 'open' | 'unread' | 'overdue' | 'unassigned' | ReviewStatus;

type ReviewBase = {
  id: string; warehouseId: string; receiptId: string; orderId: string | null; source?: 'customer_delivery' | 'purchase_order'; confirmedCustomerId?: string | null; status: ReviewStatus;
  revision: number; stockState: ReviewStockState; submittedAt: string;
};
export type WarehouseReview = ReviewBase & {
  viewedAt: string | null; assigneeId: string | null; workerId: string | null; arrivedAt: string;
};
export type DashboardReview = ReviewBase & {
  warehouseName: string; receiptNo: string; orderNo: string | null; ageSeconds: number; overdue: boolean;
  assignee: { id: string; name: string | null; available: boolean } | null;
  nextActor: { kind: 'worker' | 'reviewer' | 'owner'; name: string | null } | null;
  lastAction: { action: ReviewAction; at: string } | null;
};
export const evidencePurposes = ['receipt_photo', 'piece_photo', 'damage_photo', 'supplier_receipt', 'supplier_invoice'] as const;
export const directEvidencePurposes = [...evidencePurposes, 'carton_label', 'customer_mark'] as const;
export type EvidencePurpose = typeof directEvidencePurposes[number];
type Measurements = { lengthCm?: number | null; widthCm?: number | null; heightCm?: number | null; cbm?: number | null; weightKg?: number | null };
type ReviewLine = Measurements & {
  productId: string | null; modelNo?: string | null; cartons: number;
  unitsPerCarton: number | null; totalUnits: number | null;
};
export type ExpectedReviewLine = ReviewLine & { orderLineId: string };
export type ActualReviewLine = ReviewLine & {
  receiptLineId: string; orderLineId: string | null; totalUnitsObserved?: boolean;
  condition: 'ok' | 'damaged'; observation: string | null;
  deliveryGoods?: {
    position: number; material: string | null; shippingMark: string | null; carrierLabel: string | null;
    declaredCartons: number | null; cbmBasis: 'row_total' | 'per_carton' | 'per_carton_dimensions' | null;
    cbmValue: number | null; weightBasis: 'row_total' | 'per_carton' | null; weightValue: number | null;
  } | null;
  unexpectedKind?: 'wrong' | 'additional'; observedName?: string | null; disposition?: 'accepted' | 'held';
};
export type ReviewRevision = { revision: number; actorId: string | null; createdAt: string; lines: ActualReviewLine[] };
export type ReviewIssue = {
  id: string; orderLineId: string | null; receiptLineId: string | null; kind: string;
  expected: number | null; actual: number | null; expectedText: string | null; actualText: string | null;
  workerNote: string | null; createdRevision: number; viewedAt: string | null;
  status: Exclude<ReviewStatus, 'approved'>; requiredEvidence: EvidencePurpose[];
};
export type ReviewHistory = {
  id: string; actorId: string | null; actorName?: string | null; revision: number; action: ReviewAction; createdAt: string; issueId: string | null; note: string | null;
};
export type ReceiptReview = WarehouseReview & {
  expectedLines: ExpectedReviewLine[]; actualRevisions: ReviewRevision[]; issues: ReviewIssue[]; history: ReviewHistory[];
};
type ReviewPage<T> = { reviews: T[]; nextCursor: string | null };
type ReviewReceipt = {
  receiptNo: string; warehouseId: string; stockMovements: { cartons: number }[];
};

function useReviewIdentity() {
  const { session } = useSession();
  return [session?.user.tenantId, session?.user.id] as const;
}

function endpoint(warehouseId: string) {
  return '/warehouses/' + encodeURIComponent(warehouseId) + '/receipt-reviews';
}

function withCursor(params: URLSearchParams, cursor: string) {
  if (cursor) params.set('after', cursor);
  return '?' + params;
}

function nextPage<T>(last: ReviewPage<T>, _pages: ReviewPage<T>[], _cursor: string, cursors: string[]) {
  return last.nextCursor && !cursors.includes(last.nextCursor) ? last.nextCursor : undefined;
}

export function useWarehouseReviews(warehouseId: string, source: ReviewSourceFilter = '') {
  return useInfiniteQuery({
    queryKey: ['receipt-reviews', ...useReviewIdentity(), warehouseId, source],
    initialPageParam: '', enabled: Boolean(warehouseId), refetchInterval: 30_000,
    queryFn: ({ pageParam, signal }) =>
      authenticatedJson<ReviewPage<WarehouseReview>>(endpoint(warehouseId) + withCursor(new URLSearchParams(source ? { source } : {}), pageParam), { signal }),
    getNextPageParam: nextPage<WarehouseReview>,
  });
}

export function useDashboardReviews(warehouseId: string, filter: ReviewFilter, source: ReviewSourceFilter = '') {
  const { session } = useSession();
  return useInfiniteQuery({
    queryKey: ['receipt-review-dashboard', ...useReviewIdentity(), warehouseId, filter, source],
    initialPageParam: '', enabled: session?.user.role === 'owner', refetchInterval: 30_000,
    queryFn: async ({ pageParam, signal }) => {
      const status = filter === 'unread' || filter === 'overdue' || filter === 'unassigned' ? 'open' : filter;
      const params = new URLSearchParams({ status });
      if (warehouseId) params.set('warehouseId', warehouseId);
      if (source) params.set('source', source);
      if (filter === 'overdue' || filter === 'unassigned') params.set(filter, 'true');
      const page = await authenticatedJson<ReviewPage<DashboardReview>>('/receipt-reviews/dashboard' + withCursor(params, pageParam), { signal });
      if (filter !== 'unread') return page;
      const reviews: DashboardReview[] = [];
      // The dashboard exposes caller-specific views through individual review details.
      for (let i = 0; i < page.reviews.length; i += 8) {
        const batch = page.reviews.slice(i, i + 8);
        const details = await Promise.all(batch.map(item => getReceiptReview(item.warehouseId, item.id, signal)));
        reviews.push(...batch.filter((item, index) => details[index].revision === item.revision && !details[index].viewedAt));
      }
      return { ...page, reviews };
    },
    getNextPageParam: nextPage<DashboardReview>,
  });
}

export function getReceiptReview(warehouseId: string, id: string, signal?: AbortSignal) {
  return authenticatedJson<ReceiptReview>(endpoint(warehouseId) + '/' + encodeURIComponent(id), { signal });
}

export function useReviewRows(input: (WarehouseReview | DashboardReview)[], includeQuantities = false) {
  return useQuery({
    queryKey: ['receipt-review-rows', ...useReviewIdentity(), input.map(row => [row.warehouseId, row.id, row.revision, row.stockState]),
      includeQuantities],
    enabled: input.length > 0, refetchInterval: 30_000,
    queryFn: ({ signal }) => Promise.all(input.map(async (summary) => {
      const detail = await getReceiptReview(summary.warehouseId, summary.id, signal);
      const dashboard = isDashboardReview(summary) ? summary : null;
      const [receipt, order] = await Promise.all([
        !dashboard || includeQuantities && detail.stockState === 'released'
          ? authenticatedJson<ReviewReceipt>('/receipts/' + encodeURIComponent(summary.receiptId), { signal }) : undefined,
        dashboard || !detail.orderId ? undefined : authenticatedJson<{ orderNo: string }>('/orders/' + encodeURIComponent(detail.orderId), { signal }),
      ]);
      return {
        id: summary.id, detail,
        receiptNo: dashboard?.receiptNo ?? receipt?.receiptNo ?? '',
        orderNo: dashboard?.orderNo ?? order?.orderNo ?? '',
        held: detail.stockState === 'held' ? detail.actualRevisions.at(-1)?.lines.reduce((sum, line) => sum + line.cartons, 0) ?? null : 0,
        released: detail.stockState === 'posted' ? null : detail.stockState === 'released'
          ? receipt?.stockMovements.reduce((sum, line) => sum + line.cartons, 0) ?? null : 0,
        openIssues: detail.issues.filter(issue => issue.status !== 'resolved').length,
      };
    })),
  });
}

export type ReviewRow = NonNullable<ReturnType<typeof useReviewRows>['data']>[number] & { dashboard: DashboardReview | null };

export function isDashboardReview(review: WarehouseReview | DashboardReview): review is DashboardReview {
  return 'warehouseName' in review;
}

export function useOwnerReviewWarehouses() {
  const { session } = useSession();
  const userId = session?.user.id;
  const assigned = useQuery({
    queryKey: ['receipt-review-memberships', ...useReviewIdentity()],
    enabled: session?.user.role === 'owner',
    queryFn: () => getManagedUser(userId!),
    refetchInterval: 30_000,
  });
  const warehouses = useAssignmentWarehouses();
  return { assigned, warehouses, options: warehouses.data?.warehouses.filter(warehouse => assigned.data?.warehouseIds.includes(warehouse.id)) ?? [] };
}

export function reassignReceiptReview(warehouseId: string, reviewId: string, command: {
  assigneeId: string | null; expectedRevision: number; clientOperationId: string;
}) {
  return authenticatedJson<{ id: string; revision: number; status: ReviewStatus }>(
    endpoint(warehouseId) + '/' + encodeURIComponent(reviewId) + '/reassign', { method: 'POST', json: command },
  );
}

export { receiptReviewPath } from './review-paths';

export function useReceiptReview(warehouseId: string | undefined, id: string) {
  return useQuery({
    queryKey: ['receipt-review-detail', ...useReviewIdentity(), warehouseId, id],
    enabled: Boolean(warehouseId && id), refetchInterval: 15_000,
    queryFn: ({ signal }) => getReceiptReview(warehouseId!, id, signal),
  });
}

export function useRefreshReviews() {
  const [tenantId, userId] = useReviewIdentity();
  const cache = useQueryClient();
  return useCallback(() => Promise.all(['receipt-reviews', 'receipt-review-dashboard', 'receipt-review-rows', 'receipt-review-detail',
    'receipt-files', 'findings', 'receiving-queue'].map(resource => cache.invalidateQueries({ queryKey: [resource, tenantId, userId] }))), [cache, tenantId, userId]);
}

export type IdentityCommand = {
  expectedRevision: number; clientOperationId: string; receiptLineId: string;
  productId?: string | null; newProduct?: { nameAr: string; nameEn: string; nameCn: string; modelNo: string; sku: string };
  disposition: 'accepted' | 'held'; note: string;
};

export function identifyReceiptProduct(review: ReceiptReview, command: IdentityCommand) {
  return authenticatedJson<{ id: string; revision: number; status: ReviewStatus }>(
    endpoint(review.warehouseId) + '/' + encodeURIComponent(review.id) + '/identify', { method: 'POST', json: command },
  );
}

export function sendReviewCommand(warehouseId: string, reviewId: string, action: 'view' | 'return' | 'resolve', command: {
  expectedRevision: number; clientOperationId: string; issueId?: string; receiptLineId?: string; note?: string; requiredEvidence?: EvidencePurpose[];
}) {
  return authenticatedJson<{ id: string; revision: number; status: ReviewStatus }>(
    endpoint(warehouseId) + '/' + encodeURIComponent(reviewId) + '/' + action, { method: 'POST', json: command },
  );
}

export function confirmReceiptCustomer(review: ReceiptReview, command: {
  customerId: string; expectedRevision: number; clientOperationId: string;
}) {
  return authenticatedJson(endpoint(review.warehouseId) + '/' + encodeURIComponent(review.id) + '/confirm-customer', {
    method: 'POST', json: command,
  });
}
