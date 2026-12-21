import { Eye } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import actions from '../../../shared/ui/RowActions.module.css';
import styles from '../pages/Imports.module.css';
import { importedRecordPath, type ImportKind } from '../imports-api';

export function ImportedRecordLink({ kind, id }: { kind: ImportKind; id: string }) {
  const { t } = useTranslation();
  return <Link className={actions.edit + ' ' + styles.recordAction} to={importedRecordPath(kind, id)}>
    <Eye size={15} aria-hidden="true" />{t(kind === 'purchase' ? 'importViewOrder' : 'importViewExpense')}
  </Link>;
}
