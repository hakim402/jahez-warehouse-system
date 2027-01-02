import { bulkDeliveries, type BulkDeliveries } from './bulk-delivery';
import { PoolClient } from 'pg';
import { ReportSheet } from './excel';
import { ReportFilters } from './filters';
import * as builders from './builders';
import { approvedReceipt, JahezWorksheet, purchaseOrder } from './jahez-workbook';

import { customerDeliveryExcel, CustomerDeliveryWorksheet } from './customer-delivery-workbook';

export type ReportKind =
  | 'bulk_customer_deliveries'
  | 'goods_received'
  | 'goods_dispatched'
  | 'inventory'
  | 'stock_movements'
  | 'order_vs_received'
  | 'expenses'
  | 'expense_pdf'
  | 'order_expenses_pdf'
  | 'purchase_order'
  | 'purchase_order_pdf'
  | 'approved_receipt'
  | 'customer_delivery_excel';

export interface ReportDefinition {
  kind: ReportKind;
  label: string;
  build?(client: PoolClient, warehouseId: string, filters: ReportFilters): Promise<ReportSheet | JahezWorksheet | CustomerDeliveryWorksheet | BulkDeliveries>;
}

export const REPORTS: Record<ReportKind, ReportDefinition> = {
  bulk_customer_deliveries: { kind: 'bulk_customer_deliveries', label: 'Customer deliveries', build: bulkDeliveries },
  goods_received: { kind: 'goods_received', label: 'Goods Received', build: builders.goodsReceived },
  goods_dispatched: { kind: 'goods_dispatched', label: 'Goods Dispatched', build: builders.goodsDispatched },
  inventory: { kind: 'inventory', label: 'Current Inventory', build: builders.inventory },
  stock_movements: { kind: 'stock_movements', label: 'Stock Movements', build: builders.stockMovements },
  order_vs_received: { kind: 'order_vs_received', label: 'Order vs Received', build: builders.orderVsReceived },
  order_expenses_pdf: { kind: 'order_expenses_pdf', label: 'Order Expense Invoices' },
  expense_pdf: { kind: 'expense_pdf', label: 'Expense PDF' },
  expenses: { kind: 'expenses', label: 'Expenses', build: builders.expenses },
  customer_delivery_excel: { kind: 'customer_delivery_excel', label: 'Customer Delivery', build: customerDeliveryExcel },
  approved_receipt: { kind: 'approved_receipt', label: 'Approved Receipt', build: approvedReceipt },
  purchase_order: { kind: 'purchase_order', label: 'Purchase Order', build: purchaseOrder },
  purchase_order_pdf: { kind: 'purchase_order_pdf', label: 'Purchase Order PDF', build: purchaseOrder },
};

export const REPORT_KINDS = Object.keys(REPORTS) as ReportKind[];

export function isReportKind(value: unknown): value is ReportKind {
  return typeof value === 'string' && Object.hasOwn(REPORTS, value);
}
