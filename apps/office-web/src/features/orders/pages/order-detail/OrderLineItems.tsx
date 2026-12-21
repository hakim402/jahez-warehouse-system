import { useTranslation } from 'react-i18next';
import { useRecordFormat } from '../../../../shared/format-record';
import { ProductIdentity } from '../../../../shared/ui/ProductIdentity';
import { RecordState } from '../../../../shared/ui/RecordState';
import cardStyles from '../../../../shared/ui/RecordCards.module.css';
import type { Product } from '../../../catalog/catalog-api';
import type { OrderLine } from '../../order-api';
import styles from './OrderDetailPage.module.css';

export function OrderLineItems({ lines, products }: { lines: OrderLine[]; products: ReadonlyMap<string, Product> }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const identity = (line: OrderLine) => {
    const product = products.get(line.productId);
    return <ProductIdentity previewPhoto product={{
      nameEn: product ? product.nameEn : line.productId,
      nameAr: product?.nameAr ?? null,
      nameCn: product?.nameCn ?? null,
      photoUrl: product?.photoUrl,
      modelNo: [...new Set([product?.sku, product?.modelNo].filter(Boolean))].join(' · '),
    }} />;
  };
  const metrics = [
    { label: 'cartons', value: (line: OrderLine) => format.quantity(line.cartons) },
    { label: 'unitsPerCartonShort', value: (line: OrderLine) => format.quantity(line.qtyPerCarton) },
    { label: 'units', value: (line: OrderLine) => format.quantity(line.qty) },
    { label: 'unitPrice', value: (line: OrderLine) => format.unitPrice(line.unitPrice) },
    { label: 'amount', value: (line: OrderLine) => format.amount(line.amount) },
  ];
  return <section className={'surface workspace-panel ' + styles.lineItems} aria-labelledby="order-lines">
    <h2 id="order-lines" className={styles.lineHeading}>{t('lineItems')} <span>{format.quantity(lines.length)}</span></h2>
    {lines.length ? <>
      <div className={'table-scroll ' + styles.lineTable} role="region" tabIndex={0} aria-labelledby="order-lines">
        <table className="records-table">
          <thead><tr>
            <th scope="col">{t('product')}</th>
            {metrics.map(({ label }) => <th key={label} scope="col" className={styles.numeric}
              aria-label={label === 'unitsPerCartonShort' ? t('unitsPerCarton') : undefined}>{t(label)}</th>)}
          </tr></thead>
          <tbody>{lines.map(line => <tr key={line.id}>
            <td>{identity(line)}</td>
            {metrics.map(({ label, value }) => <td key={label} className={styles.numeric}><bdi>{value(line)}</bdi></td>)}
          </tr>)}</tbody>
        </table>
      </div>
      <ul className={cardStyles.cards + ' ' + styles.lineCards} aria-labelledby="order-lines">
        {lines.map(line => <li key={line.id}>
          {identity(line)}
          <dl className={styles.lineMetrics}>
            {metrics.map(({ label, value }) => <div key={label}>
              <dt>{t(label === 'unitsPerCartonShort' ? 'unitsPerCarton' : label)}</dt><dd><bdi>{value(line)}</bdi></dd>
            </div>)}
          </dl>
        </li>)}
      </ul>
    </> : <RecordState state="empty" />}
  </section>;
}
