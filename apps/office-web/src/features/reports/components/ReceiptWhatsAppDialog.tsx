import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Download, Share } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { downloadBlob } from '../../../shared/files/download-blob';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { exportFileName, getExportFile } from '../exports-api';
import type { ExportJob } from '../report-types';
import styles from './ExportDocuments.module.css';

export function supportsPdfShare() {
  return typeof navigator.share === 'function' && typeof navigator.canShare === 'function';
}

export function ReceiptWhatsAppDialog({ scope, job, number, whatsapp, close, manualConfirmation }: {
  scope: WarehouseScope;
  job: ExportJob;
  number?: string | null;
  whatsapp?: string;
  close: () => void;
  manualConfirmation?: { pending: boolean; failed: boolean; confirmed: boolean; confirm: () => void };
}) {
  const { t } = useTranslation();
  const [sharing, setSharing] = useState(false);
  const [handledPdf, setHandledPdf] = useState(false);
  const [shareError, setShareError] = useState(false);
  const pdf = useQuery({
    queryKey: scope.queryKey('export-pdf-share', job.id),
    gcTime: 0,
    refetchOnWindowFocus: false,
    queryFn: async ({ signal }) => {
      const blob = await getExportFile(job, signal);
      if (blob.type !== 'application/pdf' || !blob.size) throw new Error('Voucher PDF unavailable');
      return new File([blob], exportFileName(job), { type: blob.type });
    },
  });
  const file = pdf.isError ? undefined : pdf.data;
  const canShare = file && supportsPdfShare() && navigator.canShare({ files: [file] });

  async function sharePdf() {
    if (!file || !canShare || sharing) return;
    setSharing(true);
    setShareError(false);
    try { await navigator.share({ files: [file] }); setHandledPdf(true); }
    catch (error) {
      if (!(error instanceof DOMException && error.name === 'AbortError')) setShareError(true);
    } finally {
      setSharing(false);
    }
  }

  return <OfficeDialog title={t(whatsapp ? 'shareWhatsApp' : 'documentSharePdf')} className={styles.sharingDialog} onClose={close}>
    <div className="office-dialog-body">
      {whatsapp && <p><bdi>{number}</bdi></p>}
      {pdf.isPending && <p role="status">{t('documentPreparingPdf')}</p>}
      {pdf.isError && <p className="field-error" role="alert">{t('documentDownloadError')}</p>}
      {file && <p className="muted-text">{t(canShare ? 'documentSharePdfHelp' : 'documentManualPdfHelp')}</p>}
      {shareError && <p className="field-error" role="alert">{t('documentSharePdfError')}</p>}
    </div>
    <div className="office-dialog-actions">
      {pdf.isError && <button type="button" className="button button-primary" disabled={pdf.isFetching}
        onClick={() => void pdf.refetch()}>{t('retry')}</button>}
      {file && whatsapp && <a className={'button' + (canShare ? '' : ' button-primary')} href={whatsapp}
        target="_blank" rel="noopener noreferrer" onClick={() => { downloadBlob(file, file.name); setHandledPdf(true); }}>
        <Download size={16} aria-hidden="true" />{t('documentDownloadPdfOpenWhatsApp')}
      </a>}
      {file && !whatsapp && <button type="button" className="button" onClick={() => { downloadBlob(file, file.name); setHandledPdf(true); }}>
        <Download size={16} aria-hidden="true" />{t('documentDownloadPdf')}
      </button>}
      {canShare && <button type="button" className="button button-primary" disabled={sharing} onClick={() => void sharePdf()}>
        <Share size={16} aria-hidden="true" />{t('documentSharePdf')}
      </button>}
    </div>
    {manualConfirmation && <div className="office-dialog-body">
      <p className="secondary-line">{t(manualConfirmation.confirmed ? 'documentWhatsAppConfirmed' : 'documentWhatsAppConfirmHelp')}</p>
      {manualConfirmation.failed && <p role="alert" className="field-error">{t('documentWhatsAppConfirmError')}</p>}
      {!manualConfirmation.confirmed && <button type="button" className="button"
        disabled={!handledPdf || manualConfirmation.pending} onClick={manualConfirmation.confirm}>{t('documentWhatsAppConfirm')}</button>}
    </div>}
  </OfficeDialog>;
}
