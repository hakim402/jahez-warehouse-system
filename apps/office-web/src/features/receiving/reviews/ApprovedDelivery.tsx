import { CheckCircle2 } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { RecordState } from '../../../shared/ui/RecordState';
import { useApprovalDocuments, useApprovalSnapshot } from './approval-api';
import { ApprovalConsent } from './ApprovalConsent';
import type { ReceiptReview } from './review-api';
import styles from './ReceiptApproval.module.css';

export function ApprovedDelivery({ review, scope, remaining, canRecord, active }: {
  review: ReceiptReview; scope: WarehouseScope; remaining: number | null; canRecord: boolean; active: boolean;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const snapshot = useApprovalSnapshot(scope, review, active);
  const { voucher, delivery } = useApprovalDocuments(scope, review, active);
  if (snapshot.isError) return <RecordState state="error" action={() => { void snapshot.refetch(); }} />;
  if (!snapshot.data) return <RecordState state="loading" />;

  const approved = snapshot.data;
  const approver = review.history.filter(row => row.action === 'approved' && row.actorId === approved.approvedBy).at(-1);
  const message = delivery.data;
  const deliveryState = message?.hold ? 'held' : message?.status ?? (delivery.isError ? 'unavailable' : 'loading');
  const reason = message?.hold ?? (message?.status === 'queued' && !message.sendingEnabled ? 'sending_disabled' : undefined);
  const voucherState = voucher.data?.status ?? (voucher.error instanceof ApiError && voucher.error.status === 404
    ? 'unavailable' : voucher.isError ? 'unavailable' : 'loading');
  const amount = approved.pricing;
  return <div className={styles.stack}>
    <div className={styles.success} role="status"><CheckCircle2 size={19} aria-hidden="true" /><div>
      <strong>{t('approvalReleased')}</strong><p>{t('approvalCartonsReleased', { cartons: format.quantity(approved.totals.cartons), warehouse: scope.active.warehouse?.name })}</p>
    </div></div>
    <div className={styles.columns}>
      <div className={styles.stack}>
        <section className={'surface workspace-panel ' + styles.panel}>
          <div className={styles.heading}><h2>{t('approvalApprovedDelivery')}</h2>{remaining !== null && remaining > 0 && <span className={styles.pill}>{t('approvalPartial')}</span>}</div>
          <DeliveryTotals cartons={approved.totals.cartons} units={approved.totals.units}
            cbm={approved.totals.cbm === null ? null : Number(approved.totals.cbm)} />
          <dl className={'record-details ' + styles.details}>
            <div><dt>{t('approvalApprovedBy')}</dt><dd><bdi>{approver?.actorName || t('reviewActor_reviewer')}</bdi></dd></div>
            <div><dt>{t('approvalApprovedAt')}</dt><dd>{format.dateTime(approved.approvedAt)}</dd></div>
            {remaining !== null && <div><dt>{t('approvalOrderBalance')}</dt><dd>{t('approvalPiecesOpen', { pieces: format.quantity(remaining) })}</dd></div>}
          </dl>
        </section>
        <section className={'surface workspace-panel ' + styles.panel}>
          <div className={styles.heading}><h2>{t('approvalApprovedCharges')}</h2><span className={styles.pill}>{t('approvalPrice_' + amount.decision)}</span></div>
          <dl className={'record-details ' + styles.details}>
            <div><dt>{t('approvalRate')}</dt><dd><bdi>{amount.ratePerCbm === null ? '' : amount.currency + ' ' + amount.ratePerCbm}</bdi></dd></div>
            <div><dt>{t('approvalTotalCost')}</dt><dd><bdi>{amount.totalCost === null ? '' : amount.currency + ' ' + amount.totalCost}</bdi></dd></div>
          </dl>
        </section>
      </div>
      <div className={styles.stack}>
        <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('approvalVoucherDelivery')}</h2>
          <div className={styles.details}>
            <div className={styles.heading}><strong>{t('approvalVoucher')}</strong><span className={styles.pill}>{t('approvalVoucher_' + voucherState)}</span></div>
            <span className="secondary-line"><bdi>{approved.receiptNo}</bdi></span>
          </div>
          <div className={styles.details}>
            <div className={styles.heading}><strong>WhatsApp</strong><span data-kind={deliveryState} className={styles.pill}>{t('approvalDelivery_' + deliveryState)}</span></div>
            {reason && <p className="secondary-line">{t('approvalReason_' + reason, { defaultValue: t('approvalDelivery_held') })}</p>}
          </div>
        </section>
        {canRecord && <ApprovalConsent review={review} number={approved.whatsAppNumber} customer={approved.customerName}
          active={active} canRecord onSaved={() => { void delivery.refetch(); }} />}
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
