import { Bell, Globe, LayoutDashboard, Warehouse } from 'lucide-react';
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
  const locked = save.isPending || workspace.isError;

  function edit(change: Partial<Preferences>) {
    setSaved(false);
    save.reset();
    setDraft(previous => ({ ...previous, ...change }));
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!dirty || locked) return;
    save.mutate(changes, { onSuccess: () => { setDraft({}); setSaved(true); } });
  }

  const fields = [
    {
      key: 'warehouse', label: t('defaultWarehouse'), icon: Warehouse, value: defaultWarehouse,
      onChange: (value: string) => edit({ defaultWarehouseId: value || null }),
      options: [{ value: '', label: t('automaticWarehouse') }, ...(current?.warehouses.map(warehouse => ({
        value: warehouse.id, label: warehouse.name,
      })) ?? [])],
    },
    {
      key: 'start', label: t('startPage'), icon: LayoutDashboard, value: display.startPage ?? 'dashboard',
      onChange: (value: string) => edit({ startPage: value as keyof typeof startPages }),
      options: Object.entries(startPages).map(([value, page]) => ({ value, label: t(page.label) })),
    },
    {
      key: 'language', label: t('language'), icon: Globe, value: display.language ?? '',
      onChange: (value: string) => edit({ language: (value as Language) || null }),
      options: [{ value: '', label: t('browserLanguage') }, ...Object.entries(languages).map(([value, language]) => ({
        value, label: language.label, lang: value,
      }))],
    },
    {
      key: 'alerts', label: t('personalBrowserAlerts'), icon: Bell, value: display.browserAlerts === false ? 'off' : 'allowed',
      hint: t('personalBrowserAlertsHelp'),
      onChange: (value: string) => edit({ browserAlerts: value === 'allowed' }),
      options: [{ value: 'allowed', label: t('personalAlertsAllowed') }, { value: 'off', label: t('personalAlertsOff') }],
    },
  ];

  return <section className="surface" aria-labelledby="workspace-preferences-heading">
    <div className={styles.securityHeading}>
      <h2 id="workspace-preferences-heading" className="panel-heading">{t('workspacePreferences')}</h2>
    </div>
    <QueryState query={workspace}>
      <form className={styles.workspaceForm} onSubmit={submit}>
        <div className={styles.workspaceFields}>
          {fields.map(({ key, icon, hint, ...select }) => <LabeledField key={key} control="native" icon={icon} label={select.label} hint={hint}>
            {attributes => <FilterSelect {...select} id={attributes.id} aria-describedby={attributes['aria-describedby']} disabled={locked} />}
          </LabeledField>)}
        </div>
        <div className={styles.workspaceActions}>
          {save.isError && <p className="field-error" role="alert">{t('workspaceSaveFailed')}</p>}
          {saved && <p className="muted-text" role="status">{t('workspaceSaved')}</p>}
          <button type="submit" className="button button-primary" disabled={!dirty || locked}>
            {t(save.isPending ? 'saving' : 'savePreferences')}
          </button>
        </div>
      </form>
    </QueryState>
  </section>;
}
