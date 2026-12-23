import { useId, useState } from 'react';
import {
  Bell, Boxes, ChartNoAxesCombined, ChevronDown, ClipboardCheck, ClipboardList, FileUp, LayoutDashboard,
  LogOut, Package, PackageCheck, ReceiptText, Settings, Trash2, Truck, type LucideIcon,
} from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, NavLink, useLocation } from 'react-router';
import icon from '../assets/jahez-icon.png';
import { useImportCounts } from '../features/imports/imports-api';
import { catalogSections } from '../features/catalog/catalog-sections';
import { useDashboardReviews, useWarehouseReviews } from '../features/receiving/reviews/review-api';
import { reviewQueuePath } from '../features/receiving/reviews/review-paths';
import { signOut, useSession } from './session';
import styles from './OfficeShell.module.css';

type Destination = { label: string; to: string };
type Branch = Destination & { children: readonly Destination[] };
type MenuItem = (Destination | Branch) & { icon: LucideIcon };

const warehouseItems: MenuItem[] = [
  { label: 'purchaseOrders', icon: ClipboardList, to: '/orders' },
  { label: 'receiving', icon: PackageCheck, to: '/receiving' },
  { label: 'reviewQueue', icon: ClipboardCheck, to: reviewQueuePath },
  { label: 'inventory', icon: Boxes, to: '/inventory' },
  { label: 'dispatch', icon: Truck, to: '/dispatch' },
];
const officeItems: MenuItem[] = [
  { label: 'catalog', icon: Package, to: '/catalog', children: catalogSections },
  { label: 'expenses', icon: ReceiptText, to: '/expenses' },
  { label: 'invoiceImports', icon: FileUp, to: '/imports' },
  { label: 'reportsExports', icon: ChartNoAxesCombined, to: '/reports' },
];

function ReviewBadge({ warehouseId }: { warehouseId?: string }) {
  const { session } = useSession();
  const { t, i18n } = useTranslation();
  const isOwner = session?.user.role === 'owner';
  const dashboard = useDashboardReviews('', 'open');
  const warehouse = useWarehouseReviews(!isOwner && warehouseId ? warehouseId : '');
  const query = isOwner ? dashboard : warehouse;
  if (query.isError) return null;

  const userId = session?.user.id;
  const actionable = isOwner
    ? dashboard.data?.pages.flatMap(page => page.reviews).filter(review => review.nextActor?.kind === 'owner' ||
      (review.nextActor?.kind === 'reviewer' && review.assignee?.id === userId))
    : warehouse.data?.pages.flatMap(page => page.reviews).filter(review =>
      review.assigneeId === userId && review.status !== 'approved' && review.status !== 'returned');
  const count = new Set(actionable?.map(review => review.id)).size;
  if (!count) return null;
  const value = count.toLocaleString(i18n.resolvedLanguage) + (query.hasNextPage ? '+' : '');
  return <span className={styles.badge}><bdi aria-hidden="true">{value}</bdi>
    <span className="sr-only">{t('reviewActionCount', { value })}</span></span>;
}

type MenuProps = { onNavigate?: () => void; warehouseId?: string };

function MenuBranch({ item, onNavigate }: MenuProps & { item: Branch & { icon: LucideIcon } }) {
  const { t } = useTranslation();
  const { pathname } = useLocation();
  const path = pathname.replace(/\/$/, '');
  const inBranch = path === item.to || path.startsWith(item.to + '/');
  const selected = item.children.find(child => child.to === path);
  const [open, setOpen] = useState(false);
  const id = useId();
  return <div>
    <button type="button" className={styles.navItem} data-in-branch={inBranch || undefined}
      aria-expanded={open} aria-controls={id} onClick={() => setOpen(current => !current)}>
      <item.icon size={17} aria-hidden="true" />{t(item.label)}
      <ChevronDown size={15} aria-hidden="true" className={styles.chevron} />
    </button>
    <div id={id} className={styles.children} hidden={!open}>
      {item.children.map(child => <Link key={child.to} to={child.to}
        className={styles.navItem + ' ' + styles.navChild} onClick={onNavigate}
        aria-current={child === selected ? 'page' : undefined}>
        <span>{t(child.label)}</span>
      </Link>)}
    </div>
  </div>;
}

export function OfficeNavigation({ onNavigate, warehouseId, unreadCount }: MenuProps & { unreadCount: number }) {
  const { t, i18n } = useTranslation();
  const { session } = useSession();
  const counts = useImportCounts(warehouseId);
  function link({ label, icon: Icon, to }: MenuItem) {
    const inboxBadge = to === '/inbox' && unreadCount > 0;
    return <NavLink key={to} to={to} end={to === '/'} className={styles.navItem} onClick={onNavigate}
      aria-label={inboxBadge ? t('staffBellUnread', { count: unreadCount }) : undefined}>
      <Icon size={17} aria-hidden="true" />{t(label)}
      {to === reviewQueuePath && <ReviewBadge warehouseId={warehouseId} />}
      {to === '/imports' && !counts.isError && Boolean(counts.data?.unopened) && <span className={styles.badge}
        aria-label={t('importUnopenedCount', { count: counts.data!.unopened })}>{counts.data!.unopened}</span>}
      {inboxBadge && <bdi className={styles.badge} aria-hidden="true">
        {Math.min(unreadCount, 99).toLocaleString(i18n.resolvedLanguage)}{unreadCount > 99 ? '+' : ''}
      </bdi>}
    </NavLink>;
  }
  return <>
    <NavLink to="/" className={styles.brand} onClick={onNavigate}>
      <span className={styles.brandIcon}><img src={icon} alt="" width="24" height="17" /></span>{t('office')}
    </NavLink>
    <nav className={styles.navigation} aria-label={t('navigation')}>
      <div className={styles.navLinks}>
        {link({ label: 'dashboard', icon: LayoutDashboard, to: '/' })}
        {[{ label: 'reviewWarehouse', items: warehouseItems }, { label: 'officeSection', items: officeItems }].map(group =>
          <div key={group.label}>
            <h2 className={styles.groupLabel}>{t(group.label)}</h2>
            {group.items.map(item => 'children' in item
              ? <MenuBranch key={item.to} item={item} onNavigate={onNavigate} />
              : link(item))}
          </div>)}
        <div>
          <h2 className={styles.groupLabel}>{t('otherSection')}</h2>
          {link({ label: 'staffNotifications', icon: Bell, to: '/inbox' })}
          {session?.user.role === 'owner' && link({ label: 'trash', icon: Trash2, to: '/trash' })}
        </div>
      </div>
      <div className={styles.navFooter}>
        {link({ label: 'settings', icon: Settings, to: '/settings' })}
        <button type="button" className={'icon-button ' + styles.signOut} aria-label={t('signOut')}
          title={t('signOut')} onClick={() => void signOut()}>
          <LogOut className="rtl-icon" size={18} aria-hidden="true" />
        </button>
      </div>
    </nav>
  </>;
}
