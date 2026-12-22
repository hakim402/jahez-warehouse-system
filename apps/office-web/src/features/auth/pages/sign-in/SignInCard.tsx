import type { ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import wordmark from '../../../../assets/jahez-wordmark.png';
import { LanguageMenu } from '../../../../shared/ui/LanguageMenu';
import styles from './SignInPage.module.css';

export function SignInCard({ title, help, children }: { title: string; help?: string; children: ReactNode }) {
  const { t } = useTranslation();

  return <main className={styles.page + ' office-background'}>
    <div className={styles.language}><LanguageMenu showIcon={false} /></div>
    <section className={styles.card + ' surface'} aria-labelledby="office-auth-title">
      <header className={styles.heading}>
        <img src={wordmark} className={styles.logo} alt={t('office')} width="110" height="105" />
        <h1 id="office-auth-title">{title}</h1>
        {help && <p>{help}</p>}
      </header>
      {children}
    </section>
  </main>;
}
