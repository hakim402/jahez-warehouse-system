import { ProductPhoto } from './ProductPhoto';
import { useRecordFormat } from '../format-record';
import { productName, type ProductNames } from '../product-name';

export function ProductIdentity({ product, showModel = true }: { showModel?: boolean; product: ProductNames & { modelNo?: string | null; photoUrl?: string | null } }) {
  const format = useRecordFormat();
  return <span className="product-identity">
    <ProductPhoto photoUrl={product.photoUrl} />
    <span><bdi>{productName(product, format.language) || product.modelNo || '—'}</bdi>{showModel && product.modelNo && <bdi className="secondary-line">{product.modelNo}</bdi>}</span>
  </span>;
}
