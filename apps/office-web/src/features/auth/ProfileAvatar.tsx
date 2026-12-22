import { UserRound } from 'lucide-react';
import styles from './ProfileAvatar.module.css';

export function ProfileAvatar({ name, photoUrl }: { name: string; photoUrl?: string }) {
  const initials = name.trim().split(/\s+/u, 2).map(part => Array.from(part)[0] ?? '').join('').toUpperCase();
  return <span className={styles.avatar} aria-hidden="true">
    {photoUrl ? <img src={photoUrl} alt="" /> : initials || <UserRound size={18} />}
  </span>;
}
