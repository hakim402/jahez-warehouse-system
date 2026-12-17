import {
  Boxes,
  ClipboardList,
  ClipboardCheck,
  FileUp,
  LayoutDashboard,
  Package,
  PackageCheck,
  ReceiptText,
  Settings,
  Truck,
  ChartNoAxesCombined,
  type LucideIcon,
} from "lucide-react";
import { useTranslation } from "react-i18next";
import { NavLink } from "react-router";
import icon from "../assets/jahez-icon.png";
import styles from "./OfficeShell.module.css";

type NavigationItem = { label: string; icon: LucideIcon; to: string; child?: NavigationItem };
const navigationGroups: NavigationItem[][] = [
  [
    { label: "dashboard", icon: LayoutDashboard, to: "/" },
    { label: "purchaseOrders", icon: ClipboardList, to: "/orders" },
    { label: "receiving", icon: PackageCheck, to: "/receiving",
      child: { label: "reviewQueue", icon: ClipboardCheck, to: "/receiving/reviews" } },
    { label: "inventory", icon: Boxes, to: "/inventory" },
    { label: "dispatch", icon: Truck, to: "/dispatch" },
  ],
  [
    { label: "catalog", icon: Package, to: "/catalog" },
    { label: "expenses", icon: ReceiptText, to: "/expenses" },
    { label: "invoiceImports", icon: FileUp, to: "/imports" },
    { label: "reportsExports", icon: ChartNoAxesCombined, to: "/reports" },
  ],
];

export function OfficeNavigation({ onNavigate }: { onNavigate?: () => void }) {
  const { t } = useTranslation();
  return (
    <>
      <NavLink to="/" className={styles.brand} onClick={onNavigate}>
        <span className={styles.brandIcon}>
          <img src={icon} alt="" width="24" height="17" />
        </span>
        {t("office")}
      </NavLink>
      <nav className={styles.navigation} aria-label={t("navigation")}>
        {navigationGroups.map((group) => (
          <div className={styles.navGroup} key={group[0].label}>
            {group.map(({ label, icon: Icon, to, child }) => (
              <div className={child ? styles.navBranch : undefined} key={label}>
                <NavLink
                  to={to}
                  end={to === "/" || Boolean(child)}
                  className={styles.navItem}
                  onClick={onNavigate}
                >
                  <Icon size={17} aria-hidden="true" />
                  {t(label)}
                </NavLink>
                {child && <NavLink to={child.to} className={styles.navItem + " " + styles.navChild} onClick={onNavigate}>
                  <child.icon size={15} aria-hidden="true" />
                  {t(child.label)}
                </NavLink>}
              </div>
            ))}
          </div>
        ))}
        <NavLink to="/settings" onClick={onNavigate}
          className={styles.navItem + " " + styles.settings}
        >
          <Settings size={17} aria-hidden="true" />
          {t("settings")}
        </NavLink>
      </nav>
    </>
  );
}
