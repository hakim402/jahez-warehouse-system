import { PackageCheck, UserRound, UsersRound } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, Navigate, useSearchParams } from 'react-router';
import { useSession } from '../../../app/session';
import { WorkspaceSettings } from './WorkspaceSettings';
import { DeviceSettings } from './DeviceSettings';
import { AccountActivity } from './AccountActivity';
import { SignInEmailSettings } from './SignInEmailSettings';
import { ChangePasswordSettings } from './ChangePasswordSettings';
import { OwnerMfaSettings } from './OwnerMfaSettings';
import { ProfileSettings } from './ProfileSettings';
import { UsersAccessSettings } from './UsersAccessSettings';
import { ReceivingToleranceSettings } from './ReceivingToleranceSettings';
import { StaffReviewSettings } from '../../notifications/StaffReviewSettings';
import styles from './SettingsPage.module.css';

const sections = [
  { key: 'account', label: 'account', Icon: UserRound },
  { key: 'users', label: 'usersAccess', Icon: UsersRound },
  { key: 'receiving', label: 'receiving', Icon: PackageCheck },
] as const;

export default function SettingsPage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const [params] = useSearchParams();
  if (!session) return null;
  const owner = session.user.role === 'owner';
  const tab = params.get('tab');
  if (owner && tab === 'categories') return <Navigate to="/expenses/categories" replace />;
  if (owner && (tab === 'tolerances' || tab === 'receiving-notifications')) return <Navigate to="/settings?tab=receiving" replace />;
  const selected = owner && (tab === 'users' || tab === 'receiving') ? tab : 'account';

  return <>
    <div className="workspace-heading"><h1>{t('settings')}</h1></div>
    <div className={owner ? styles.layout : undefined}>
      {owner && <nav className={'surface ' + styles.navigation} aria-label={t('settings')}>
        {sections.map(({ key, label, Icon }) => <Link key={key} to={key === 'account' ? '/settings' : '/settings?tab=' + key}
          aria-current={selected === key ? 'page' : undefined}>
          <Icon size={17} aria-hidden="true" />{t(label)}
        </Link>)}
      </nav>}
      <div className={styles.content}>
        {selected === 'users' ? <UsersAccessSettings /> : selected === 'receiving' ? <>
          <ReceivingToleranceSettings />
          <StaffReviewSettings />
        </> : <AccountSettings key={session.sessionId} />}
      </div>
    </div>
  </>;
}

function AccountSettings() {
  return <>
    <ProfileSettings />
    <WorkspaceSettings />
    <SignInEmailSettings />
    <ChangePasswordSettings />
    <OwnerMfaSettings />
    <DeviceSettings />
    <AccountActivity />
  </>;
}
