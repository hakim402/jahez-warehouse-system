import { useState, type ReactNode } from 'react';
import { UsersRound, Warehouse } from 'lucide-react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { authenticatedJson, useSession } from '../../app/session';
import { useWarehouseScope } from '../../app/use-warehouse-scope';
import { LabeledField } from '../../shared/ui/LabeledField';
import { QueryState } from '../../shared/ui/QueryState';
import { RecordState } from '../../shared/ui/RecordState';
import { useOwnerReviewWarehouses, useRefreshReviews } from '../receiving/reviews/review-api';
import { useManagedUsers } from '../settings/settings-api';
import styles from './Notifications.module.css';

type Timing = { primaryReviewerId: string | null; unreadMinutes: number; escalationMinutes: number };
const fields = [
  ['unreadMinutes', 'staffUnreadReminder', 'staffDefaultUnread'],
  ['escalationMinutes', 'staffEscalation', 'staffDefaultEscalation'],
] as const;
const directoryFilters = { search: '', role: '', active: 'true' };

export function StaffReviewSettings() {
  const { t } = useTranslation();
  const { session } = useSession();
  const active = useWarehouseScope();
  const { assigned, warehouses, options } = useOwnerReviewWarehouses();
  const [selected, setSelected] = useState<string>();
  const warehouse = options.find(item => item.id === (selected ?? active.warehouseId))?.id ?? options[0]?.id;
  const enabled = Boolean(warehouse && session?.user.role === 'owner');
  const key = ['staff-review-settings', session?.sessionId, warehouse] as const;
  const endpoint = '/warehouses/' + encodeURIComponent(warehouse ?? '') + '/staff-review-settings';
  const query = useQuery({ queryKey: key, enabled, queryFn: ({ signal }) => authenticatedJson<Timing>(endpoint, { signal }) });
  if (session?.user.role !== 'owner') return <RecordState state="error" />;
  const warehouseSelect = <LabeledField control="custom" label={t('reviewWarehouse')}>{attrs =>
    <div className={styles.settingsPicker}>
      <Warehouse size={16} aria-hidden="true" />
      <select {...attrs} value={warehouse ?? ''} onChange={event => setSelected(event.target.value)}>
        {options.map(item => <option value={item.id} key={item.id}>{item.name}</option>)}
      </select>
    </div>}</LabeledField>;
  return <div className={styles.settingsStack}>
    <section className={'surface workspace-panel ' + styles.card}>
      <h2>{t('staffSettings')}</h2>
      <QueryState query={warehouses}><QueryState query={assigned}>
        {options.length === 0 ? <RecordState state="empty" /> : <>
          {(!query.data || !warehouse) && warehouseSelect}
          <QueryState query={query}>{query.data && warehouse && <TimingForm key={warehouse}
            initial={query.data} warehouse={warehouse} endpoint={endpoint} queryKey={key} warehouseSelect={warehouseSelect} />}
          </QueryState>
        </>}
      </QueryState></QueryState>
    </section>
    <details className={'surface workspace-panel ' + styles.card}>
      <summary>{t('staffWhen')}</summary>
      <dl className={styles.explain}>
        <div><dt>{t('staffUnreadReminder')}</dt><dd>{t('staffUnreadHelp')}</dd></div>
        <div><dt>{t('staffEscalation')}</dt><dd>{t('staffEscalationHelp')}</dd></div>
      </dl>
      <p className={styles.notice}>{t('staffViewRule')}</p>
    </details>
  </div>;
}

function TimingForm({ initial, warehouse, endpoint, queryKey, warehouseSelect }: {
  initial: Timing; warehouse: string; endpoint: string; queryKey: readonly unknown[]; warehouseSelect: ReactNode;
}) {
  const { t } = useTranslation();
  const cache = useQueryClient();
  const refresh = useRefreshReviews();
  const people = useManagedUsers(directoryFilters);
  const candidates = people.data?.pages.flatMap(page => page.users)
    .filter(user => user.active && (user.role === 'owner' || user.role === 'trader') && user.warehouseIds.includes(warehouse)) ?? [];
  const [reviewer, setReviewer] = useState(initial.primaryReviewerId ?? '');
  const [minutes, setMinutes] = useState({ unreadMinutes: String(initial.unreadMinutes), escalationMinutes: String(initial.escalationMinutes) });
  const [validate, setValidate] = useState(false);
  const [saved, setSaved] = useState(false);
  const available = !reviewer || candidates.some(candidate => candidate.id === reviewer);
  const validMinutes = (value: string) => /^[0-9]{1,5}$/.test(value) && Number(value) >= 1 && Number(value) <= 10080;
  const dirty = reviewer !== (initial.primaryReviewerId ?? '') || fields.some(([field]) => minutes[field] !== String(initial[field]));
  const save = useMutation({
    mutationFn: () => authenticatedJson<Timing>(endpoint, { method: 'PUT', json: {
      primaryReviewerId: reviewer || null, unreadMinutes: Number(minutes.unreadMinutes), escalationMinutes: Number(minutes.escalationMinutes),
    } }),
    onSuccess: result => { cache.setQueryData(queryKey, result); setSaved(true); void refresh(); },
  });

  return <form className={styles.settings} noValidate onChange={() => setSaved(false)} onSubmit={event => {
    event.preventDefault();
    setValidate(true);
    if (available && fields.every(([field]) => validMinutes(minutes[field])) && dirty && !save.isPending) save.mutate();
  }}>
    <div className={styles.paired}>
      {warehouseSelect}
      <div>
        <LabeledField control="custom" label={t('staffPrimaryReviewer')} error={validate && !available ? t('reviewUnavailable') : undefined}>
          {attrs => <div className={styles.settingsPicker}>
            <UsersRound size={16} aria-hidden="true" />
            <select {...attrs} value={reviewer} disabled={save.isPending} onChange={event => setReviewer(event.target.value)}>
              <option value="">{t('reviewUnassigned')}</option>
              {!available && <option value={reviewer} disabled>{t(people.hasNextPage || people.isPending ? 'loadingRecords' : 'reviewUnavailable')}</option>}
              {candidates.map(user => <option key={user.id} value={user.id}>{user.name} · {t(user.role)}</option>)}
            </select>
          </div>}
        </LabeledField>
        <small className={styles.settingHelp}>{t('staffReviewerHelp')}</small>
        {people.isError && <button type="button" className="button" onClick={() => void people.refetch()}>{t('retry')}</button>}
        {people.hasNextPage && <button type="button" className="button" disabled={people.isFetchingNextPage}
          onClick={() => void people.fetchNextPage()}>{t('reviewLoadMorePeople')}</button>}
      </div>
    </div>
    {!reviewer && <p className={styles.notice}>{t('staffUnassignedHelp')}</p>}
    <div className={styles.paired}>{fields.map(([field, label, help]) => <div key={field}>
      <LabeledField control="custom" label={t(label)} error={validate && !validMinutes(minutes[field]) ? t('staffTimingRange') : undefined}>
        {attrs => <input {...attrs} inputMode="numeric" maxLength={5} value={minutes[field]} disabled={save.isPending}
          onChange={event => setMinutes(values => ({ ...values, [field]: event.target.value }))} />}
      </LabeledField>
      <small className={styles.settingHelp}>{t(help)}</small>
    </div>)}</div>
    {save.isError && <p role="alert" className="field-error">{t('saveFailed')}</p>}
    {saved && <p role="status">{t('staffSettingsSaved')}</p>}
    <div className={styles.settingActions}>
      <button type="button" className="button" disabled={!dirty || save.isPending} onClick={() => {
        setReviewer(initial.primaryReviewerId ?? '');
        setMinutes({ unreadMinutes: String(initial.unreadMinutes), escalationMinutes: String(initial.escalationMinutes) });
        setSaved(false); setValidate(false); save.reset();
      }}>{t('staffDiscard')}</button>
      <button type="submit" className="button button-primary" disabled={!dirty || save.isPending}>{t(save.isPending ? 'saving' : 'staffSave')}</button>
    </div>
  </form>;
}
