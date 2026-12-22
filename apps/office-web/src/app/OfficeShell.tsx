import { Suspense, useState } from 'react';
import { Bell, LogOut, Menu, UserRound, X } from 'lucide-react';
import { Dialog, DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { Link, NavLink, Outlet } from 'react-router';
import { ProfileAvatar } from '../features/auth/ProfileAvatar';
import { useOfficeProfile } from '../features/auth/office-profile';
import { inboxItems, useInbox } from '../features/notifications/inbox-api';
import { BrowserAlertsContext, useBrowserAlerts } from '../features/notifications/use-browser-alerts';
import { LanguageMenu } from '../shared/ui/LanguageMenu';
import { RecordState } from '../shared/ui/RecordState';
import { OfficeNavigation } from './OfficeNavigation';
import { signOut, useSession } from './session';
import { useWarehouseLive } from './use-warehouse-live';
import { useActiveWarehouse } from './use-active-warehouse';
import styles from './OfficeShell.module.css';

export function OfficeShell() {
  const { t } = useTranslation();
  const { session } = useSession();
  const warehouse = useActiveWarehouse();
  const { query: profile, photoUrl } = useOfficeProfile();
  const inbox = useInbox();
  const browserAlerts = useBrowserAlerts();
  const unopened = inboxItems(inbox.data?.pages).some(item => !item.openedAt);
  const live = useWarehouseLive(warehouse.warehouse?.id);
  const [drawerOpen, setDrawerOpen] = useState(false);
  if (!session) return null;

  const { role } = session.user;
  const name = profile.data?.name ?? session.user.name;

  return (
    <BrowserAlertsContext.Provider value={browserAlerts}>
    <div className={styles.shell + ' office-background'}>
      <a className="skip-link" href="#office-content"
        onClick={(event) => {
          event.preventDefault();
          document.getElementById('office-content')?.focus();
        }}>{t('skipToContent')}</a>
      <aside className={styles.sidebar}><OfficeNavigation warehouseId={warehouse.warehouse?.id} /></aside>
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
                <OfficeNavigation warehouseId={warehouse.warehouse?.id} onNavigate={() => setDrawerOpen(false)} />
              </Dialog.Content>
            </Dialog.Portal>
          </Dialog.Root>
          <div className={styles.warehouse} aria-live="polite">
            {warehouse.warehouse ? <bdi>{warehouse.warehouse.name}</bdi> : t(warehouse.title)}
          </div>
          <span className="live-status" data-connected={live} role="status">{t(live ? 'liveUpdates' : 'periodicUpdates')}</span>
          <div className={styles.accountControls}>
            <NavLink to="/inbox" className={styles.inboxTrigger + ' icon-button'} aria-label={t(unopened ? 'staffInboxUnopened' : 'staffInbox')}>
              <Bell size={21} aria-hidden="true" />
              {unopened && <span aria-hidden="true" />}
            </NavLink>
            <LanguageMenu />
            <DropdownMenu.Root>
              <DropdownMenu.Trigger className={styles.profileTrigger + ' icon-button'} aria-label={t('accountMenu')}>
                <ProfileAvatar name={name} photoUrl={photoUrl} />
              </DropdownMenu.Trigger>
              <DropdownMenu.Portal>
                <DropdownMenu.Content className="menu-content" align="end" sideOffset={8}>
                  <DropdownMenu.Label className="menu-label">
                    <bdi>{name}</bdi> · {t(role)}
                  </DropdownMenu.Label>
                  <DropdownMenu.Item className="menu-item" asChild>
                    <Link to="/settings"><UserRound size={16} aria-hidden="true" />{t('myAccount')}</Link>
                  </DropdownMenu.Item>
                  <DropdownMenu.Item className="menu-item" onSelect={() => void signOut()}>
                    <LogOut size={16} aria-hidden="true" />{t('signOut')}
                  </DropdownMenu.Item>
                </DropdownMenu.Content>
              </DropdownMenu.Portal>
            </DropdownMenu.Root>
          </div>
        </header>
        <main id="office-content" className={styles.content} tabIndex={-1}>
          <Suspense fallback={<RecordState state="loading" />}>
            <Outlet context={warehouse} />
          </Suspense>
        </main>
      </div>
    </div>
    </BrowserAlertsContext.Provider>
  );
}
