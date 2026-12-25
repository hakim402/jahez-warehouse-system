import { BadRequestException, ConflictException, NotFoundException } from '@nestjs/common';
import { PoolClient } from 'pg';

interface ReceivableOrder {
  id: string;
  status: string;
  customer_id: string;
  supplier_id: string;
}

export interface OrderLineBalance {
  id: string;
  product_id: string;
  qty: number;
  qty_per_carton: number;
  pending_cartons: string;
  pending_units: string;
  approved_cartons: string;
  approved_units: string;
}

interface ShipmentLine {
  orderLineId: string | null;
  productId: string | null;
  unexpectedKind?: 'wrong' | 'additional';
  cartons: number;
  qty: number | null;
}

export const MAX_RECEIPT_QUANTITY = 2_147_483_647;

export async function lockReceivingOrder(client: PoolClient, orderId: string, warehouseId: string) {
  const { rows: [order] } = await client.query<ReceivableOrder>(
    'SELECT * FROM receiving_lock_order($1, $2)', [orderId, warehouseId],
  );
  if (!order) throw new NotFoundException('Order not found');
  if (!['ready', 'partly_received', 'received'].includes(order.status)) {
    throw new BadRequestException('Order is not open for receiving');
  }
  return order;
}

export async function refreshReceivingOrder(client: PoolClient, orderId: string, warehouseId: string) {
  const { rows: [result] } = await client.query<{ status: string | null }>(
    'SELECT receiving_refresh_order_status($1, $2) AS status', [orderId, warehouseId],
  );
  if (!result?.status) throw new ConflictException('Order is no longer open for receiving');
  return result.status;
}

export function checkReceiptBalance(lines: ShipmentLine[], orderLines: Map<string, OrderLineBalance>) {
  const proposed = new Map<string, number>();
  for (const line of lines) {
    const expected = line.orderLineId ? orderLines.get(line.orderLineId) : undefined;
    if (!line.unexpectedKind && expected?.product_id === line.productId && line.qty !== null) {
      proposed.set(expected.id, (proposed.get(expected.id) ?? 0) + line.qty);
    }
  }

  for (const [id, units] of proposed) {
    const line = orderLines.get(id)!;
    const pending = Number(line.pending_units);
    const available = Math.max(0, line.qty - Number(line.approved_units) - pending);
    // An over-delivery can enter review when it does not overlap another held delivery.
    if (available === 0 || (pending > 0 && units > available)) {
      throw new ConflictException({
        code: 'ORDER_BALANCE_RESERVED', message: 'This delivery overlaps quantities already received for the order line',
        orderLineId: id, availableUnits: available, requestedUnits: units,
      });
    }
  }
}
