import { History, MailPlus, Monitor, PackageCheck, SlidersHorizontal, UserRound, UsersRound } from 'lucide-react';

export const settingsTabs = {
  profile: { label: 'myProfile', Icon: UserRound, ownerOnly: false },
  preferences: { label: 'preferencesTab', Icon: SlidersHorizontal, ownerOnly: false },
  devices: { label: 'devicesTab', Icon: Monitor, ownerOnly: false },
  activity: { label: 'activityTab', Icon: History, ownerOnly: false },
  users: { label: 'usersAccess', Icon: UsersRound, ownerOnly: true },
  invitations: { label: 'staffInvitations', Icon: MailPlus, ownerOnly: true },
  receiving: { label: 'receiving', Icon: PackageCheck, ownerOnly: true },
} as const;

type SettingsTab = keyof typeof settingsTabs;

export const settingsTabKeys = Object.keys(settingsTabs) as SettingsTab[];

export function settingsTabPath(tab: SettingsTab) {
  return tab === 'profile' ? '/settings' : '/settings?tab=' + tab;
}
