import { Suspense, useState } from 'react';
import { Check, ChevronDown, Menu, Warehouse, X } from 'lucide-react';
import { Dialog, DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { Link, Outlet, useLocation } from 'react-router';
import { ProfileAvatar } from '../features/auth/ProfileAvatar';
import { useOfficeProfile } from '../features/auth/office-profile';
import { NotificationBell } from '../features/notifications/NotificationBell';
import { useInbox } from '../features/notifications/inbox-api';
import { BrowserAlertsContext, useBrowserAlerts } from '../features/notifications/use-browser-alerts';
import { settingsTabPath, settingsTabs } from '../features/settings/settings-navigation';
import { LanguageMenu } from '../shared/ui/LanguageMenu';
import { RecordState } from '../shared/ui/RecordState';
import { OfficeNavigation } from './OfficeNavigation';
import { useSession } from './session';
import { useWarehouseLive } from './use-warehouse-live';
import { useWorkspaceWarehouse } from './use-workspace-warehouse';
import { isWarehouseWorkspacePath } from './workspace-routes';
import { useSaveWorkspace, useWorkspace } from './workspace-preferences';
import styles from './OfficeShell.module.css';

const profileShortcuts = ['profile', 'users', 'preferences', 'receiving'] as const;

export function OfficeShell() {
  const { t, i18n } = useTranslation();
  const { session } = useSession();
  const { scope: warehouse, warehouses, switchWarehouse } = useWorkspaceWarehouse();
  const { pathname } = useLocation();
  const workspace = useWorkspace();
  const saveLanguage = useSaveWorkspace();
  const { query: profile, photoUrl } = useOfficeProfile();
  const browserAlerts = useBrowserAlerts(workspace.data ? workspace.data.browserAlerts !== false : undefined);
  const inbox = useInbox();
  const live = useWarehouseLive(warehouse.warehouse?.id);
  const [drawerOpen, setDrawerOpen] = useState(false);
  if (!session) return null;

  const name = profile.data?.name ?? session.user.name;
  const firstInboxPage = inbox.data?.pages[0];
  const inboxCounts = { unreadCount: firstInboxPage?.unreadCount ?? 0, attention: firstInboxPage?.attention,
    attentionThrough: firstInboxPage?.attentionThrough };
  const warehouseName = warehouse.warehouse?.name ?? t(warehouse.title);
  const liveLabel = t(live ? 'liveUpdates' : 'periodicUpdates');
  const warehouseBadge = <>
    <span className={styles.warehouseIcon}><Warehouse size={16} aria-hidden="true" /></span>
    <bdi className={styles.headerLabel}>{warehouseName}</bdi>
  </>;

  return (
    <BrowserAlertsContext.Provider value={browserAlerts}>
    <div className={styles.shell + ' office-background'}>
      <a className="skip-link" href="#office-content"
        onClick={(event) => {
          event.preventDefault();
          document.getElementById('office-content')?.focus();
        }}>{t('skipToContent')}</a>
      <aside className={styles.sidebar}>
        <OfficeNavigation warehouseId={warehouse.warehouse?.id} {...inboxCounts} />
      </aside>
      <div className={styles.workspace}>
        <header className={styles.topbar}>
          <Dialog.Root open={drawerOpen} onOpenChange={setDrawerOpen}>
            <Dialog.Trigger className={styles.mobileTrigger + ' icon-button'} aria-label={t('openNavigation')}>
              <Menu size={22} aria-hidden="true" />
            </Dialog.Trigger>
            <Dialog.Portal>
              <Dialog.Overlay className={styles.overlay} />
              <Dialog.Content className={styles.drawer} aria-describedby={undefined}>
                <Dialog.Title className="sr-only">{t('navigation')}</Dialog.Title>
                <Dialog.Close className={styles.closeDrawer + ' icon-button'} aria-label={t('closeNavigation')}>
                  <X size={20} aria-hidden="true" />
                </Dialog.Close>
                <OfficeNavigation warehouseId={warehouse.warehouse?.id} {...inboxCounts} onNavigate={() => setDrawerOpen(false)} />
              </Dialog.Content>
            </Dialog.Portal>
          </Dialog.Root>
          <div className={styles.warehouse} aria-live="polite">
            {warehouse.warehouse && warehouses.length > 1 ? <DropdownMenu.Root dir={i18n.dir()}>
              <DropdownMenu.Trigger className={'menu-trigger ' + styles.headerControl + ' ' + styles.warehouseBadge}
                aria-label={t('switchWarehouse')} title={warehouseName}>
                {warehouseBadge}<ChevronDown size={14} aria-hidden="true" />
              </DropdownMenu.Trigger>
              <DropdownMenu.Portal>
                <DropdownMenu.Content className={'menu-content ' + styles.headerMenu} align="start" sideOffset={8} collisionPadding={12}>
                  <DropdownMenu.Label className="menu-label">{t('reviewWarehouse')}</DropdownMenu.Label>
                  <DropdownMenu.RadioGroup value={warehouse.warehouse.id}>
                    {warehouses.map(option => <DropdownMenu.RadioItem key={option.id} value={option.id}
                      className="menu-item" onSelect={() => switchWarehouse(option)}>
                      <Warehouse size={16} aria-hidden="true" />
                      <bdi>{option.name}</bdi>
                      <DropdownMenu.ItemIndicator><Check size={15} aria-hidden="true" /></DropdownMenu.ItemIndicator>
                    </DropdownMenu.RadioItem>)}
                  </DropdownMenu.RadioGroup>
                </DropdownMenu.Content>
              </DropdownMenu.Portal>
            </DropdownMenu.Root> : <span className={styles.warehouseBadge} title={warehouseName}>{warehouseBadge}</span>}
          </div>
          <div className={styles.accountControls}>
            <span className={'live-status ' + styles.liveStatus} data-connected={live} role="status" title={liveLabel}>
              <span className={styles.liveDot} aria-hidden="true" /><span className={styles.liveLabel}>{liveLabel}</span>
            </span>
            <NotificationBell inbox={inbox} />
            <LanguageMenu className={styles.languageTrigger} contentClassName={styles.headerMenu}
              disabled={saveLanguage.isPending || !workspace.data}
              onChange={language => saveLanguage.mutate({ language })} />
            {saveLanguage.isError && <span className="sr-only" role="alert">{t('workspaceSaveFailed')}</span>}
            <DropdownMenu.Root dir={i18n.dir()}>
              <DropdownMenu.Trigger data-profile-menu className={'icon-button ' + styles.profileTrigger}
                aria-label={t('settings')} title={name}>
                <ProfileAvatar name={name} photoUrl={photoUrl} />
              </DropdownMenu.Trigger>
              <DropdownMenu.Portal>
                <DropdownMenu.Content className={'menu-content ' + styles.headerMenu} align="end" sideOffset={8} collisionPadding={12}>
                  {profileShortcuts.filter(key => !settingsTabs[key].ownerOnly || session.user.role === 'owner').map(key => {
                    const { label, Icon } = settingsTabs[key];
                    return <DropdownMenu.Item key={key} className="menu-item" asChild>
                      <Link to={settingsTabPath(key)}><Icon size={16} aria-hidden="true" />{t(label)}</Link>
                    </DropdownMenu.Item>;
                  })}
                </DropdownMenu.Content>
              </DropdownMenu.Portal>
            </DropdownMenu.Root>
          </div>
        </header>
        <main id="office-content" className={styles.content} tabIndex={-1}>
          <Suspense fallback={<RecordState state="loading" />}>
            <Outlet key={isWarehouseWorkspacePath(pathname) ? warehouse.warehouse?.id : undefined} context={warehouse} />
          </Suspense>
        </main>
      </div>
    </div>
    </BrowserAlertsContext.Provider>
  );
}
