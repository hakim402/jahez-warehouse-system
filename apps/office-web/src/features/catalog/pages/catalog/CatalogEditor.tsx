import { useMutation, useQueryClient } from '@tanstack/react-query';
import { Trash2, Upload, X } from 'lucide-react';
import { useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { photoSource } from '../../../../shared/photo-source';
import { internationalNumber } from '../../../../shared/phone-number';
import { ApiError } from '../../../../api/client';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { isUploadedProductPhoto, ProductPhoto } from '../../../../shared/ui/ProductPhoto';
import uploadStyles from '../../../files/components/InvoiceField.module.css';
import { OfficeDialog } from '../../../../shared/ui/OfficeDialog';
import { saveCatalogRecord, type Party, type PartyKind, type Product } from '../../catalog-api';
import { canUploadPhoto, photoAccept, optimizePhoto } from '../../../../shared/files/optimize-photo';
import styles from './CatalogPage.module.css';

export type CatalogEditorState = { kind: 'product'; record?: Product } | { kind: PartyKind; record?: Party };
export const catalogAction = {
  product: { add: 'addProduct', edit: 'editProduct' },
  supplier: { add: 'addSupplier', edit: 'editSupplier' },
  customer: { add: 'addCustomer', edit: 'editCustomer' },
} as const;

const productFields = ['nameEn', 'nameAr', 'nameCn', 'modelNo', 'sku'] as const;
const partyFields = {
  customer: ['name', 'nameCn', 'defaultWhatsAppNumber', 'email', 'shippingMark', 'address'],
  supplier: ['name', 'nameCn', 'contactPerson', 'defaultWhatsAppNumber', 'wechatId', 'email', 'shippingMark', 'address'],
} as const;
const photoLabels = { product: 'productPhoto', customer: 'customerPhoto', supplier: 'supplierPhoto' } as const;

export function CatalogEditor({ editor, queryKey, onClose, returnFocus, onSaved, initialFields }: {
  editor: CatalogEditorState;
  queryKey: readonly unknown[];
  onClose: () => void;
  returnFocus?: () => HTMLElement | null;
  onSaved?: (record: Party | Product) => void;
  initialFields?: { name?: string; shippingMark?: string };
}) {
  const { t } = useTranslation();
  const cache = useQueryClient();
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [failure, setFailure] = useState<string>();
  const [failureDetails, setFailureDetails] = useState<string[]>([]);
  const photoInput = useRef<HTMLInputElement>(null);
  const photoSelection = useRef(0);
  const [preparingPhoto, setPreparingPhoto] = useState(false);
  const [photo, setPhoto] = useState<{ original: File; upload: File }>();
  const [photoUrl, setPhotoUrl] = useState(editor.record?.photoUrl ?? '');
  const [draggingPhoto, setDraggingPhoto] = useState(false);
  const uploaded = isUploadedProductPhoto(photoUrl);
  const savedPhotoUrl = photoUrl === editor.record?.photoUrl ? photoUrl : null;
  const mutation = useMutation({
    mutationFn: (record: Parameters<typeof saveCatalogRecord>[0]) => saveCatalogRecord(record, editor.record?.id, photo?.upload),
    onSuccess: async record => {
      await cache.invalidateQueries({ queryKey });
      void cache.invalidateQueries({ queryKey: ['trash'] });
      onSaved?.(record);
      onClose();
    },
  });

  async function selectPhoto(file: File | undefined) {
    if (!file) return;
    const selection = ++photoSelection.current;
    const valid = canUploadPhoto(file);
    setPreparingPhoto(valid);
    setErrors(previous => ({ ...previous, photo: valid ? '' : 'productPhotoInvalid' }));
    if (!valid) return;

    const upload = await optimizePhoto(file);
    if (selection !== photoSelection.current) return;
    setPhoto({ original: file, upload });
    setPreparingPhoto(false);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (mutation.isPending || preparingPhoto) return;
    const form = event.currentTarget;
    const fields = new FormData(form);
    const value = (key: string) => String(fields.get(key) ?? '').trim() || null;
    const formErrors: Record<string, string> = {};
    const image = photo ? null : photoUrl.trim() || null;
    const record = editor.kind === 'product' ? {
      nameEn: value('nameEn'), nameAr: value('nameAr'), nameCn: value('nameCn'),
      modelNo: value('modelNo'), sku: value('sku'), photoUrl: image,
    } : {
      type: editor.kind,
      name: value('name') ?? '', nameCn: value('nameCn'), shippingMark: value('shippingMark'),
      email: value('email'), address: value('address'),
      defaultWhatsAppNumber: value('defaultWhatsAppNumber'), contactPerson: value('contactPerson'), wechatId: value('wechatId'),
      photoUrl: image,
    };
    if ('type' in record) {
      if (!record.name) formErrors.name = 'nameRequired';
      if (record.defaultWhatsAppNumber && !internationalNumber.test(record.defaultWhatsAppNumber)) {
        formErrors.defaultWhatsAppNumber = 'approvalNumberError';
      }
      if (record.email && (record.email.length > 254 || !/^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(record.email))) {
        formErrors.email = 'catalogEmailInvalid';
      }
    } else {
      if (!record.nameEn && !record.nameAr && !record.nameCn) formErrors.nameEn = 'productNameRequired';
    }
    if (errors.photo) formErrors.photo = errors.photo;
    if (image && image !== editor.record?.photoUrl && !photoSource(image)) {
      formErrors.photoUrl = 'photoUrlInvalid';
    }
    setErrors(formErrors);
    setFailure(undefined);
    setFailureDetails([]);
    if (Object.keys(formErrors).length) {
      requestAnimationFrame(() => form.querySelector<HTMLElement>('[aria-invalid="true"]')?.focus());
      return;
    }
    try {
      await mutation.mutateAsync(record);
    } catch (error) {
      if (error instanceof ApiError && error.details.code === 'PRODUCT_SKU_EXISTS') {
        setErrors({ sku: 'productSkuExists' });
        requestAnimationFrame(() => form.querySelector<HTMLElement>('[name="sku"]')?.focus());
        return;
      }
      setFailure(error instanceof ApiError && error.status === 413 && photo ? 'productPhotoInvalid' :
        error instanceof ApiError && error.status === 403 ? 'restricted' :
        error instanceof ApiError && error.status === 409 ? 'conflict' :
          error instanceof ApiError && error.status === 400 ? 'validationFailed' : 'saveFailed');
      if (error instanceof ApiError && [400, 409].includes(error.status)) setFailureDetails(error.validationMessages);
    }
  }

  const fields = editor.kind === 'product'
    ? productFields.map(name => ({ name, initial: editor.record?.[name] }))
    : partyFields[editor.kind].map(name => ({ name, initial: editor.record?.[name] ??
      (name === 'name' || name === 'shippingMark' ? initialFields?.[name] : undefined) }));
  const title = t(catalogAction[editor.kind][editor.record ? 'edit' : 'add']);
  const removePhotoLabel = t(errors.photo ? 'clearProductPhotoSelection' : 'removeProductPhoto');

  return (
    <OfficeDialog returnFocus={returnFocus} title={title} onClose={onClose} busy={mutation.isPending}>
      <form onSubmit={submit} noValidate>
        <fieldset className={'office-dialog-body ' + styles.editorFields} disabled={mutation.isPending}>
          {fields.map(({ name, initial }) => {
            const type = name === 'defaultWhatsAppNumber' ? 'tel' : name === 'email' ? 'email' : 'text';
            const full = editor.kind === 'product' && name === 'nameCn';
            const placeholder = name === 'sku' ? t('sku') + ' (' + t('optional') + ')' : undefined;
            return <div key={name} className={full ? styles.fullField : undefined}>
              <LabeledField label={t(name === 'defaultWhatsAppNumber' ? 'catalogWhatsAppNumber' : name)}
                placeholder={placeholder}
                error={errors[name] && t(errors[name])}>
                {props => <input {...props} name={name} type={type} autoComplete="off"
                  dir={type === 'text' ? 'auto' : 'ltr'} defaultValue={initial ?? ''}
                  maxLength={name === 'sku' ? 128 : type === 'email' ? 254 : undefined} />}
              </LabeledField>
            </div>;
          })}
          <div className={styles.fullField + ' ' + styles.photoFields}>
            <LabeledField control="custom" hiddenLabel label={t(photoLabels[editor.kind])} error={errors.photo && t(errors.photo)}>
              {(props) => <div>
                <input {...props} ref={photoInput} className={uploadStyles.fileInput} type="file" accept={photoAccept}
                  onChange={event => { selectPhoto(event.currentTarget.files?.[0]); event.currentTarget.value = ''; }} />
                <label htmlFor={props.id} className={uploadStyles.dropzone + ' ' + styles.photoDropzone} data-drag={draggingPhoto || undefined}
                  onDragOver={event => { event.preventDefault(); if (!mutation.isPending) setDraggingPhoto(true); }}
                  onDragLeave={() => setDraggingPhoto(false)}
                  onDrop={event => {
                    event.preventDefault();
                    setDraggingPhoto(false);
                    if (!mutation.isPending) selectPhoto(event.dataTransfer.files[0]);
                  }}>
                  <span className={styles.photoIcon}><Upload size={18} aria-hidden="true" /></span>
                  <div className={styles.photoCopy}>
                    <strong>{t('uploadProductPhoto')}</strong>
                    <span>{t('productPhotoFormats')}</span>
                  </div>
                </label>
              </div>}
            </LabeledField>
            {preparingPhoto && <small role="status">{t('preparingProductPhoto')}</small>}
            {(photo || savedPhotoUrl || errors.photo) && <div className={styles.photoSelection}>
              {(photo || savedPhotoUrl) && <ProductPhoto photoUrl={savedPhotoUrl} file={photo?.upload} />}
              {photo && <bdi>{photo.original.name}</bdi>}
              <button type="button" className={'icon-button ' + styles.removePhoto}
                aria-label={removePhotoLabel} title={removePhotoLabel} onClick={() => {
                  ++photoSelection.current;
                  setPreparingPhoto(false);
                  if (!errors.photo) {
                    if (photo) setPhoto(undefined);
                    else setPhotoUrl('');
                  }
                  setErrors(previous => ({ ...previous, photo: '', photoUrl: '' }));
                  photoInput.current?.focus();
                }}>
                {errors.photo ? <X size={18} aria-hidden="true" /> : <Trash2 size={18} aria-hidden="true" />}
              </button>
            </div>}
            {!photo && !uploaded && <LabeledField label={t('photoUrl')} placeholder={t('catalogPhotoUrlPlaceholder')}
              error={errors.photoUrl && t(errors.photoUrl)}>
              {(props) => <input {...props} type="text" dir="ltr" autoComplete="off" value={photoUrl}
                onChange={event => {
                  ++photoSelection.current;
                  setPreparingPhoto(false);
                  setPhotoUrl(event.currentTarget.value);
                  setErrors(previous => ({ ...previous, photo: '' }));
                }} />}
            </LabeledField>}
          </div>
          {failure && <p className={'field-error ' + styles.fullField} role="alert">{t(failure)}</p>}
          {failureDetails.length > 0 && <p className={'field-error ' + styles.fullField}>{failureDetails.join(' ')}</p>}
        </fieldset>
        <div className="office-dialog-actions">
          <button type="button" className="button" disabled={mutation.isPending} onClick={onClose}>{t('cancel')}</button>
          <button type="submit" className="button button-primary" disabled={mutation.isPending || preparingPhoto}>
            {t(mutation.isPending ? 'saving' : 'save')}
          </button>
        </div>
      </form>
    </OfficeDialog>
  );
}
