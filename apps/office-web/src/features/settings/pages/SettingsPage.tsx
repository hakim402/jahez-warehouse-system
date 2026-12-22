import { History, MailPlus, Monitor, PackageCheck, SlidersHorizontal, UserRound, UsersRound } from 'lucide-react';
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
import styles from './SettingsPage.module.css';

const sections = [
  { key: 'profile', label: 'myProfile', Icon: UserRound, ownerOnly: false },
  { key: 'preferences', label: 'preferencesTab', Icon: SlidersHorizontal, ownerOnly: false },
  { key: 'devices', label: 'devicesTab', Icon: Monitor, ownerOnly: false },
  { key: 'activity', label: 'activityTab', Icon: History, ownerOnly: false },
  { key: 'users', label: 'usersAccess', Icon: UsersRound, ownerOnly: true },
  { key: 'invitations', label: 'staffInvitations', Icon: MailPlus, ownerOnly: true },
  { key: 'receiving', label: 'receiving', Icon: PackageCheck, ownerOnly: true },
] as const;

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
  if (owner && (tab === 'tolerances' || tab === 'receiving-notifications')) return <Navigate to="/settings?tab=receiving" replace />;
  const available = sections.filter(section => !section.ownerOnly || owner);
  const selected = available.find(section => section.key === tab)?.key ?? 'profile';
  const Panel = panels[selected];
  const compact = selected === 'profile' || selected === 'preferences' || selected === 'receiving';

  return <>
    <div className="workspace-heading"><h1>{t('settings')}</h1></div>
    <nav className={'surface ' + styles.navigation} aria-label={t('settings')}>
      {available.map(({ key, label, Icon }) => <Link key={key} to={key === 'profile' ? '/settings' : '/settings?tab=' + key}
        aria-current={selected === key ? 'page' : undefined}>
        <Icon size={17} aria-hidden="true" />{t(label)}
      </Link>)}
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
