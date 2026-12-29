import { useQueryClient } from '@tanstack/react-query';
import { CheckCircle2 } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { RecordState } from '../../../shared/ui/RecordState';
import { useApprovalDocuments, useApprovalSnapshot } from './approval-api';
import { reportDefinitions } from '../../reports/report-types';
import { useExportHistory } from '../../reports/exports-api';
import { ExportDocument } from '../../reports/components/ExportDocuments';
import { DocumentSharing } from '../../reports/components/DocumentSharing';
import { WhatsAppDelivery } from './WhatsAppDelivery';
import type { ReceiptReview } from './review-api';
import styles from './ReceiptApproval.module.css';

export function ApprovedDelivery({ review, scope, remaining, active }: {
  review: ReceiptReview; scope: WarehouseScope; remaining: number | null; active: boolean;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const cache = useQueryClient();
  const snapshot = useApprovalSnapshot(scope, review, active);
  const { voucher, delivery } = useApprovalDocuments(scope, review, active);
  const exports = useExportHistory(scope, active);
  if (snapshot.isError) return <RecordState state="error" action={() => { void snapshot.refetch(); }} />;
  if (!snapshot.data) return <RecordState state="loading" />;

  const approved = snapshot.data;
  const direct = review.source === 'customer_delivery';
  const approver = review.history.filter(row => row.action === 'approved' && row.actorId === approved.approvedBy).at(-1);
  const excelKinds = direct ? ['approved_receipt', 'customer_delivery_excel'] as const : ['approved_receipt'] as const;
  const denied = (error: unknown) => error instanceof ApiError && [401, 403].includes(error.status);
  const voucherMissing = voucher.error instanceof ApiError && voucher.error.status === 404;
  const amount = approved.pricing;
  return <div className={styles.stack}>
    <div className={styles.success} role="status"><CheckCircle2 size={19} aria-hidden="true" /><div>
      <strong>{t('approvalReleased')}</strong><p>{t('approvalCartonsReleased', { cartons: format.quantity(approved.totals.cartons), warehouse: scope.active.warehouse?.name })}</p>
    </div></div>
    <div className={styles.columns + ' ' + styles.approvedColumns}>
      <div className={styles.stack}>
        <section className={styles.panel + ' ' + styles.approvedPanel}>
          <div className={styles.heading}><h2>{t('approvalApprovedDelivery')}</h2>{remaining !== null && remaining > 0 && <span className={styles.pill}>{t('approvalPartial')}</span>}</div>
          <DeliveryTotals cartons={approved.totals.cartons} units={approved.totals.units}
            cbm={approved.totals.cbm === null ? null : Number(approved.totals.cbm)} />
          <dl className={'record-details ' + styles.details}>
            <div><dt>{t('approvalApprovedBy')}</dt><dd><bdi>{approver?.actorName || t('reviewActor_reviewer')}</bdi></dd></div>
            <div><dt>{t('approvalApprovedAt')}</dt><dd>{format.dateTime(approved.approvedAt)}</dd></div>
            {remaining !== null && <div className={styles.balance}><dt>{t('approvalOrderBalance')}</dt><dd>{t('approvalPiecesOpen', { pieces: format.quantity(remaining) })}</dd></div>}
          </dl>
        </section>
        <section className={styles.panel + ' ' + styles.approvedPanel}>
          <div className={styles.heading}><h2>{t('approvalApprovedCharges')}</h2><span className={styles.pill}>{t('approvalPrice_' + amount.decision)}</span></div>
          <dl className={'record-details ' + styles.details}>
            <div><dt>{t('approvalRate')}</dt><dd><bdi>{amount.ratePerCbm === null ? '' : amount.currency + ' ' + amount.ratePerCbm.replace(/(\.\d{2}.*?)0+$/, '$1')}</bdi></dd></div>
            <div><dt>{t('approvalTotalCost')}</dt><dd><bdi>{amount.totalCost === null ? '' : amount.currency + ' ' + amount.totalCost}</bdi></dd></div>
          </dl>
        </section>
      </div>
      <div className={styles.stack}>
        <section className={styles.panel + ' ' + styles.approvedPanel}>
          <h2>{t('documentApprovedReceipt')}</h2>
          <ExportDocument scope={scope} kind="receipt_voucher" recordId={review.receiptId} title={t('approvalVoucher')}
            reference={approved.receiptNo} job={voucher.isError ? undefined : voucher.data} loading={voucher.isPending} primaryDownload
            unavailable={voucher.isError && !voucherMissing}
            reload={voucher.isError && !voucherMissing && !denied(voucher.error) ? () => { void voucher.refetch(); } : undefined}
            layout={({ details, actions, feedback, job }) => <div className={styles.voucher}>
              {details}
              {active && job ? <DocumentSharing scope={scope} kind="receipt" recordId={review.receiptId} reference={approved.receiptNo}
                job={job} number={approved.whatsAppNumber} email={approved.customerEmail} customerDelivery={direct} documentActions={actions} /> : actions}
              {feedback}
            </div>} />
          {excelKinds.map(kind => <ExportDocument key={kind} scope={scope} kind={kind} recordId={review.receiptId}
            title={t(reportDefinitions[kind].label)}
            job={exports.isError ? undefined : exports.data?.exports.find(job => job.kind === kind && job.filters.receiptId === review.receiptId)}
            loading={exports.isPending} unavailable={exports.isError}
            reload={exports.isError && !denied(exports.error) ? () => { void exports.refetch(); } : undefined} />)}
        </section>
        {active && !direct && approved.whatsAppNumber && <WhatsAppDelivery review={review} customer={approved.customerName} number={approved.whatsAppNumber}
          receiptNo={approved.receiptNo} query={delivery}
          update={status => cache.setQueryData(scope.queryKey('receipt-approval-delivery', review.receiptId), status)} />}
      </div>
    </div>
  </div>;
}

export function DeliveryTotals({ cartons, units, cbm }: { cartons: number; units: number | null; cbm: number | null }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  return <dl className={'record-details ' + styles.totals}>
    <div><dt>{t('cartons')}</dt><dd>{format.quantity(cartons)}</dd></div>
    <div><dt>{t('approvalPieces')}</dt><dd>{format.quantity(units)}</dd></div>
    <div><dt>{t('volume')}</dt><dd>{cbm === null ? '—' : format.volume(cbm) + ' m³'}</dd></div>
  </dl>;
}
