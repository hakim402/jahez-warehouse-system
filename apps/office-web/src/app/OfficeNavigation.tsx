import { useEffect, useId, useState } from 'react';
import {
  Boxes, ChartNoAxesCombined, ChevronDown, ClipboardList, FileUp, LayoutDashboard,
  Package, PackageCheck, ReceiptText, Settings, Trash2, Truck, type LucideIcon,
} from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, NavLink, useLocation } from 'react-router';
import icon from '../assets/jahez-icon.png';
import { useImportCounts } from '../features/imports/imports-api';
import { catalogSections } from '../features/catalog/catalog-sections';
import { useDashboardReviews, useWarehouseReviews } from '../features/receiving/reviews/review-api';
import { useSession } from './session';
import styles from './OfficeShell.module.css';

type Destination = { label: string; to: string };
type Branch = Destination & { children: readonly Destination[] };
type MenuItem = (Destination | Branch) & { icon: LucideIcon };

const warehouseItems: MenuItem[] = [
  { label: 'purchaseOrders', icon: ClipboardList, to: '/orders' },
  { label: 'receiving', icon: PackageCheck, to: '/receiving', children: [
    { label: 'expectedDeliveries', to: '/receiving' },
    { label: 'reviewQueue', to: '/receiving/reviews' },
    { label: 'discrepancies', to: '/receiving?tab=findings' },
  ] },
  { label: 'inventory', icon: Boxes, to: '/inventory', children: [
    { label: 'balances', to: '/inventory' },
    { label: 'reviewHeldReceipts', to: '/inventory?tab=held' },
    { label: 'movements', to: '/inventory?tab=movements' },
    { label: 'age', to: '/inventory?tab=age' },
  ] },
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

function MenuBranch({ item, onNavigate, warehouseId }: MenuProps & { item: Branch & { icon: LucideIcon } }) {
  const { t } = useTranslation();
  const { pathname, search } = useLocation();
  const path = pathname.replace(/\/$/, '');
  const receiptDetail = item.to === '/receiving' && path.startsWith('/receipts/');
  const inBranch = path === item.to || path.startsWith(item.to + '/') || receiptDetail;
  const tab = new URLSearchParams(search).get('tab');
  const selected = item.children.find(child => child.to.includes('?') && child.to === path + '?tab=' + tab)
    ?? item.children.find(child => child.to !== item.to && (path === child.to || path.startsWith(child.to + '/')))
    ?? (path === item.to ? item.children[0] : undefined);
  const [open, setOpen] = useState(inBranch || item.to !== '/inventory');
  useEffect(() => {
    if (inBranch) setOpen(true);
  }, [inBranch, path, selected?.to]);
  const id = useId();
  return <div>
    <button type="button" className={styles.navItem} data-in-branch={inBranch || undefined}
      aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>
      <item.icon size={17} aria-hidden="true" />{t(item.label)}
      <ChevronDown size={15} aria-hidden="true" className={styles.chevron} />
    </button>
    <div id={id} className={styles.children} hidden={!open}>
      {item.children.map(child => <Link key={child.to} to={child.to}
        className={styles.navItem + ' ' + styles.navChild} onClick={onNavigate}
        aria-current={child === selected ? 'page' : undefined}>
        <span>{t(child.label)}</span>
        {child.label === 'reviewQueue' && open && <ReviewBadge warehouseId={warehouseId} />}
      </Link>)}
    </div>
  </div>;
}

export function OfficeNavigation({ onNavigate, warehouseId }: MenuProps) {
  const { t } = useTranslation();
  const { session } = useSession();
  const counts = useImportCounts(warehouseId);
  function link({ label, icon: Icon, to }: MenuItem) {
    return <NavLink key={to} to={to} end={to === '/'} className={styles.navItem} onClick={onNavigate}>
      <Icon size={17} aria-hidden="true" />{t(label)}
      {to === '/imports' && !counts.isError && Boolean(counts.data?.unopened) && <span className={styles.badge}
        aria-label={t('importUnopenedCount', { count: counts.data!.unopened })}>{counts.data!.unopened}</span>}
    </NavLink>;
  }
  return <>
    <NavLink to="/" className={styles.brand} onClick={onNavigate}>
      <span className={styles.brandIcon}><img src={icon} alt="" width="24" height="17" /></span>{t('office')}
    </NavLink>
    <nav className={styles.navigation} aria-label={t('navigation')}>
      {link({ label: 'dashboard', icon: LayoutDashboard, to: '/' })}
      {[{ label: 'reviewWarehouse', items: warehouseItems }, { label: 'officeSection', items: officeItems }].map(group =>
        <div key={group.label} className={styles.navGroup}>
          <h2 className={styles.groupLabel}>{t(group.label)}</h2>
          {group.items.map(item => 'children' in item
            ? <MenuBranch key={item.to} item={item} onNavigate={onNavigate} warehouseId={warehouseId} />
            : link(item))}
        </div>)}
      <div className={styles.navFooter}>
        {session?.user.role === 'owner' && link({ label: 'trash', icon: Trash2, to: '/trash' })}
        {link({ label: 'settings', icon: Settings, to: '/settings' })}
      </div>
    </nav>
  </>;
}
