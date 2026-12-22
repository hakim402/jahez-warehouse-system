import { useState, type ReactNode } from 'react';
import { Clock, Timer, UsersRound, Warehouse } from 'lucide-react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { authenticatedJson, useSession } from '../../app/session';
import { useWarehouseScope } from '../../app/use-warehouse-scope';
import { FilterSelect } from '../../shared/ui/FilterSelect';
import { LabeledField } from '../../shared/ui/LabeledField';
import { QueryState } from '../../shared/ui/QueryState';
import { RecordState } from '../../shared/ui/RecordState';
import { useOwnerReviewWarehouses, useRefreshReviews } from '../receiving/reviews/review-api';
import { useManagedUsers } from '../settings/settings-api';
import styles from '../settings/pages/SettingsPage.module.css';

type Timing = { primaryReviewerId: string | null; unreadMinutes: number; escalationMinutes: number };
const fields = [
  ['unreadMinutes', 'staffUnreadReminder', 'staffDefaultUnread', Clock],
  ['escalationMinutes', 'staffEscalation', 'staffDefaultEscalation', Timer],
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
  const warehouseSelect = (disabled = false) => <LabeledField control="native" label={t('reviewWarehouse')} icon={Warehouse}>{attrs =>
    <FilterSelect id={attrs.id} label={t('reviewWarehouse')} value={warehouse ?? ''} disabled={disabled}
      onChange={setSelected} options={options.map(item => ({ value: item.id, label: item.name }))} />
  }</LabeledField>;
  return <section className="surface" aria-labelledby="receiving-notifications-heading">
    <div className={styles.securityHeading}>
      <h2 id="receiving-notifications-heading" className="panel-heading">{t('staffSettings')}</h2>
    </div>
    <QueryState query={warehouses}><QueryState query={assigned}>
      {options.length === 0 ? <RecordState state="empty" /> : <>
        {(!query.data || !warehouse) && <div className={styles.workspaceForm}>{warehouseSelect()}</div>}
        <QueryState query={query}>{query.data && warehouse && <TimingForm key={warehouse}
          initial={query.data} warehouse={warehouse} endpoint={endpoint} queryKey={key} warehouseSelect={warehouseSelect} />}
        </QueryState>
      </>}
    </QueryState></QueryState>
  </section>;
}

function TimingForm({ initial, warehouse, endpoint, queryKey, warehouseSelect }: {
  initial: Timing; warehouse: string; endpoint: string; queryKey: readonly unknown[]; warehouseSelect: (disabled?: boolean) => ReactNode;
}) {
  const { t } = useTranslation();
  const cache = useQueryClient();
  const refresh = useRefreshReviews();
  const people = useManagedUsers(directoryFilters);
  const candidates = people.data?.pages.flatMap(page => page.users)
    .filter(user => user.active && (user.role === 'owner' || user.role === 'trader') && user.warehouseIds.includes(warehouse)) ?? [];
  const reviewerLabels = candidates.map(user => user.name + ' · ' + t(user.role));
  const reviewerOptions = candidates.map((user, index) => {
    const label = reviewerLabels[index];
    return { value: user.id, label: reviewerLabels.indexOf(label) === reviewerLabels.lastIndexOf(label) ? label : label + ' · ' + user.phone };
  });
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

  return <form className={styles.workspaceForm} noValidate onChange={() => setSaved(false)} onSubmit={event => {
    event.preventDefault();
    setValidate(true);
    if (available && fields.every(([field]) => validMinutes(minutes[field])) && dirty && !save.isPending) save.mutate();
  }}>
    <div className={styles.workspaceFields}>
      {warehouseSelect(save.isPending)}
      <div>
        <LabeledField control="native" label={t('staffPrimaryReviewer')} icon={UsersRound}
          hint={t('staffReviewerHelp')} error={validate && !available ? t('reviewUnavailable') : undefined}>
          {attrs => <FilterSelect id={attrs.id} label={t('staffPrimaryReviewer')} value={reviewer} disabled={save.isPending}
            aria-describedby={attrs['aria-describedby']} aria-invalid={attrs['aria-invalid']}
            onChange={value => { setReviewer(value); setSaved(false); }}
            options={[
              { value: '', label: t('reviewUnassigned') },
              ...(!available ? [{ value: reviewer, disabled: true, label: t(people.hasNextPage || people.isPending ? 'loadingRecords' : 'reviewUnavailable') }] : []),
              ...reviewerOptions,
            ]} />}
        </LabeledField>
        <div className={styles.receivingDirectoryActions}>
          {people.isError && <button type="button" className="button" onClick={() => void people.refetch()}>{t('retry')}</button>}
          {people.hasNextPage && <button type="button" className="button" disabled={people.isFetchingNextPage}
            onClick={() => void people.fetchNextPage()}>{t('reviewLoadMorePeople')}</button>}
        </div>
      </div>
      {fields.map(([field, label, help, icon]) => <LabeledField key={field} label={t(label)} icon={icon} hint={t(help)}
        error={validate && !validMinutes(minutes[field]) ? t('staffTimingRange') : undefined}>
        {attrs => <input {...attrs} inputMode="numeric" maxLength={5} value={minutes[field]} disabled={save.isPending}
          onChange={event => setMinutes(values => ({ ...values, [field]: event.target.value }))} />}
      </LabeledField>)}
    </div>
    {!reviewer && <p className={styles.receivingHint}>{t('staffUnassignedHelp')}</p>}
    <details className={styles.receivingHelp}>
      <summary>{t('staffWhen')}</summary>
      <div className={styles.receivingHelpBody}>
        <p>{t('staffUnreadHelp')}</p><p>{t('staffEscalationHelp')}</p><p>{t('staffViewRule')}</p>
      </div>
    </details>
    {save.isError && <p role="alert" className="field-error">{t('saveFailed')}</p>}
    <div className={styles.workspaceActions + ' ' + styles.receivingActions}>
      {saved && <p className="muted-text" role="status">{t('staffSettingsSaved')}</p>}
      <button type="button" className="button" disabled={!dirty || save.isPending} onClick={() => {
        setReviewer(initial.primaryReviewerId ?? '');
        setMinutes({ unreadMinutes: String(initial.unreadMinutes), escalationMinutes: String(initial.escalationMinutes) });
        setSaved(false); setValidate(false); save.reset();
      }}>{t('staffDiscard')}</button>
      <button type="submit" className="button button-primary" disabled={!dirty || save.isPending}>{t(save.isPending ? 'saving' : 'staffSave')}</button>
    </div>
  </form>;
}
