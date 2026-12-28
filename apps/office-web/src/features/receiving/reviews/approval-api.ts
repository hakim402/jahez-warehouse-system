import { useQuery, useQueryClient } from '@tanstack/react-query';
import { ApiError } from '../../../api/client';
import { authenticatedJson } from '../../../app/session';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import type { ExportJob, ExportStatus } from '../../reports/report-types';
import { useRefreshReviews, type ActualReviewLine, type ReceiptReview, type ReviewStatus } from './review-api';

export const approvalRate = /^\d{1,9}(\.\d{1,4})?$/;
export const approvalCurrencies = Intl.supportedValuesOf('currency');

export type VoucherContact = {
  customerName: string; customerEmail?: string | null; whatsAppNumber: string; sender: string; recipient: string;
  receivingArea: string; shippingMark: string; customerNotes: string;
};
export type ApprovalInput = VoucherContact & {
  lineDetails?: { receiptLineId: string; description?: string; customerNote?: string }[];
  pricing: { decision: 'unpriced' } | { decision: 'priced'; currency: string; ratePerCbm: string };
};
export type ApprovalCommand = { expectedRevision: number; clientOperationId: string; approval: ApprovalInput };
type ApprovalSnapshot = Omit<VoucherContact, 'customerNotes'> & {
  receiptNo: string; approvedBy: string; approvedAt: string; customerNotes: string | null;
  totals: { cartons: number; units: number | null; cbm: string | null };
  pricing: { decision: 'unpriced' | 'priced'; currency: string | null; ratePerCbm: string | null; totalCost: string | null };
};
export type Consent = 'opted_in' | 'consent_missing' | 'consent_withdrawn';
export type DeliveryStatus = {
  status: 'queued' | 'held' | 'accepted' | 'delivered' | 'failed' | 'uncertain';
  hold: string | null; reason: string | null; consent: Consent; sendingEnabled: boolean; voucherStatus: ExportStatus;
};

type ReviewIdentity = Pick<ReceiptReview, 'warehouseId' | 'id' | 'receiptId' | 'source'>;

function warehousePath(warehouse: string) {
  return '/warehouses/' + encodeURIComponent(warehouse);
}

function reviewPath(review: ReviewIdentity) {
  return warehousePath(review.warehouseId) + '/receipt-reviews/' + encodeURIComponent(review.id);
}

export function approveReceipt(review: ReviewIdentity, command: ApprovalCommand) {
  return authenticatedJson<{ id: string; revision: number; status: ReviewStatus }>(reviewPath(review) + '/approve', { method: 'POST', json: command });
}

export function getApprovalConsent(review: ReviewIdentity, number: string, signal: AbortSignal) {
  return authenticatedJson<{ consent: Consent }>(reviewPath(review) + '/whatsapp-consent/lookup', { method: 'POST', json: { number }, signal });
}

export function saveApprovalConsent(review: ReviewIdentity, number: string, optedIn: boolean, evidenceRef: string) {
  return authenticatedJson<{ consent: Consent }>(reviewPath(review) + '/whatsapp-consent', { method: 'PUT', json: { number, optedIn, evidenceRef } });
}

export function useApprovalSnapshot(scope: WarehouseScope, review: ReviewIdentity, enabled: boolean) {
  return useQuery({
    queryKey: scope.queryKey('receipt-approval', review.id),
    enabled, staleTime: Infinity,
    queryFn: ({ signal }) => authenticatedJson<ApprovalSnapshot>(reviewPath(review) + '/approval', { signal }),
  });
}

export function useApprovalDocuments(scope: WarehouseScope, review: ReviewIdentity, enabled: boolean) {
  const receiptId = encodeURIComponent(review.receiptId);
  const voucher = useQuery({
    queryKey: scope.queryKey('receipt-approval-voucher', review.receiptId),
    enabled,
    queryFn: ({ signal }) => authenticatedJson<ExportJob>(
      '/exports/receipt-voucher/' + receiptId + '?' + new URLSearchParams({ warehouseId: review.warehouseId }), { signal }),
    refetchInterval: ({ state }) => isUnavailable(state.error) || state.data?.status === 'completed' || state.data?.status === 'failed' ? false : 3_000,
  });
  const delivery = useQuery({
    queryKey: scope.queryKey('receipt-approval-delivery', review.receiptId),
    enabled: enabled && review.source !== 'customer_delivery',
    queryFn: ({ signal }) => authenticatedJson<DeliveryStatus>(
      warehousePath(review.warehouseId) + '/receipts/' + receiptId + '/whatsapp', { signal }),
    refetchInterval: ({ state }) => isUnavailable(state.error) || state.data?.status === 'delivered' ? false : 5_000,
  });
  return { voucher, delivery };
}

function isUnavailable(error: unknown) {
  return error instanceof ApiError && [401, 403, 404].includes(error.status);
}

export function recoverWhatsApp(review: ReviewIdentity, command: { action: 'retry' } | { action: 'reconcile_not_accepted'; evidenceRef: string }) {
  return authenticatedJson<DeliveryStatus>(
    warehousePath(review.warehouseId) + '/receipts/' + encodeURIComponent(review.receiptId) + '/whatsapp/recover',
    { method: 'POST', json: command },
  );
}

export function documentedReference(value: string) {
  return /^[a-zA-Z0-9_.:/-]{1,120}$/.test(value) && !/^\+?[\d-]{7,}$/.test(value);
}

export function useRefreshAfterApproval(scope: WarehouseScope, review: ReviewIdentity & { orderId: string | null }) {
  const cache = useQueryClient();
  const refreshReviews = useRefreshReviews();
  return () => Promise.all([
    refreshReviews(),
    ...['orders', 'warehouse-data', 'stock-lots', 'dashboard-history', 'exports'].map(resource =>
      cache.invalidateQueries({ queryKey: scope.queryKey(resource) })),
    ...(review.orderId ? [cache.invalidateQueries({ queryKey: scope.queryKey('order', review.orderId) })] : []),
    cache.invalidateQueries({ queryKey: scope.queryKey('receipt', review.receiptId) }),
  ]);
}

export function deliveryTotals(lines: ActualReviewLine[]) {
  const sumKnown = (field: 'cbm' | 'totalUnits') =>
    lines.length && lines.every(line => line[field] != null) ? lines.reduce((sum, line) => sum + (line[field] ?? 0), 0) : null;
  return { cartons: lines.reduce((sum, line) => sum + line.cartons, 0), units: sumKnown('totalUnits'), cbm: sumKnown('cbm') };
}
