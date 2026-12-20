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
import { canUploadCatalogPhoto, catalogPhotoAccept, optimizeCatalogPhoto } from '../../catalog-photo';
import styles from './CatalogPage.module.css';

export type CatalogEditorState = { kind: 'product'; record?: Product } | { kind: PartyKind; record?: Party };
export const catalogAction = {
  product: { add: 'addProduct', edit: 'editProduct' },
  supplier: { add: 'addSupplier', edit: 'editSupplier' },
  customer: { add: 'addCustomer', edit: 'editCustomer' },
} as const;

export function CatalogEditor({ editor, queryKey, onClose }: {
  editor: CatalogEditorState;
  queryKey: readonly unknown[];
  onClose: () => void;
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
  const [photoUrl, setPhotoUrl] = useState(editor.kind === 'product' ? editor.record?.photoUrl ?? '' : '');
  const [draggingPhoto, setDraggingPhoto] = useState(false);
  const uploaded = isUploadedProductPhoto(photoUrl);
  const savedPhotoUrl = editor.kind === 'product' && photoUrl === editor.record?.photoUrl ? photoUrl : null;
  const mutation = useMutation({
    mutationFn: (record: Parameters<typeof saveCatalogRecord>[0]) => saveCatalogRecord(record, editor.record?.id, photo?.upload),
    onSuccess: async () => {
      await cache.invalidateQueries({ queryKey });
      if (editor.kind === 'product') void cache.invalidateQueries({ queryKey: ['trash'] });
      onClose();
    },
  });

  async function selectPhoto(file: File | undefined) {
    if (!file) return;
    const selection = ++photoSelection.current;
    const valid = canUploadCatalogPhoto(file);
    setPreparingPhoto(valid);
    setErrors(previous => ({ ...previous, photo: valid ? '' : 'productPhotoInvalid' }));
    if (!valid) return;

    const upload = await optimizeCatalogPhoto(file);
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
    const record = editor.kind === 'product' ? {
      nameEn: value('nameEn'), nameAr: value('nameAr'), nameCn: value('nameCn'),
      modelNo: value('modelNo'), sku: value('sku'), photoUrl: photo ? null : photoUrl.trim() || null,
    } : {
      type: editor.kind,
      name: value('name') ?? '', nameCn: value('nameCn'), shippingMark: value('shippingMark'),
      phone: value('phone'), address: value('address'),
      defaultWhatsAppNumber: value('defaultWhatsAppNumber'), contactPerson: value('contactPerson'), wechatId: value('wechatId'),
    };
    if ('type' in record) {
      if (!record.name) formErrors.name = 'nameRequired';
      if (record.defaultWhatsAppNumber && !internationalNumber.test(record.defaultWhatsAppNumber)) {
        formErrors.defaultWhatsAppNumber = 'approvalNumberError';
      }
    } else {
      if (errors.photo) formErrors.photo = errors.photo;
      if (!record.nameEn && !record.nameAr && !record.nameCn) formErrors.nameEn = 'productNameRequired';
      if (record.photoUrl && !photoSource(record.photoUrl) &&
        (editor.kind !== 'product' || editor.record?.photoUrl !== record.photoUrl)) {
        formErrors.photoUrl = 'photoUrlInvalid';
      }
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

  const fields = editor.kind === 'product' ? [
    ['nameEn', editor.record?.nameEn], ['nameAr', editor.record?.nameAr], ['nameCn', editor.record?.nameCn],
    ['modelNo', editor.record?.modelNo], ['sku', editor.record?.sku],
  ] : [
    ['name', editor.record?.name], ['nameCn', editor.record?.nameCn], ['shippingMark', editor.record?.shippingMark],
    ['phone', editor.record?.phone], ['address', editor.record?.address],
    ...(editor.kind === 'customer' ? [['defaultWhatsAppNumber', editor.record?.defaultWhatsAppNumber]] :
      [['contactPerson', editor.record?.contactPerson], ['wechatId', editor.record?.wechatId]]),
  ];
  const title = t(catalogAction[editor.kind][editor.record ? 'edit' : 'add']);
  const removePhotoLabel = t(errors.photo ? 'clearProductPhotoSelection' : 'removeProductPhoto');

  return (
    <OfficeDialog title={title} onClose={onClose} busy={mutation.isPending}>
      <form onSubmit={submit} noValidate>
        <fieldset className={'office-dialog-body ' + styles.editorFields} disabled={mutation.isPending}>
          {fields.map(([field, initial]) => {
            if (!field) return null;
            const isPhone = field === 'phone' || field === 'defaultWhatsAppNumber';
            return <LabeledField key={field} label={t(field)} error={errors[field] && t(errors[field])}>
              {(props) => <input {...props} name={field} type={isPhone ? 'tel' : 'text'}
                autoComplete="off" dir={isPhone ? 'ltr' : 'auto'} defaultValue={initial ?? ''}
                maxLength={field === 'sku' ? 128 : undefined} />}
            </LabeledField>;
          })}
          {editor.kind === 'product' && <div className={styles.fullField + ' ' + styles.photoFields}>
            <LabeledField label={t('productPhoto')} error={errors.photo && t(errors.photo)}>
              {(props) => <div>
                <input {...props} ref={photoInput} className={uploadStyles.fileInput} type="file" accept={catalogPhotoAccept}
                  onChange={event => { selectPhoto(event.currentTarget.files?.[0]); event.currentTarget.value = ''; }} />
                <label htmlFor={props.id} className={uploadStyles.dropzone} data-drag={draggingPhoto || undefined}
                  onDragOver={event => { event.preventDefault(); if (!mutation.isPending) setDraggingPhoto(true); }}
                  onDragLeave={() => setDraggingPhoto(false)}
                  onDrop={event => {
                    event.preventDefault();
                    setDraggingPhoto(false);
                    if (!mutation.isPending) selectPhoto(event.dataTransfer.files[0]);
                  }}>
                  <Upload size={18} aria-hidden="true" /><strong>{t('uploadProductPhoto')}</strong>
                  <span>{t('productPhotoFormats')}</span>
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
            {!photo && !uploaded && <LabeledField label={t('photoUrl')} error={errors.photoUrl && t(errors.photoUrl)}>
              {(props) => <input {...props} type="text" dir="ltr" autoComplete="off" value={photoUrl}
                onChange={event => {
                  ++photoSelection.current;
                  setPreparingPhoto(false);
                  setPhotoUrl(event.currentTarget.value);
                  setErrors(previous => ({ ...previous, photo: '' }));
                }} />}
            </LabeledField>}
          </div>}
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
