import { Shield } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { LabeledField } from '../../../shared/ui/LabeledField';
import type { ManagedRole } from '../settings-api';

const roles = ['owner', 'trader', 'worker'] as const;

export function UserRoleField({ role, onChange, disabled }: {
  role: ManagedRole;
  onChange: (role: ManagedRole) => void;
  disabled: boolean;
}) {
  const { t } = useTranslation();
  const label = t('userRole');
  return <LabeledField label={label} icon={Shield} control="native">{attributes =>
    <FilterSelect id={attributes.id} label={label} value={role} disabled={disabled}
      onChange={value => onChange(value as ManagedRole)} options={roles.map(value => ({ value, label: t(value) }))} />
  }</LabeledField>;
}
