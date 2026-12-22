import { Camera, Trash2 } from 'lucide-react';
import { useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { useSession } from '../../../app/session';
import { canUploadPhoto, photoAccept } from '../../../shared/files/optimize-photo';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { LanguageMenu } from '../../../shared/ui/LanguageMenu';
import { QueryState } from '../../../shared/ui/QueryState';
import { ProfileAvatar } from '../../auth/ProfileAvatar';
import { useOfficeProfile, useUpdateOfficeProfile } from '../../auth/office-profile';
import styles from './SettingsPage.module.css';

export function ProfileSettings() {
  const { t } = useTranslation();
  const { session } = useSession();
  const { query, photoUrl } = useOfficeProfile();
  const update = useUpdateOfficeProfile();
  const upload = useRef<HTMLInputElement>(null);
  const [draft, setDraft] = useState<string>();
  const [invalidPhoto, setInvalidPhoto] = useState(false);
  const profile = query.data;
  const name = draft ?? profile?.name ?? '';
  const readyToSave = Boolean(name.trim() && name.trim() !== profile?.name);

  function saveName(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (readyToSave && !update.isPending) {
      setInvalidPhoto(false);
      update.mutate({ name: name.trim() }, { onSuccess: () => setDraft(undefined) });
    }
  }

  function uploadPhoto(file: File | undefined) {
    if (!file || update.isPending) return;
    update.reset();
    const valid = canUploadPhoto(file);
    setInvalidPhoto(!valid);
    if (valid) update.mutate({ photo: file });
  }

  return <section className={'surface ' + styles.account}>
    <h2 className="panel-heading">{t('myAccount')}</h2>
    <QueryState query={query}>
      <div className={styles.accountIdentity}>
        <div className={styles.device}>
          <ProfileAvatar name={profile?.name ?? ''} photoUrl={photoUrl} />
          <div><strong><bdi>{profile?.name}</bdi></strong>
            <p className="muted-text">{session && t(session.user.role)}</p></div>
        </div>
        <div className={styles.profileActions}>
          <input ref={upload} type="file" accept={photoAccept} hidden onChange={event => {
            uploadPhoto(event.currentTarget.files?.[0]);
            event.currentTarget.value = '';
          }} />
          <button type="button" className="button" disabled={update.isPending} onClick={() => upload.current?.click()}>
            <Camera size={16} aria-hidden="true" />{t('changeProfilePhoto')}
          </button>
          {profile?.hasPhoto && <button type="button" className="button" disabled={update.isPending}
            onClick={() => { setInvalidPhoto(false); update.mutate({ photo: null }); }}>
            <Trash2 size={16} aria-hidden="true" />{t('removeProfilePhoto')}
          </button>}
        </div>
      </div>
      <form className={styles.profileForm} onSubmit={saveName}>
        <LabeledField label={t('profileDisplayName')}>
          {attributes => <input {...attributes} autoComplete="name" value={name} maxLength={120}
            required disabled={update.isPending} onChange={event => setDraft(event.target.value)} />}
        </LabeledField>
        <button type="submit" className="button button-primary" disabled={!readyToSave || update.isPending}>{t('save')}</button>
      </form>
      {(invalidPhoto || update.isError) && <p className="field-error" role="alert">
        {t(invalidPhoto ? 'profilePhotoInvalid' : 'profileSaveFailed')}
      </p>}
      {update.isPending && <p className="muted-text" role="status">{t('saving')}</p>}
      {update.isSuccess && <p className="muted-text" role="status">{t('profileSaved')}</p>}
      <div className={styles.accountIdentity}>
        <div className={styles.language}><span>{t('phone')}</span><strong><bdi>{profile?.phone}</bdi></strong></div>
        <div className={styles.language}><span>{t('language')}</span><LanguageMenu /></div>
      </div>
    </QueryState>
  </section>;
}
