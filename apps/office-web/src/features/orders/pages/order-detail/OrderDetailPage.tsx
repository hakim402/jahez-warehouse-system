import { OrderExpenseActions } from './OrderExpenseActions';
import { DocumentSharing } from '../../../reports/components/DocumentSharing';
import { PurchaseOrderDocument } from '../../../reports/components/ExportDocuments';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { Check, FileText, Pencil, XCircle } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link, useLocation, useParams, useSearchParams } from 'react-router';
import { ApiError } from '../../../../api/client';
import { useOfficeRecordWarehouseScope } from '../../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../../shared/format-record';
import { OfficeDialog } from '../../../../shared/ui/OfficeDialog';
import { RowMenu } from '../../../../shared/ui/RowMenu';
import { RecordState } from '../../../../shared/ui/RecordState';
import { partyName, useCatalog } from '../../../catalog/catalog-api';
import { OrderBackLink } from '../../components/OrderBackLink';
import { OrderStatusBadge } from '../../components/OrderStatusBadge';
import { OrderAmount, OrderSummary } from '../../components/OrderSummary';
import { WarehouseState } from '../../../../shared/ui/WarehouseState';
import workspace from '../../components/OrderWorkspace.module.css';
import { OrderLineItems } from './OrderLineItems';
import styles from './OrderDetailPage.module.css';
import { changeOrderStatus, useOrder, useOrderScope } from '../../order-api';

export default function OrderDetailPage() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const id = useParams().orderId ?? '';
  const scope = useOrderScope();
  const { state } = useLocation();
  const recordScope = useOfficeRecordWarehouseScope(state?.openedFromInbox === true);
  const [params] = useSearchParams();
  const requested = params.get('warehouseId');
  const wrongWarehouse = requested !== null && requested !== recordScope.warehouseId;
  const readOnly = recordScope.warehouseId !== scope.warehouseId;
  const query = useOrder(recordScope, wrongWarehouse ? '' : id);
  const catalog = useCatalog();
  const cache = useQueryClient();
  const [action, setAction] = useState<'confirm' | 'cancel'>();
  const [actionError, setActionError] = useState(false);
  const mutation = useMutation({ mutationFn: (value: 'confirm' | 'cancel') => changeOrderStatus(id, value) });

  if (!recordScope.canRead) return <WarehouseState active={recordScope.active} />;
  if (wrongWarehouse) return <><OrderBackLink /><RecordState state="error" message={t('orderUnavailable')} /></>;
  if (query.isError || catalog.isError) {
    const unavailable = query.error instanceof ApiError && [403, 404].includes(query.error.status);
    return <><OrderBackLink /><RecordState state="error" message={unavailable ? t('orderUnavailable') : undefined}
      action={unavailable ? undefined : () => {
        if (query.isError) void query.refetch();
        if (catalog.isError) void catalog.refetch();
      }} /></>;
  }
  if (!query.data || !catalog.data) return <RecordState state="loading" />;
  const order = query.data;
  const products = new Map(catalog.data.products.map((product) => [product.id, product]));
  const supplier = catalog.data.parties.find((party) => party.id === order.supplierId);
  const customer = catalog.data.parties.find((party) => party.id === order.customerId);
  const details = [
    ['supplier', partyName(supplier, format.language)], ['customer', partyName(customer, format.language)],
    ['shippingMark', customer?.shippingMark], ['orderDate', format.date(order.orderDate)],
    ['expectedDate', format.date(order.expectedDate)], ['currency', format.currencyName(order.currency)],
  ] as const;
  function choose(value: 'confirm' | 'cancel') {
    setActionError(false);
    setAction(value);
  }
  async function submitAction() {
    if (!action || mutation.isPending) return;
    setActionError(false);
    try {
      const result = await mutation.mutateAsync(action);
      cache.setQueryData(scope.detailKey(id), result);
      void cache.invalidateQueries({ queryKey: scope.listKey });
      setAction(undefined);
    } catch {
      setActionError(true);
      void query.refetch();
    }
  }

  return (
    <PurchaseOrderDocument key={JSON.stringify(recordScope.queryKey('order-excel', id))}
      scope={recordScope} orderId={order.id} primaryDownload={false} compact
      layout={workbook => <div className={styles.page}>
        <OrderBackLink />
        <div className={'workspace-heading ' + styles.heading}>
          <div className={'workspace-actions ' + styles.title}>
            <h1><bdi>{order.orderNo}</bdi></h1><OrderStatusBadge status={order.status} />
          </div>
          <div className={'workspace-actions ' + styles.actions}>
            <OrderExpenseActions key={JSON.stringify(recordScope.queryKey('order-expenses', order.id))} scope={recordScope} order={order} customerName={partyName(customer, format.language)} email={customer?.email} number={customer?.defaultWhatsAppNumber} readOnly={readOnly} />
            {!readOnly && order.status === 'draft' && <>
              <Link className="button" to={'/orders/' + encodeURIComponent(id) + '/edit'}>
                <Pencil size={15} aria-hidden="true" />{t('editDraft')}
              </Link>
              <button type="button" id="confirm-order" className="button button-primary" onClick={() => choose('confirm')}>
                <Check size={17} aria-hidden="true" />{t('confirmOrder')}
              </button>
            </>}
            {!readOnly && (order.status === 'draft' || order.status === 'ready') &&
              <RowMenu id="order-detail-actions" label={t('orderActions')}>
                <DropdownMenu.Item className="menu-item" data-danger onSelect={() => choose('cancel')}>
                  <XCircle size={16} aria-hidden="true" />{t('cancelOrder')}
                </DropdownMenu.Item>
              </RowMenu>}
          </div>
        </div>
        <div className={styles.layout}>
          <section className={['surface workspace-panel', workspace.formPanel, styles.details].join(' ')} aria-labelledby="order-details">
            <h2 id="order-details">{t('orderDetails')}</h2>
            <dl className={workspace.formGrid + ' record-details'}>{details.map(([label, value]) => (
              <div key={label}><dt>{t(label)}</dt><dd><bdi>{value || '—'}</bdi></dd></div>
            ))}</dl>
          </section>
          <aside className={styles.summaryRail}>
            <OrderSummary lineCount={order.lines.length} cartons={order.lines.reduce((sum, line) => sum + line.cartons, 0)}
              units={order.lines.reduce((sum, line) => sum + line.qty, 0)}
              deposit={<OrderAmount currency={order.currency} amount={order.deposit} />} total={order.totalAmount} currency={order.currency} />
          </aside>
          <PurchaseOrderDocument scope={recordScope} orderId={order.id} pdf primaryDownload={false} compact
            layout={pdf => <section className={'surface workspace-panel ' + styles.documents} aria-labelledby="order-documents">
              <div className={styles.documentHeading}>
                <div className={styles.documentIdentity}>
                  <span className={styles.documentIcon}><FileText size={18} aria-hidden="true" /></span>
                  <div><h2 id="order-documents">{t('orderDocuments')}</h2><p>{t('orderDocumentsCustomerHelp')}</p></div>
                </div>
                <div className={styles.documentStatuses}>{pdf.status}{workbook.status}{pdf.regenerate}</div>
              </div>
              <div className={styles.documentControls}>
                {pdf.job && order.status !== 'draft' && order.status !== 'cancelled' ?
                  <DocumentSharing key={pdf.job.id} scope={recordScope} kind="order" recordId={id} compact
                    reference={order.orderNo} job={pdf.job} number={customer?.defaultWhatsAppNumber} email={customer?.email}
                    documentActions={<div className={styles.downloadActions}>{pdf.actions}{workbook.actions}</div>} /> :
                  <div className={styles.downloadActions}>{pdf.actions}{workbook.actions}</div>}
              </div>
              {pdf.feedback}{workbook.feedback}
            </section>} />
          <OrderLineItems lines={order.lines} products={products} currency={order.currency} />
        </div>
        {!readOnly && action && <OfficeDialog title={t(action === 'confirm' ? 'confirmOrder' : 'cancelOrder')}
          onClose={() => setAction(undefined)} busy={mutation.isPending}
          returnFocus={() => document.getElementById(action === 'confirm' ? 'confirm-order' : 'order-detail-actions')}>
          <div className="office-dialog-body">
            <p>{t(action === 'confirm' ? 'confirmOrderText' : 'cancelOrderText')}</p>
            {actionError && <p className="field-error" role="alert">{t('orderActionFailed')}</p>}
          </div>
          <div className="office-dialog-actions">
            <button type="button" className="button" disabled={mutation.isPending} onClick={() => setAction(undefined)}>
              {t('goBack')}
            </button>
            <button type="button" className={'button ' + (action === 'confirm' ? 'button-primary' : 'button-danger')}
              disabled={mutation.isPending} onClick={() => void submitAction()}>
              {t(mutation.isPending ? 'saving' : action === 'confirm' ? 'confirmOrder' : 'cancelOrder')}
            </button>
          </div>
        </OfficeDialog>}
      </div>} />
  );
}
