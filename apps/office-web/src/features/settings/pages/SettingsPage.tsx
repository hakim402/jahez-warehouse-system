import { useTranslation } from 'react-i18next';
import { Link, Navigate, useSearchParams } from 'react-router';
import { useSession } from '../../../app/session';
import { WorkspaceSettings } from './WorkspaceSettings';
import { DeviceSettings } from './DeviceSettings';
import { AccountActivity } from './AccountActivity';
import { ChangePasswordSettings } from './ChangePasswordSettings';
import { OwnerMfaSettings } from './OwnerMfaSettings';
import { ProfileSettings } from './ProfileSettings';
import { UsersAccessSettings } from './UsersAccessSettings';
import { StaffInvitations } from './StaffInvitations';
import { ReceivingToleranceSettings } from './ReceivingToleranceSettings';
import { StaffReviewSettings } from '../../notifications/StaffReviewSettings';
import { settingsTabKeys, settingsTabPath, settingsTabs } from '../settings-navigation';
import styles from './SettingsPage.module.css';

const panels = {
  profile: ProfileTab,
  preferences: WorkspaceSettings,
  devices: DeviceSettings,
  activity: AccountActivity,
  users: UsersAccessSettings,
  invitations: StaffInvitations,
  receiving: ReceivingSettings,
};

export default function SettingsPage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const [params] = useSearchParams();
  if (!session) return null;
  const owner = session.user.role === 'owner';
  const tab = params.get('tab');
  if (owner && tab === 'categories') return <Navigate to="/expenses/categories" replace />;
  if (owner && (tab === 'tolerances' || tab === 'receiving-notifications')) return <Navigate to={settingsTabPath('receiving')} replace />;
  const available = settingsTabKeys.filter(key => !settingsTabs[key].ownerOnly || owner);
  const selected = available.find(key => key === tab) ?? 'profile';
  const Panel = panels[selected];
  const compact = selected === 'profile' || selected === 'preferences' || selected === 'receiving';

  return <>
    <div className="workspace-heading"><h1>{t('settings')}</h1></div>
    <nav className={'surface ' + styles.navigation} aria-label={t('settings')}>
      {available.map(key => {
        const { label, Icon } = settingsTabs[key];
        return <Link key={key} to={settingsTabPath(key)} aria-current={selected === key ? 'page' : undefined}>
          <Icon size={17} aria-hidden="true" />{t(label)}
        </Link>;
      })}
    </nav>
    <div className={compact ? styles.content + ' ' + styles.personalContent : styles.content}>
      <Panel key={session.sessionId} />
    </div>
  </>;
}

function ProfileTab() {
  const { t } = useTranslation();
  return <>
    <ProfileSettings />
    <section className={'surface ' + styles.securityPanel} aria-labelledby="sign-in-security-heading">
      <h2 className="panel-heading" id="sign-in-security-heading">{t('signInSecurity')}</h2>
      <ChangePasswordSettings />
      <OwnerMfaSettings />
    </section>
  </>;
}

function ReceivingSettings() {
  return <>
    <ReceivingToleranceSettings />
    <StaffReviewSettings />
  </>;
}
