import { useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { useOfficeProfile, useUpdateOfficeProfile } from '../../auth/office-profile';
import styles from './SettingsPage.module.css';

export function SignInEmailSettings() {
  const { t } = useTranslation();
  const { query } = useOfficeProfile();
  const request = useUpdateOfficeProfile();
  const confirm = useUpdateOfficeProfile();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [code, setCode] = useState('');
  const profile = query.data;
  if (!profile) return null;

  const busy = request.isPending || confirm.isPending;
  const requestStatus = request.error instanceof ApiError ? request.error.status : undefined;
  const confirmStatus = confirm.error instanceof ApiError ? confirm.error.status : undefined;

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

  return <section className={'surface ' + styles.account}>
    <h2 className="panel-heading">{t('signInEmail')}</h2>
    {profile.signInEmail && <div className={styles.language}>
      <span>{t('verifiedEmail')}</span><strong><bdi>{profile.signInEmail}</bdi></strong>
    </div>}
    {profile.pendingEmail && <form className={styles.emailForm} onSubmit={verify}>
      <LabeledField label={t('emailCode')} hint={t('emailCodeWaiting', { email: profile.pendingEmail })}>
        {attributes => <input {...attributes} dir="ltr" autoComplete="one-time-code" spellCheck={false}
          value={code} required disabled={busy} onChange={event => setCode(event.target.value)} />}
      </LabeledField>
      <button type="submit" className="button button-primary" disabled={busy}>{t('verifyEmail')}</button>
    </form>}
    {confirm.isError && <p className="field-error" role="alert">{t(confirmStatus === 400 ? 'emailCodeInvalid'
      : confirmStatus === 409 ? 'emailAlreadyUsed' : 'emailVerifyFailed')}</p>}
    {profile.emailAvailable ? <form className={styles.emailForm} onSubmit={send}>
      <LabeledField label={t('newSignInEmail')}>
        {attributes => <input {...attributes} type="email" dir="ltr" inputMode="email" autoComplete="email"
          value={email} maxLength={254} required disabled={busy} onChange={event => setEmail(event.target.value)} />}
      </LabeledField>
      <LabeledField label={t('currentAccountPassword')}>
        {attributes => <input {...attributes} type="password" autoComplete="current-password"
          value={password} maxLength={128} required disabled={busy} onChange={event => setPassword(event.target.value)} />}
      </LabeledField>
      <button type="submit" className="button" disabled={busy}>{t('sendEmailCode')}</button>
    </form> : <p className="muted-text">{t('emailDeliveryUnavailable')}</p>}
    {request.isError && <p className="field-error" role="alert">{t(requestStatus === 429 ? 'emailCodeRateLimit'
      : requestStatus === 503 ? 'emailDeliveryUnavailable' : 'emailRequestFailed')}</p>}
    {busy && <p className="muted-text" role="status">{t('saving')}</p>}
    {confirm.isSuccess && <p className="muted-text" role="status">{t('profileSaved')}</p>}
  </section>;
}
