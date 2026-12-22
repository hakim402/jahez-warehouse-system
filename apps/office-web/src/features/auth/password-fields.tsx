import { KeyRound, ShieldCheck } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../api/client';
import { LabeledField } from '../../shared/ui/LabeledField';

export function NewPasswordFields({ disabled, mismatch, onEdit, withIcons = false }: {
  disabled: boolean;
  mismatch: boolean;
  onEdit: () => void;
  withIcons?: boolean;
}) {
  const { t } = useTranslation();
  return <>
    <LabeledField label={t('newPassword')} hint={t('passwordLengthHint')} icon={withIcons ? KeyRound : undefined}>
      {attributes => <input {...attributes} name="newPassword" type="password" autoComplete="new-password"
        required minLength={12} maxLength={128} disabled={disabled} onChange={onEdit} />}
    </LabeledField>
    <LabeledField label={t('confirmNewPassword')} icon={withIcons ? ShieldCheck : undefined}
      error={mismatch ? t('passwordsDoNotMatch') : undefined}>
      {attributes => <input {...attributes} name="confirmPassword" type="password" autoComplete="new-password"
        required maxLength={128} disabled={disabled} onChange={onEdit} />}
    </LabeledField>
  </>;
}

export function passwordError(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.details.code) {
      case 'CURRENT_PASSWORD_INVALID': return 'currentPasswordInvalid';
      case 'PASSWORD_LENGTH': return 'passwordLengthHint';
      case 'PASSWORD_UNCHANGED': return 'passwordUnchanged';
      case 'PASSWORD_RESET_INVALID': return 'passwordResetLinkInvalid';
    }
  }
  return 'passwordUpdateFailed';
}
