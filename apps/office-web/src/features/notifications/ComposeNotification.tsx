import { Send } from 'lucide-react';
import { useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { useWorkspace } from '../../app/workspace-preferences';
import { OfficeDialog } from '../../shared/ui/OfficeDialog';
import { useNotificationAction, useNotificationRecipients } from './inbox-api';
import styles from './Notifications.module.css';

export function ComposeNotification({ onClose, onSent }: { onClose: () => void; onSent: () => void }) {
  const { t } = useTranslation();
  const workspace = useWorkspace();
  const warehouses = workspace.data?.warehouses ?? [];
  const [selectedWarehouse, setWarehouse] = useState('');
  const warehouseId = selectedWarehouse || workspace.data?.defaultWarehouseId || warehouses[0]?.id || '';
  const [recipientId, setRecipient] = useState('');
  const recipients = useNotificationRecipients(warehouseId);
  const availableRecipient = recipients.data?.items.some(item => item.id === recipientId);
  const operation = useRef<{ signature: string; id: string }>(undefined);
  const action = useNotificationAction();

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (action.isPending || !availableRecipient) return;
    const fields = new FormData(event.currentTarget);
    const subject = String(fields.get('subject') ?? '').trim();
    const message = String(fields.get('message') ?? '').trim();
    if (!subject || !message) {
      const field = event.currentTarget.elements.namedItem(subject ? 'message' : 'subject') as HTMLInputElement | HTMLTextAreaElement;
      field.setCustomValidity(t('requiredValue'));
      field.reportValidity();
      return;
    }
    const body = { warehouseId, recipientId, subject, message };
    const signature = JSON.stringify(body);
    if (signature !== operation.current?.signature) operation.current = { signature, id: crypto.randomUUID() };
    action.mutate({ kind: 'send', body: { ...body, clientOperationId: operation.current.id } }, { onSuccess: onSent });
  }

  return <OfficeDialog title={t('staffSendNotification')} icon={Send} onClose={onClose} busy={action.isPending}>
    <form onSubmit={submit}>
      <div className={'office-dialog-body ' + styles.form}>
        <label>{t('reviewWarehouse')}
          <select className="text-input" name="warehouse" value={warehouseId} disabled={action.isPending || workspace.isPending}
            onChange={event => { setWarehouse(event.target.value); setRecipient(''); }}>
            {!warehouses.length && <option value="">{t('warehouseUnavailable')}</option>}
            {warehouses.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
          </select>
        </label>
        <label>{t('staffRecipient')}
          <select className="text-input" name="recipient" required value={recipientId} disabled={action.isPending || recipients.isPending}
            onChange={event => setRecipient(event.target.value)}>
            <option value="">{t('staffSelectRecipient')}</option>
            {recipients.data?.items.map(item => <option key={item.id} value={item.id}>{item.name} · {t(item.role)}</option>)}
          </select>
        </label>
        {recipients.isSuccess && !recipients.data.items.length && <p className="muted-text">{t('staffNoRecipients')}</p>}
        {(recipients.isError || workspace.isError) && <p role="alert" className="field-error">{t('loadFailed')}</p>}
        <label>{t('staffSubject')}<input className="text-input" name="subject" required maxLength={100}
          disabled={action.isPending} onInput={event => event.currentTarget.setCustomValidity('')} /></label>
        <label>{t('staffMessage')}<textarea className="text-input" name="message" rows={4} required maxLength={500}
          disabled={action.isPending} onInput={event => event.currentTarget.setCustomValidity('')} /></label>
        {action.isError && <p className="field-error" role="alert">{t('staffActionFailed')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button className="button" type="button" disabled={action.isPending} onClick={onClose}>{t('cancel')}</button>
        <button className="button button-primary" type="submit" disabled={action.isPending || !availableRecipient}>
          {t(action.isPending ? 'saving' : 'staffSendNotification')}
        </button>
      </div>
    </form>
  </OfficeDialog>;
}
