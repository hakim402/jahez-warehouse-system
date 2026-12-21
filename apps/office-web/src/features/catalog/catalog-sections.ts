export const catalogSections = [
  { kind: 'product', label: 'products', to: '/catalog/products' },
  { kind: 'customer', label: 'customers', to: '/catalog/customers' },
  { kind: 'supplier', label: 'suppliers', to: '/catalog/suppliers' },
] as const;

export type CatalogSection = (typeof catalogSections)[number];
