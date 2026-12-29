import { BadRequestException } from '@nestjs/common';
import { approvalDetails, requestedEvidence } from './receipt-approval-input';
import { isUuid } from '../tenancy/types';
import { catalogProductFields } from '../catalog/catalog.service';

import { type DeliveryGoods, type DeliveryMeasurements, measurementBasis } from './delivery-measurements';

export const reviewActions = ['view', 'return', 'reply', 'resolve', 'reassign', 'approve', 'identify', 'confirm-customer'] as const;
export type ReviewAction = typeof reviewActions[number];

export interface ActualLine {
  receiptLineId: string;
  orderLineId: string | null;
  productId: string | null;
  unexpectedKind?: 'wrong' | 'additional';
  deliveryGoods?: DeliveryGoods | null;
  observedName?: string | null;
  disposition?: 'accepted' | 'held';
  modelNo: string | null;
  cartons: number;
  unitsPerCarton: number | null;
  totalUnits: number | null;
  totalUnitsObserved?: boolean;
  lengthCm: number | null;
  widthCm: number | null;
  heightCm: number | null;
  cbm: number | null;
  weightKg: number | null;
  condition: 'ok' | 'damaged';
  observation: string | null;
}

type LineChange = Pick<ActualLine, 'receiptLineId'> & Partial<Omit<ActualLine,
  'receiptLineId' | 'orderLineId' | 'productId' | 'cbm' | 'totalUnitsObserved' | 'deliveryGoods'>> & Partial<DeliveryMeasurements>;

export function reviewUuid(value: unknown, field: string): string {
  if (!isUuid(value)) throw new BadRequestException(`${field} must be a UUID`);
  return value.toLowerCase();
}

function reviewCommand(input: unknown, fields: string[]) {
  const body = object(input);
  const allowed = new Set(['clientOperationId', 'expectedRevision', ...fields]);
  if (Object.keys(body).some((field) => !allowed.has(field))) {
    throw new BadRequestException('Unsupported fields for this review command');
  }
  return {
    body,
    operationId: reviewUuid(body.clientOperationId, 'clientOperationId'),
  };
}

export function openReview(input: unknown) {
  const { body, operationId } = reviewCommand(input, ['receiptId', 'assigneeId']);
  if (body.expectedRevision !== 0) throw new BadRequestException('expectedRevision must be 0 when opening a review');
  return {
    operationId,
    expectedRevision: 0,
    receiptId: reviewUuid(body.receiptId, 'receiptId'),
    assigneeId: body.assigneeId == null ? null : reviewUuid(body.assigneeId, 'assigneeId'),
  };
}

export function reviewChange(value: string, input: unknown, direct: boolean) {
  if (!reviewActions.some((action) => action === value)) {
    throw new BadRequestException('Unknown receipt review action');
  }
  const action = value as ReviewAction;
  const fields = {
    view: ['issueId'],
    return: ['issueId', 'receiptLineId', 'note', 'requiredEvidence'],
    reply: ['issueId', 'note', 'lines'],
    resolve: ['issueId', 'note'],
    reassign: ['assigneeId'],
    approve: ['approval'],
    'confirm-customer': ['customerId'],
    identify: ['receiptLineId', 'productId', 'newProduct', 'disposition', 'note'],
  };
  const { body, operationId } = reviewCommand(input, fields[action]);
  const expectedRevision = positiveInteger(body.expectedRevision, 'expectedRevision');
  const issueId = action === 'reply' || action === 'resolve' || ((action === 'return' || action === 'view') && body.issueId != null)
    ? reviewUuid(body.issueId, 'issueId')
    : null;
  const note = action === 'return' || action === 'reply' || action === 'resolve' || action === 'identify'
    ? requiredNote(body.note)
    : null;
  if (action === 'reassign' && body.assigneeId === undefined) {
    throw new BadRequestException('assigneeId is required and may be null');
  }
  const assigneeId = action === 'reassign' && body.assigneeId !== null
    ? reviewUuid(body.assigneeId, 'assigneeId')
    : null;
  let identity;
  if (action === 'identify') {
    if (body.disposition !== 'accepted' && body.disposition !== 'held') throw new BadRequestException('Select an accepted or held disposition');
    const productId = body.productId == null ? null : reviewUuid(body.productId, 'productId');
    const product = body.newProduct == null ? null : object(body.newProduct);
    if (product && Object.keys(product).some(key => !['nameAr', 'nameEn', 'nameCn', 'modelNo', 'sku'].includes(key))) {
      throw new BadRequestException('Unsupported catalog product fields');
    }
    if (productId && product || body.disposition === 'accepted' && !productId && !product) {
      throw new BadRequestException('Acceptance requires exactly one actual product identity');
    }
    identity = { receiptLineId: reviewUuid(body.receiptLineId, 'receiptLineId'), productId,
      newProduct: product ? catalogProductFields(product) : null, disposition: body.disposition };
  }
  return {
    action, operationId, expectedRevision, issueId, note, assigneeId, identity,
    ...(action === 'confirm-customer' ? { customerId: reviewUuid(body.customerId, 'customerId') } : {}),
    ...(action === 'return' && body.receiptLineId != null ? { receiptLineId: reviewUuid(body.receiptLineId, 'receiptLineId') } : {}),
    lines: action === 'reply' ? lineChanges(body.lines) : [],
    ...(body.requiredEvidence === undefined ? {} : { requiredEvidence: requestedEvidence(body.requiredEvidence) }),
    ...(body.approval === undefined ? {} : { approval: approvalDetails(body.approval, direct) }),
  };
}

function lineChanges(value: unknown): LineChange[] {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.length > 250) {
    throw new BadRequestException('lines must be an array of at most 250 corrections');
  }
  const ids = new Set<string>();
  return value.map((item) => {
    const line = object(item);
    const receiptLineId = reviewUuid(line.receiptLineId, 'receiptLineId');
    if (ids.has(receiptLineId)) throw new BadRequestException('Duplicate receiptLineId');
    ids.add(receiptLineId);
    const change: LineChange = { receiptLineId };
    for (const field of ['modelNo', 'observation', 'observedName'] as const) {
      if (field in line) change[field] = line[field] === null ? null : requiredNote(line[field]);
    }
    if ('cartons' in line) change.cartons = positiveInteger(line.cartons, 'cartons');
    for (const field of ['unitsPerCarton', 'totalUnits'] as const) {
      if (field in line) change[field] = line[field] === null ? null : positiveInteger(line[field], field);
    }
    if ('cbmBasis' in line) change.cbmBasis = measurementBasis(line.cbmBasis, true);
    if ('weightBasis' in line) change.weightBasis = measurementBasis(line.weightBasis, false);
    for (const field of ['cbmValue', 'weightValue', 'lengthCm', 'widthCm', 'heightCm', 'weightKg'] as const) {
      if (!(field in line)) continue;
      const measurement = line[field];
      const max = field === 'cbmValue' ? 1_000_000 : field === 'weightValue' || field === 'weightKg' ? 1_000_000_000 : 100_000_000;
      if (measurement !== null &&
          (typeof measurement !== 'number' || !Number.isFinite(measurement) || measurement < 0 || measurement >= max)) {
        throw new BadRequestException(`${field} is outside its allowed range`);
      }
      change[field] = measurement;
    }
    if ('condition' in line) {
      if (line.condition !== 'ok' && line.condition !== 'damaged') {
        throw new BadRequestException('condition must be ok or damaged');
      }
      change.condition = line.condition;
    }
    if (Object.keys(change).length < 2 || Object.keys(line).some((field) => !(field in change))) {
      throw new BadRequestException('Each correction must contain supported fields');
    }
    return change;
  }).sort((left, right) => left.receiptLineId.localeCompare(right.receiptLineId));
}

function positiveInteger(value: unknown, field: string): number {
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 1 || value > 2_147_483_647) {
    throw new BadRequestException(`${field} must be a positive integer`);
  }
  return value;
}

function requiredNote(value: unknown): string {
  if (typeof value !== 'string' || !value.trim() || value.trim().length > 2000 || value.includes('\0')) {
    throw new BadRequestException('Review text must contain between 1 and 2000 characters');
  }
  return value.trim();
}

function object(value: unknown): Record<string, unknown> {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    throw new BadRequestException('Expected a JSON object');
  }
  return value as Record<string, unknown>;
}

export function reviewSource(value: unknown): 'customer_delivery' | 'purchase_order' | null {
  if (value === undefined) return null;
  if (value === 'customer_delivery' || value === 'purchase_order') return value;
  throw new BadRequestException('Invalid receipt review source');
}
