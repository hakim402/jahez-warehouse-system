import type { ReactNode } from 'react';
import { Boxes, PackageCheck, Truck } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import mark from '../../../../assets/jahez-icon.png';
import { LanguageMenu } from '../../../../shared/ui/LanguageMenu';
import styles from './SignInPage.module.css';

const operations = [
  { label: 'signInReceiving', Icon: PackageCheck },
  { label: 'signInInventory', Icon: Boxes },
  { label: 'signInDispatch', Icon: Truck },
] as const;

export function SignInCard({ title, help, children }: { title: string; help?: string; children: ReactNode }) {
  const { t } = useTranslation();
  const brand = <div className={styles.brand}><img src={mark} alt="" width="36" height="36" />{t('office')}</div>;

  return <main className={styles.page + ' office-background'}>
    <div className={styles.layout}>
      <aside className={styles.overview} aria-labelledby="office-auth-overview">
        {brand}
        <div className={styles.overviewContent}>
          <h2 id="office-auth-overview">{t('signInOverview')}</h2>
          <p>{t('signInOverviewHelp')}</p>
          <ul>{operations.map(({ label, Icon }) => <li key={label}>
            <span><Icon size={17} aria-hidden="true" /></span>{t(label)}
          </li>)}</ul>
        </div>
      </aside>
      <section className={styles.panel} aria-labelledby="office-auth-title">
        <div className={styles.toolbar}><div className={styles.mobileBrand}>{brand}</div><LanguageMenu /></div>
        <div className={styles.card}>
          <header className={styles.heading}>
            <h1 id="office-auth-title">{title}</h1>
            {help && <p>{help}</p>}
          </header>
          {children}
        </div>
      </section>
    </div>
  </main>;
}
