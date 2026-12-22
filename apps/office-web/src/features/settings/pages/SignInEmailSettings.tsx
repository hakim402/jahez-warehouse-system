import { KeyRound, LockKeyhole, Mail, MailCheck } from 'lucide-react';
import { useId, useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { useOfficeProfile, useUpdateOfficeProfile } from '../../auth/office-profile';
import { AccountSecurityRow } from './AccountSecurityRow';
import styles from './SettingsPage.module.css';

export function SignInEmailSettings() {
  const { t } = useTranslation();
  const { query } = useOfficeProfile();
  const request = useUpdateOfficeProfile();
  const confirm = useUpdateOfficeProfile();
  const formId = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [code, setCode] = useState('');
  const profile = query.data;
  if (!profile) return null;

  const busy = request.isPending || confirm.isPending;
  const verifying = Boolean(profile.pendingEmail);
  const actionAvailable = verifying || profile.emailAvailable;
  const requestStatus = request.error instanceof ApiError ? request.error.status : undefined;
  const confirmStatus = confirm.error instanceof ApiError ? confirm.error.status : undefined;

  function close() {
    setOpen(false);
    setEmail('');
    setPassword('');
    setCode('');
    request.reset();
    confirm.reset();
  }

  function send(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    confirm.reset();
    request.mutate({ email, currentPassword: password }, {
      onSettled: () => setPassword(''),
      onSuccess: () => setCode(''),
    });
  }

  function verify(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    request.reset();
    confirm.mutate({ code }, { onSuccess: () => { setCode(''); setEmail(''); } });
  }

  return <>
    <AccountSecurityRow icon={Mail} title={t('signInEmail')} detail={profile.signInEmail
      ? <bdi>{profile.signInEmail}</bdi> : t(profile.pendingEmail || profile.suggestedSignInEmail ? 'emailVerificationPending' : 'emailNotSet')}
      actionLabel={t('signInEmail')} buttonRef={trigger} onClick={() => { setEmail(profile.suggestedSignInEmail ?? ''); setOpen(true); }} />
    {open && <OfficeDialog title={t('signInEmail')} icon={Mail} className={styles.securityDialog} busy={busy}
      onClose={close} returnFocus={() => trigger.current}>
      <div className="office-dialog-body">
        {profile.signInEmail && <div className={styles.verifiedEmail}>
          <MailCheck size={18} aria-hidden="true" />
          <div><span>{t('verifiedEmail')}</span><strong><bdi>{profile.signInEmail}</bdi></strong></div>
        </div>}
        {profile.pendingEmail && <form className={styles.emailForm} id={formId + '-verify'} onSubmit={verify}>
          <LabeledField label={t('emailCode')} icon={KeyRound} hint={t('emailCodeWaiting', { email: profile.pendingEmail })}>
            {attributes => <input {...attributes} dir="ltr" autoComplete="one-time-code" spellCheck={false}
              value={code} required disabled={busy} onChange={event => setCode(event.target.value)} />}
          </LabeledField>
          {confirm.isError && <p className="field-error" role="alert">{t(confirmStatus === 400 ? 'emailCodeInvalid'
            : confirmStatus === 409 ? 'emailAlreadyUsed' : 'emailVerifyFailed')}</p>}
        </form>}
        {profile.emailAvailable ? <form className={verifying ? styles.emailForm + ' ' + styles.emailFollowUp : styles.emailForm}
          id={formId + '-send'} onSubmit={send}>
          <LabeledField label={t('newSignInEmail')} icon={Mail}>
            {attributes => <input {...attributes} type="email" dir="ltr" inputMode="email" autoComplete="email"
              value={email} maxLength={254} required disabled={busy} onChange={event => setEmail(event.target.value)} />}
          </LabeledField>
          <LabeledField label={t('currentAccountPassword')} icon={LockKeyhole}>
            {attributes => <input {...attributes} type="password" autoComplete="current-password"
              value={password} maxLength={128} required disabled={busy} onChange={event => setPassword(event.target.value)} />}
          </LabeledField>
          {request.isError && <p className="field-error" role="alert">{t(requestStatus === 429 ? 'emailCodeRateLimit'
            : requestStatus === 503 ? 'emailDeliveryUnavailable' : 'emailRequestFailed')}</p>}
          {verifying && <button type="submit" className="button" disabled={busy}>
            {t(request.isPending ? 'saving' : 'sendEmailCode')}
          </button>}
        </form> : <p className={styles.dialogNote}>{t('emailDeliveryUnavailable')}</p>}
        {confirm.isSuccess && <p className="muted-text" role="status">{t('profileSaved')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={busy} onClick={close}>
          {t(actionAvailable && !confirm.isSuccess ? 'cancel' : 'close')}
        </button>
        {actionAvailable && <button type="submit" form={formId + (verifying ? '-verify' : '-send')}
          className="button button-primary" disabled={busy}>
          {t((verifying ? confirm.isPending : request.isPending) ? 'saving' : verifying ? 'verifyEmail' : 'sendEmailCode')}
        </button>}
      </div>
    </OfficeDialog>}
  </>;
}
