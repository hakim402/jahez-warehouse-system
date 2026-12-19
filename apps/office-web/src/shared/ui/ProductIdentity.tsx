import { ProductPhoto } from './ProductPhoto';
import { useRecordFormat } from '../format-record';
import { productName, type ProductNames } from '../product-name';

export function ProductIdentity({ product, showModel = true, previewPhoto = false }: { showModel?: boolean; previewPhoto?: boolean; product: ProductNames & { modelNo?: string | null; photoUrl?: string | null } }) {
  const format = useRecordFormat();
  const name = productName(product, format.language) || product.modelNo || '—';
  return <span className="product-identity">
    <ProductPhoto photoUrl={product.photoUrl} previewName={previewPhoto ? name : undefined} />
    <span><bdi>{name}</bdi>{showModel && product.modelNo && <bdi className="secondary-line">{product.modelNo}</bdi>}</span>
  </span>;
}
