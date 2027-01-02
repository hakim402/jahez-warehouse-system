export type ReportFilters = Partial<Record<'status' | 'from' | 'to' | 'customerId' | 'supplierId' | 'orderId' | 'receiptId' | 'expenseId', string>>;

export const reportDefinitions = {
  bulk_customer_deliveries: { label: 'reviewDeliveryCustomer', fields: ['from', 'to', 'customerId', 'status'] },
  goods_received: { label: 'reportReceived', fields: ['from', 'to', 'customerId', 'supplierId'] },
  goods_dispatched: { label: 'reportDispatched', fields: ['from', 'to', 'customerId'] },
  inventory: { label: 'reportInventory', fields: ['customerId', 'supplierId'] },
  stock_movements: { label: 'reportMovements', fields: ['from', 'to', 'customerId', 'supplierId'] },
  order_vs_received: { label: 'reportComparison', fields: ['from', 'to', 'customerId', 'supplierId', 'orderId'] },
  order_expenses_pdf: { label: 'orderExpenseInvoices', fields: ['orderId'] },
  expense_pdf: { label: 'documentExpensePdf', fields: ['expenseId'] },
  expenses: { label: 'expenses', fields: ['from', 'to', 'customerId', 'orderId'] },
  purchase_order: { label: 'reportOrderExcel', fields: ['orderId'] },
  purchase_order_pdf: { label: 'documentOrderPdf', fields: ['orderId'] },
  approved_receipt: { label: 'reportApprovedExcel', fields: ['receiptId'] },
  customer_delivery_excel: { label: 'reportCustomerDeliveryExcel', fields: ['receiptId'] },
  receipt_voucher: { label: 'approvalVoucher', fields: ['receiptId'] },
} as const satisfies Record<string, { label: string; fields: readonly (keyof ReportFilters)[] }>;

export type ReportKind = keyof typeof reportDefinitions;
export const reportKinds = (Object.keys(reportDefinitions) as ReportKind[]).filter(kind => kind !== 'order_expenses_pdf');
export const builderReportKinds = reportKinds.filter(kind => kind !== 'receipt_voucher' && kind !== 'customer_delivery_excel' && kind !== 'purchase_order_pdf' && kind !== 'expense_pdf');
export const exportStatuses = ['queued', 'processing', 'completed', 'failed'] as const;
export type ExportStatus = typeof exportStatuses[number];

export type ExportJob = {
  expenseCount?: number;
  expenseVersion?: number | null;
  expensePdfLayoutVersion?: number | null;
  id: string;
  warehouseId: string;
  kind: ReportKind;
  filters: ReportFilters;
  status: ExportStatus;
  createdAt: string;
  fileName: string | null;
};

export function reportFilters(kind: ReportKind, draft: ReportFilters): ReportFilters {
  const fields: readonly (keyof ReportFilters)[] = reportDefinitions[kind].fields;
  return Object.fromEntries(fields.flatMap(field => draft[field] ? [[field, draft[field]]] : []));
}
