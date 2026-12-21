import { ClipboardList, Ellipsis, Eye, FileSearch, FileText, Pencil, ReceiptText, Trash2 } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { importDetailPath, importedRecordPath, type InvoiceImport } from '../imports-api';
import styles from '../pages/Imports.module.css';
import { useDeliveryNoteAction } from './DeliveryNoteAction';

type ActionRow = Pick<InvoiceImport, 'id' | 'sourceFileId' | 'kind' | 'committedEntityId'> & {
  status: InvoiceImport['status'] | 'uploaded' | 'attached';
};

export function ImportActions({ item, scope, name, canDelete, onPreview, onDelete }: {
  item: ActionRow;
  scope: WarehouseScope;
  name: string;
  canDelete: boolean;
  onPreview: (trigger: HTMLElement | null) => void;
  onDelete: (trigger: HTMLElement | null) => void;
}) {
  const { t } = useTranslation();
  const trigger = useRef<HTMLButtonElement>(null);
  const extract = useDeliveryNoteAction({ scope, fileId: item.sourceFileId, action: 'start' });
  const draft = item.status === 'draft';
  const committed = item.status === 'committed' && item.committedEntityId;
  const purchase = item.kind === 'purchase';
  const label = committed ? (purchase ? 'importViewOrder' : 'importViewExpense') :
    draft ? 'importEdit' : item.status === 'failed' ? 'reportViewError' : 'importViewStatus';
  const Icon = committed ? (purchase ? ClipboardList : ReceiptText) : draft ? Pencil : Eye;
  const link = committed ? importedRecordPath(item.kind, committed) : importDetailPath(item.id, scope.warehouseId!);

  return <div className={styles.rowMenu}>
    <DropdownMenu.Root>
      <DropdownMenu.Trigger type="button" id={'import-actions-' + item.id} className={'icon-button ' + styles.menuTrigger} ref={trigger}
        aria-label={t('importRowActions', { name })} disabled={extract.isPending}>
        <Ellipsis size={20} aria-hidden="true" />
      </DropdownMenu.Trigger>
      <DropdownMenu.Portal>
        <DropdownMenu.Content className={'menu-content ' + styles.menu} align="end" sideOffset={5} collisionPadding={10}>
          {item.status === 'uploaded' ? <DropdownMenu.Item className="menu-item" onSelect={() => extract.mutate()}>
            <FileSearch size={16} aria-hidden="true" />{t('deliveryNoteExtract')}
          </DropdownMenu.Item> : item.status === 'attached' ? <DropdownMenu.Item className="menu-item" onSelect={() => onPreview(trigger.current)}>
            <FileText size={16} aria-hidden="true" />{t('importPreviewInvoice')}
          </DropdownMenu.Item> : <DropdownMenu.Item asChild>
            <Link className="menu-item" to={link}><Icon size={16} aria-hidden="true" />{t(label)}</Link>
          </DropdownMenu.Item>}
          {canDelete && <>
            <DropdownMenu.Separator className={styles.menuSeparator} />
            <DropdownMenu.Item className={'menu-item ' + styles.menuDanger} onSelect={() => onDelete(trigger.current)}>
              <Trash2 size={16} aria-hidden="true" />{t('moveToTrash')}
            </DropdownMenu.Item>
          </>}
        </DropdownMenu.Content>
      </DropdownMenu.Portal>
    </DropdownMenu.Root>
    {extract.isPending && <span className="secondary-line" role="status">{t('saving')}</span>}
    {extract.isError && <p className="field-error" role="alert">{t('deliveryNoteActionError')}</p>}
  </div>;
}
