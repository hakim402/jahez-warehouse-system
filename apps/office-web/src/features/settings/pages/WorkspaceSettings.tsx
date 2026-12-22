import { useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { languages, type Language } from '../../../app/i18n';
import { type Preferences, startPages, useSaveWorkspace, useWorkspace } from '../../../app/workspace-preferences';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { QueryState } from '../../../shared/ui/QueryState';
import styles from './SettingsPage.module.css';

export function WorkspaceSettings() {
  const { t } = useTranslation();
  const workspace = useWorkspace();
  const save = useSaveWorkspace();
  const [draft, setDraft] = useState<Partial<Preferences>>({});
  const [saved, setSaved] = useState(false);
  const current = workspace.data;
  const display = { ...current, ...draft };
  const defaultWarehouse = current?.warehouses.some(warehouse => warehouse.id === display.defaultWarehouseId)
    ? display.defaultWarehouseId ?? '' : '';
  const changes = Object.fromEntries(Object.entries(draft)
    .filter(([key, value]) => value !== current?.[key as keyof Preferences])) as Partial<Preferences>;
  const dirty = Object.keys(changes).length > 0;

  function edit(change: Partial<Preferences>) {
    setSaved(false);
    save.reset();
    setDraft(previous => ({ ...previous, ...change }));
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!dirty || save.isPending || workspace.isError) return;
    save.mutate(changes, { onSuccess: () => { setDraft({}); setSaved(true); } });
  }

  return <section className={'surface ' + styles.account} aria-labelledby="workspace-preferences-heading">
    <h2 id="workspace-preferences-heading" className="panel-heading">{t('workspacePreferences')}</h2>
    <QueryState query={workspace}>
      <form className={styles.workspaceForm} onSubmit={submit}>
        <fieldset disabled={save.isPending || workspace.isError} className={styles.workspaceFields}>
          <LabeledField label={t('defaultWarehouse')} control="custom">
            {attributes => <FilterSelect id={attributes.id} label={t('defaultWarehouse')} value={defaultWarehouse}
              onChange={value => edit({ defaultWarehouseId: value || null })}
              options={[{ value: '', label: t('automaticWarehouse') }, ...(current?.warehouses.map(warehouse => ({
                value: warehouse.id, label: warehouse.name,
              })) ?? [])]} />}
          </LabeledField>
          <LabeledField label={t('startPage')} control="custom">
            {attributes => <FilterSelect id={attributes.id} label={t('startPage')} value={display.startPage ?? 'dashboard'}
              onChange={value => edit({ startPage: value as keyof typeof startPages })}
              options={Object.entries(startPages).map(([value, page]) => ({ value, label: t(page.label) }))} />}
          </LabeledField>
          <LabeledField label={t('language')} control="custom">
            {attributes => <FilterSelect id={attributes.id} label={t('language')} value={display.language ?? ''}
              onChange={value => edit({ language: (value as Language) || null })}
              options={[{ value: '', label: t('browserLanguage') }, ...Object.entries(languages).map(([value, language]) => ({
                value, label: language.label, lang: value,
              }))]} />}
          </LabeledField>
          <LabeledField label={t('personalBrowserAlerts')} control="custom" hint={t('personalBrowserAlertsHelp')}>
            {attributes => <FilterSelect id={attributes.id} label={t('personalBrowserAlerts')}
              value={display.browserAlerts === false ? 'off' : 'allowed'}
              onChange={value => edit({ browserAlerts: value === 'allowed' })}
              options={[{ value: 'allowed', label: t('personalAlertsAllowed') }, { value: 'off', label: t('personalAlertsOff') }]} />}
          </LabeledField>
        </fieldset>
        {save.isError && <p className="field-error" role="alert">{t('workspaceSaveFailed')}</p>}
        {saved && <p className="muted-text" role="status">{t('workspaceSaved')}</p>}
        <button type="submit" className="button button-primary" disabled={!dirty || save.isPending || workspace.isError}>
          {t(save.isPending ? 'saving' : 'savePreferences')}
        </button>
      </form>
    </QueryState>
  </section>;
}
