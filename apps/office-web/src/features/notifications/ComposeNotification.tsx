import { Mail, Send, UserRound, Warehouse } from 'lucide-react';
import { useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { useWorkspace } from '../../app/workspace-preferences';
import { OfficeDialog } from '../../shared/ui/OfficeDialog';
import { FilterSelect } from '../../shared/ui/FilterSelect';
import { LabeledField } from '../../shared/ui/LabeledField';
import { useNotificationAction, useNotificationRecipients } from './inbox-api';
import styles from './Notifications.module.css';

export function ComposeNotification({ initialWarehouseId, onClose, onSent }: {
  initialWarehouseId?: string;
  onClose: () => void;
  onSent: () => void;
}) {
  const { t } = useTranslation();
  const workspace = useWorkspace();
  const warehouses = workspace.data?.warehouses ?? [];
  const [selectedWarehouse, setWarehouse] = useState(initialWarehouseId ?? '');
  const warehouseId = [selectedWarehouse, workspace.data?.defaultWarehouseId].find(id =>
    warehouses.some(warehouse => warehouse.id === id)) ?? warehouses[0]?.id ?? '';
  const [recipient, setRecipient] = useState<{ warehouseId: string; id: string }>();
  const recipientId = recipient?.warehouseId === warehouseId ? recipient.id : '';
  const recipients = useNotificationRecipients(warehouseId);
  const availableRecipient = recipients.data?.items.some(item => item.id === recipientId);
  const operation = useRef<{ signature: string; id: string }>(undefined);
  const action = useNotificationAction();
  const warehouseError = workspace.isError;
  const recipientError = recipients.isError && Boolean(warehouseId);
  const unavailable = warehouseError || recipientError;

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (action.isPending || unavailable || !availableRecipient) return;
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

  return <OfficeDialog className={styles.composeDialog} title={t('staffSendNotification')} icon={Send}
    onClose={onClose} busy={action.isPending}>
    <form onSubmit={submit}>
      <div className={'office-dialog-body ' + styles.form}>
        <div className={styles.composeFields}>
          <LabeledField control="native" label={t('reviewWarehouse')} icon={Warehouse}>
            {({ id }) => <FilterSelect id={id} label={t('reviewWarehouse')} value={warehouseId}
              disabled={action.isPending || warehouseError || !warehouses.length}
              onChange={value => { setWarehouse(value); setRecipient(undefined); }}
              options={warehouses.length ? warehouses.map(item => ({ value: item.id, label: item.name })) :
                [{ value: '', label: t(workspace.isPending ? 'loadingRecords' : 'warehouseUnavailable') }]} />}
          </LabeledField>
          <LabeledField control="native" label={t('staffRecipient')} icon={UserRound}>
            {({ id }) => <FilterSelect id={id} label={t('staffRecipient')} value={availableRecipient ? recipientId : ''}
              disabled={action.isPending || unavailable || !recipients.data?.items.length}
              onChange={value => setRecipient({ warehouseId, id: value })}
              options={[
                { value: '', label: t(warehouseId && recipients.isPending ? 'loadingRecords' : 'staffSelectRecipient') },
                ...(recipients.data?.items.map(item => ({ value: item.id, label: item.name + ' · ' + t(item.role) })) ?? []),
              ]} />}
          </LabeledField>
        </div>
        {recipients.isSuccess && !recipients.data.items.length && <p role="status" className="muted-text">{t('staffNoRecipients')}</p>}
        {unavailable && <div className={styles.formError}>
          <p role="alert" className="field-error">{t('loadFailed')}</p>
          <button className="button" type="button" onClick={() => { void (warehouseError ? workspace.refetch() : recipients.refetch()); }}>
            {t('retry')}
          </button>
        </div>}
        <LabeledField label={t('staffSubject')} icon={Mail}>
          {attributes => <input {...attributes} name="subject" required maxLength={100}
            disabled={action.isPending} onInput={event => event.currentTarget.setCustomValidity('')} />}
        </LabeledField>
        <LabeledField label={t('staffMessage')}>
          {attributes => <textarea {...attributes} name="message" rows={4} required maxLength={500}
            disabled={action.isPending} onInput={event => event.currentTarget.setCustomValidity('')} />}
        </LabeledField>
        {action.isError && <p className="field-error" role="alert">{t('staffActionFailed')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button className="button" type="button" disabled={action.isPending} onClick={onClose}>{t('cancel')}</button>
        <button className="button button-primary" type="submit" disabled={action.isPending || unavailable || !availableRecipient}>
          <Send size={16} aria-hidden="true" />
          {t(action.isPending ? 'saving' : 'staffSendNotification')}
        </button>
      </div>
    </form>
  </OfficeDialog>;
}
