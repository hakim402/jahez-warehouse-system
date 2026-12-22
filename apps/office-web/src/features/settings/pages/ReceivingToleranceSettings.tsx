import { useState, type FormEvent } from 'react';
import { Box, Weight } from 'lucide-react';
import { useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { normalizeNumericInput } from '../../../shared/number-input';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { QueryState } from '../../../shared/ui/QueryState';
import { saveTolerances, useReceivingTolerances, useSettingsKeys, type ReceivingTolerances } from '../settings-api';
import { settingsFailure } from '../settings-error';
import styles from './SettingsPage.module.css';

export function ReceivingToleranceSettings() {
  const query = useReceivingTolerances();
  return <QueryState query={query}>{query.data && <ToleranceForm initial={query.data} />}</QueryState>;
}
function ToleranceForm({ initial }: { initial: ReceivingTolerances }) {
  const { t, i18n } = useTranslation();
  const query = useReceivingTolerances();
  const keys = useSettingsKeys();
  const cache = useQueryClient();
  const [saved, setSaved] = useState(initial);
  const [cbm, setCbm] = useState(initial.cbmTolerancePercent);
  const [weight, setWeight] = useState(initial.weightTolerancePercent);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [failure, setFailure] = useState<ReturnType<typeof settingsFailure>>();
  const [busy, setBusy] = useState(false);
  const [success, setSuccess] = useState(false);
  const number = new Intl.NumberFormat(i18n.resolvedLanguage, { maximumFractionDigits: 4 });
  const dirty = cbm !== saved.cbmTolerancePercent || weight !== saved.weightTolerancePercent;
  function reset(value: ReceivingTolerances) {
    setSaved(value); setCbm(value.cbmTolerancePercent); setWeight(value.weightTolerancePercent); setErrors({}); setFailure(undefined); setSuccess(false);
  }
  async function reload() {
    setBusy(true);
    try { const result = await query.refetch({ throwOnError: true }); if (result.data) reset(result.data); }
    catch (error) { setFailure(settingsFailure(error, t)); }
    finally { setBusy(false); }
  }
  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const invalid: Record<string, string> = {};
    for (const [key, value] of [['cbm', cbm], ['weight', weight]]) {
      if (!/^\d{1,3}(\.\d{1,2})?$/.test(value) || Number(value) > 100) invalid[key] = t('percentInvalid');
    }
    setErrors(invalid); setSuccess(false);
    if (Object.keys(invalid).length) { requestAnimationFrame(() => document.querySelector<HTMLElement>('[data-tolerance-form] [aria-invalid="true"]')?.focus()); return; }
    setBusy(true); setFailure(undefined);
    try {
      const result = await saveTolerances({ cbmTolerancePercent: cbm, weightTolerancePercent: weight, version: saved.version });
      reset(result); cache.setQueryData(keys.tolerances, result);
      await cache.invalidateQueries({ queryKey: keys.tolerances }); setSuccess(true);
    } catch (error) { setFailure(settingsFailure(error, t)); }
    finally { setBusy(false); }
  }
  return <section className="surface" aria-labelledby="receiving-tolerances-heading">
    <div className={styles.securityHeading}>
      <h2 id="receiving-tolerances-heading" className="panel-heading">{t('receivingTolerances')}</h2>
    </div>
    <form className={styles.workspaceForm} onSubmit={save} noValidate data-tolerance-form>
      <p className={styles.receivingHint}>{t('toleranceHint')}</p>
      <div className={styles.workspaceFields}>
        {([
          { key: 'cbm', label: 'cbmTolerance', icon: Box, value: cbm, current: saved.cbmTolerancePercent, change: setCbm },
          { key: 'weight', label: 'weightTolerance', icon: Weight, value: weight, current: saved.weightTolerancePercent, change: setWeight },
        ]).map(field => <div key={field.key} className={styles.percentField}>
          <LabeledField label={t(field.label)} icon={field.icon} error={errors[field.key]}
            hint={t('currentTolerance', { value: number.format(Number(field.current)) })}>
            {props => <>
              <input {...props} inputMode="decimal" maxLength={8} disabled={busy} value={field.value}
                onChange={event => { field.change(normalizeNumericInput(event.target.value)); setSuccess(false); }} />
              <span className={styles.percentUnit} aria-hidden="true">%</span>
            </>}
          </LabeledField>
        </div>)}
      </div>
      <p className={styles.receivingHint}>{t('subsequentReceiptNote')}</p>
      <details className={styles.receivingHelp}>
        <summary>{t('toleranceExamples')}</summary>
        <div className={styles.receivingHelpBody}>
          <p>{t('percentRules')}</p>
          <p>{t('cbmExample', { value: number.format(Number(saved.cbmTolerancePercent) / 10) })}</p>
          <p>{t('weightExample', { value: number.format(Number(saved.weightTolerancePercent)) })}</p>
          <p>{t('toleranceFindingNote')}</p>
        </div>
      </details>
      {failure && <div className="field-error" role="alert"><p>{failure.message}</p>
        {failure.stale && <button type="button" className="button" disabled={busy} onClick={() => void reload()}>{t('reloadLatest')}</button>}
      </div>}
      <div className={styles.workspaceActions + ' ' + styles.receivingActions}>
        {success && <p className="muted-text" role="status">{t('toleranceSaved')}</p>}
        <button type="button" className="button" disabled={busy || !dirty} onClick={() => reset(saved)}>{t('discardChanges')}</button>
        <button type="submit" className="button button-primary" disabled={busy || !dirty || Boolean(failure?.stale)}>{t(busy ? 'saving' : 'save')}</button>
      </div>
    </form>
  </section>;
}
