import { useEffect, useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import type { MfaChallenge } from '../../../../api/auth';
import { signInWithMfa } from '../../../../app/session';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { mfaError } from '../../owner-mfa-api';
import { SignInCard } from './SignInCard';
import styles from './SignInPage.module.css';

export function MfaSignInForm({ challenge, onBack }: { challenge: MfaChallenge; onBack: () => void }) {
  const { t } = useTranslation();
  const input = useRef<HTMLInputElement>(null);
  const [recovery, setRecovery] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  const restart = error === 'mfaChallengeExpired';

  useEffect(() => { input.current?.focus(); }, [recovery]);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy || restart) return;
    const code = input.current?.value.trim();
    if (!code) return;
    setBusy(true);
    setError(undefined);
    try {
      await signInWithMfa(challenge.challengeToken, code);
    } catch (failure) {
      setError(mfaError(failure));
    } finally {
      setBusy(false);
    }
  }

  return <SignInCard title={t('mfaSignInTitle')} help={t(recovery ? 'mfaSignInRecoveryHelp' : 'mfaSignInHelp')}>
    <form className={styles.form} onSubmit={submit} aria-busy={busy}>
      {!restart && <LabeledField label={t(recovery ? 'mfaRecoveryCode' : 'mfaAuthenticatorCode')}>
        {attributes => <input {...attributes} key={String(recovery)} ref={input} dir="ltr" name="code" type="text"
          inputMode={recovery ? 'text' : 'numeric'} autoComplete={recovery ? 'off' : 'one-time-code'}
          autoCapitalize="none" spellCheck={false} maxLength={recovery ? 35 : 6} required disabled={busy}
          onChange={() => setError(undefined)} />}
      </LabeledField>}
      {error && <p className="field-error" role="alert">{t(error)}</p>}
      {!restart && <>
        <button type="submit" className="button button-primary" disabled={busy}>{t(busy ? 'signingIn' : 'mfaVerifySignIn')}</button>
        <button type="button" className={styles.secondaryLink} disabled={busy} onClick={() => {
          setRecovery(value => !value);
          setError(undefined);
        }}>{t(recovery ? 'mfaUseAuthenticator' : 'mfaUseRecovery')}</button>
      </>}
      <button type="button" className={styles.secondaryLink} disabled={busy} onClick={onBack}>{t('backToSignIn')}</button>
    </form>
  </SignInCard>;
}
