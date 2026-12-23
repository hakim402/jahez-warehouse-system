import { useId, useState } from 'react';
import {
  Bell, Boxes, ChartNoAxesCombined, ChevronDown, ClipboardCheck, ClipboardList, FileUp, LayoutDashboard,
  LogOut, Package, PackageCheck, ReceiptText, Settings, Trash2, Truck, type LucideIcon,
} from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, NavLink, useLocation } from 'react-router';
import icon from '../assets/jahez-icon.png';
import { catalogSections } from '../features/catalog/catalog-sections';
import { useNotificationAction, type AttentionCategory, type AttentionCount } from '../features/notifications/inbox-api';
import { reviewQueuePath } from '../features/receiving/reviews/review-paths';
import { signOut, useSession } from './session';
import { warehouseBookmark } from './workspace-routes';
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

const attentionCategories: Record<string, AttentionCategory | undefined> = {
  '/receiving': 'receiving', '/dispatch': 'dispatch', '/imports': 'imports',
};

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

export function OfficeNavigation({ onNavigate, warehouseId, unreadCount, attention, attentionThrough }: MenuProps & {
  unreadCount: number; attention?: AttentionCount[]; attentionThrough?: string;
}) {
  const { t, i18n } = useTranslation();
  const { session } = useSession();
  const action = useNotificationAction();
  function link({ label, icon: Icon, to }: MenuItem) {
    const inboxBadge = to === '/inbox' && unreadCount > 0;
    const category = attentionCategories[to];
    const count = attention?.find(row => row.warehouseId === warehouseId && row.category === category)?.count ?? 0;
    const row = <NavLink key={to} to={to} end={to === '/'} className={styles.navItem} onClick={onNavigate}
      aria-label={inboxBadge ? t('staffBellUnread', { count: unreadCount }) : undefined}>
      <Icon size={17} aria-hidden="true" />{t(label)}
      {inboxBadge && <bdi className={styles.badge} aria-hidden="true">
        {Math.min(unreadCount, 99).toLocaleString(i18n.resolvedLanguage)}{unreadCount > 99 ? '+' : ''}
      </bdi>}
    </NavLink>;
    if (!count || !category || !warehouseId || !attentionThrough) return row;

    const destination = category === 'receiving' ? reviewQueuePath : to;
    return <div key={to} className={styles.attentionRow}>
      {row}
      <Link to={warehouseBookmark(destination, warehouseId)} className={styles.attentionBadge}
        aria-label={t('staffAttentionBadge', { section: t(label), count })}
        onClick={event => {
          if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
          action.mutate({ kind: 'readAttention', warehouseId, category, through: attentionThrough });
          onNavigate?.();
        }}>
        <bdi className={styles.badge} aria-hidden="true">{count.toLocaleString(i18n.resolvedLanguage)}</bdi>
      </Link>
    </div>;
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
