import { useTranslation } from 'react-i18next';
import type { AssignmentWarehouse } from '../settings-api';
import styles from './AccessSettings.module.css';

export function WarehouseAssignmentFields({ warehouses, ids, onChange }: {
  warehouses: AssignmentWarehouse[];
  ids: string[];
  onChange: (ids: string[]) => void;
}) {
  const { t } = useTranslation();
  return <fieldset className={styles.checks}>
    <legend>{t('assignedWarehouses')}</legend>
    {warehouses.length ? warehouses.map(warehouse => <label key={warehouse.id}>
      <input type="checkbox" checked={ids.includes(warehouse.id)}
        onChange={event => onChange(event.target.checked ? [...ids, warehouse.id] : ids.filter(id => id !== warehouse.id))} />
      <span><bdi>{warehouse.name}</bdi> <small className="muted-text"><bdi>{warehouse.code}</bdi></small></span>
    </label>) : <p className="muted-text">{t('noCompanyWarehouses')}</p>}
  </fieldset>;
}
