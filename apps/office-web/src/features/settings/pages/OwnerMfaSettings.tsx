import { KeyRound, LockKeyhole, ShieldCheck } from 'lucide-react';
import { useId, useRef, useState, type FormEvent } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { currentSessionId, useSession } from '../../../app/session';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { accountActivityKey, officeSessionsKey } from '../../auth/account-security-api';
import { beginMfaSetup, confirmMfaSetup, mfaError, mfaKey, useMfaStatus, type MfaSetup } from '../../auth/owner-mfa-api';
import { AccountSecurityRow } from './AccountSecurityRow';
import styles from './SettingsPage.module.css';

export function OwnerMfaSettings() {
  const { t, i18n } = useTranslation();
  const { session } = useSession();
  const query = useMfaStatus();
  const cache = useQueryClient();
  const trigger = useRef<HTMLButtonElement>(null);
  const formId = useId();
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [replacing, setReplacing] = useState(false);
  const [setup, setSetup] = useState<MfaSetup>();
  const [codes, setCodes] = useState<string[]>();
  const [error, setError] = useState<string>();
  if (session?.user.role !== 'owner') return null;

  const status = query.data;
  const sessionId = session.sessionId;
  const title = t(replacing ? 'mfaReplace' : 'mfaSetUp');
  const number = new Intl.NumberFormat(i18n.resolvedLanguage);

  function close() {
    setOpen(false);
    setSetup(undefined);
    setCodes(undefined);
    setError(undefined);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const data = new FormData(event.currentTarget);
    setBusy(true);
    setError(undefined);
    try {
      if (setup) {
        const result = await confirmMfaSetup(data.get('code'));
        if (currentSessionId() !== sessionId) return;
        setSetup(undefined);
        setCodes(result.recoveryCodes);
        for (const queryKey of [mfaKey(sessionId), officeSessionsKey(sessionId), accountActivityKey(sessionId)]) {
          void cache.invalidateQueries({ queryKey });
        }
      } else {
        const result = await beginMfaSetup(data.get('currentPassword'));
        if (currentSessionId() === sessionId) setSetup(result);
      }
    } catch (failure) {
      const message = mfaError(failure);
      if (message === 'mfaSetupExpired') setSetup(undefined);
      setError(message);
    } finally {
      setBusy(false);
    }
  }

  return <div role="group" aria-labelledby="owner-mfa-heading">
    <QueryState query={query}>
      <AccountSecurityRow icon={ShieldCheck} title={<span id="owner-mfa-heading">{t('mfaHeading')}</span>}
        detail={<>
          {t(status?.enabled ? 'mfaEnabled' : 'mfaOff')}
          {status?.enabled && <span className={styles.securityDetail}>
            {t('mfaCodesRemaining', { value: number.format(status.recoveryCodesRemaining) })}
          </span>}
          {!status?.available && <span className={styles.securityDetail}>{t('mfaUnavailable')}</span>}
        </>}
        actionLabel={t(status?.enabled ? 'mfaReplace' : 'mfaSetUp')} buttonRef={trigger}
        disabled={!status?.available} onClick={() => {
          setReplacing(Boolean(status?.enabled));
          setOpen(true);
        }} />
    </QueryState>
    {open && <OfficeDialog title={codes ? t('mfaRecoveryCodes') : title} icon={ShieldCheck} className={styles.securityDialog} busy={busy}
      onClose={close} returnFocus={() => trigger.current}>
      {codes ? <div className="office-dialog-body">
        <p className={styles.dialogNote}>{t('mfaSaveCodes')}</p>
        <ul className={styles.recoveryCodes} aria-label={t('mfaRecoveryCodes')} dir="ltr">
          {codes.map(code => <li key={code}><code>{code}</code></li>)}
        </ul>
      </div> : <form id={formId} className="office-dialog-body" onSubmit={submit}>
        {setup ? <>
          <p className={styles.dialogNote}>{t('mfaScanHelp')}</p>
          <img src={setup.qrCode} className={styles.mfaQr} alt={t('mfaQr')} width={192} height={192} />
          <LabeledField label={t('mfaManualKey')} icon={KeyRound}>
            {attrs => <input {...attrs} value={setup.secret} dir="ltr" readOnly spellCheck={false} />}
          </LabeledField>
          <LabeledField label={t('mfaAuthenticatorCode')} icon={ShieldCheck}>
            {attrs => <input {...attrs} key="mfa-otp" name="code" dir="ltr" type="text" inputMode="numeric" autoComplete="one-time-code"
              maxLength={6} required disabled={busy} autoFocus onChange={() => setError(undefined)} />}
          </LabeledField>
        </> : <>
          <p className={styles.dialogNote}>{t(replacing ? 'mfaReplacementHelp' : 'mfaSetupHelp')}</p>
          <LabeledField label={t('currentAccountPassword')} icon={LockKeyhole}>
            {attrs => <input {...attrs} key="mfa-password" name="currentPassword" type="password" autoComplete="current-password"
              maxLength={128} required disabled={busy} onChange={() => setError(undefined)} />}
          </LabeledField>
        </>}
        {error && <p className="field-error" role="alert">{t(error)}</p>}
      </form>}
      <div className="office-dialog-actions">
        <button type="button" className={codes ? 'button button-primary' : 'button'} disabled={busy} onClick={close}>
          {t(codes ? 'mfaDone' : 'cancel')}
        </button>
        {!codes && <button type="submit" form={formId} className="button button-primary" disabled={busy}>
          {t(busy ? 'saving' : setup ? 'mfaConfirm' : 'mfaContinue')}
        </button>}
      </div>
    </OfficeDialog>}
  </div>;
}
