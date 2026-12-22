import { Camera, Trash2 } from 'lucide-react';
import { useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { canUploadPhoto, photoAccept } from '../../../shared/files/optimize-photo';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { ProfileAvatar } from '../../auth/ProfileAvatar';
import { useOfficeProfile, useUpdateOfficeProfile } from '../../auth/office-profile';
import styles from './SettingsPage.module.css';

export function ProfileSettings() {
  const { t } = useTranslation();
  const { query, photoUrl } = useOfficeProfile();
  const update = useUpdateOfficeProfile();
  const upload = useRef<HTMLInputElement>(null);
  const avatar = useRef<HTMLButtonElement>(null);
  const [photoOpen, setPhotoOpen] = useState(false);
  const [draft, setDraft] = useState<string>();
  const [invalidPhoto, setInvalidPhoto] = useState(false);
  const profile = query.data;
  const name = draft ?? profile?.name ?? '';
  const readyToSave = Boolean(name.trim() && name.trim() !== profile?.name);

  function saveName(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (readyToSave && !update.isPending) {
      update.mutate({ name: name.trim() }, { onSuccess: () => setDraft(undefined) });
    }
  }

  function uploadPhoto(file: File | undefined) {
    if (!file || update.isPending) return;
    update.reset();
    const valid = canUploadPhoto(file);
    setInvalidPhoto(!valid);
    if (valid) update.mutate({ photo: file }, { onSuccess: () => setPhotoOpen(false) });
  }

  function openPhoto() {
    update.reset();
    setInvalidPhoto(false);
    setPhotoOpen(true);
  }

  function closePhoto() {
    update.reset();
    setPhotoOpen(false);
  }

  return <section className="surface" aria-label={t('profileDetails')}>
    <QueryState query={query}>
      {profile && <>
        <div className={styles.profileIdentity}>
          <button ref={avatar} className={styles.avatarButton} type="button" aria-haspopup="dialog"
            aria-label={t('changeProfilePhoto')} disabled={update.isPending && !photoOpen} onClick={openPhoto}>
            <ProfileAvatar name={profile.name} photoUrl={photoUrl} />
            <span className={styles.avatarCamera} aria-hidden="true"><Camera size={13} /></span>
          </button>
          <strong className={styles.profileName}><bdi>{profile.name}</bdi></strong>
          {profile.signInEmail && <p className="muted-text"><bdi>{profile.signInEmail}</bdi></p>}
          <span className={styles.profileRole}>{t(profile.role)}</span>
        </div>
        <div className={styles.profileDetails}>
          <h2 className="panel-heading">{t('profileDetails')}</h2>
          <form className={styles.profileForm} onSubmit={saveName}>
            <LabeledField label={t('profileDisplayName')}>
              {attributes => <input {...attributes} autoComplete="name" value={name} maxLength={120}
                required disabled={update.isPending} onChange={event => setDraft(event.target.value)} />}
            </LabeledField>
            {profile.phone && <LabeledField label={t('profileSignInPhone')}>
              {attributes => <input {...attributes} type="tel" dir="ltr" value={profile.phone ?? ''} readOnly />}
            </LabeledField>}
            <div className={styles.profileFormActions}>
              {!photoOpen && update.isError && <p className="field-error" role="alert">{t('profileSaveFailed')}</p>}
              {!photoOpen && update.isPending && <p className="muted-text" role="status">{t('saving')}</p>}
              {!photoOpen && update.isSuccess && <p className="muted-text" role="status">{t('profileSaved')}</p>}
              <button type="submit" className="button button-primary" disabled={!readyToSave || update.isPending}>
                {t('saveProfile')}
              </button>
            </div>
          </form>
        </div>
        {photoOpen && <OfficeDialog title={t('changeProfilePhoto')} busy={update.isPending}
          onClose={closePhoto} returnFocus={() => avatar.current}>
          <div className="office-dialog-body">
            <input ref={upload} type="file" accept={photoAccept} hidden onChange={event => {
              uploadPhoto(event.currentTarget.files?.[0]);
              event.currentTarget.value = '';
            }} />
            {(invalidPhoto || update.isError) && <p className="field-error" role="alert">
              {t(invalidPhoto ? 'profilePhotoInvalid' : 'profileSaveFailed')}
            </p>}
            {update.isPending && <p className="muted-text" role="status">{t('saving')}</p>}
            <div className={styles.photoActions}>
              <button type="button" className="button button-primary" disabled={update.isPending} onClick={() => upload.current?.click()}>
                <Camera size={16} aria-hidden="true" />{t('chooseProfilePhoto')}
              </button>
              {profile.hasPhoto && <button type="button" className="button" disabled={update.isPending} onClick={() => {
                setInvalidPhoto(false);
                update.mutate({ photo: null }, { onSuccess: () => setPhotoOpen(false) });
              }}>
                <Trash2 size={16} aria-hidden="true" />{t('removeProfilePhoto')}
              </button>}
            </div>
          </div>
        </OfficeDialog>}
      </>}
    </QueryState>
  </section>;
}
