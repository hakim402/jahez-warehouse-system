import { useState, type FormEvent } from 'react';
import { ArrowLeft, CircleCheck, ListFilter as StatusIcon, Pencil, Plus, Trash2 } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { Link } from 'react-router';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { ClearFilters } from '../../../shared/ui/ListControls';
import { ListFilter, ListFilterBar, ListSearch } from '../../../shared/ui/ListFilterBar';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { RowMenu } from '../../../shared/ui/RowMenu';
import { saveExpenseCategory, trashExpenseCategory, useExpenseCategories, type ExpenseCategory } from '../expenses-api';
import styles from './ExpenseCategoriesPage.module.css';

type CategoryAction = { mode: 'create' } | { mode: 'edit' | 'status' | 'trash'; category: ExpenseCategory };

export default function ExpenseCategoriesPage() {
  const { t, i18n } = useTranslation();
  const query = useExpenseCategories();
  const [action, setAction] = useState<CategoryAction>();
  const [search, setSearch] = useState('');
  const [status, setStatus] = useState('');
  const needle = search.trim().toLocaleLowerCase(i18n.resolvedLanguage);
  const filtered = Boolean(needle || status);
  const clear = () => { setSearch(''); setStatus(''); };
  const records = query.data?.filter(category => (!status || String(category.active) === status) &&
    [category.name, category.nameCn].some(name => name?.toLocaleLowerCase(i18n.resolvedLanguage).includes(needle))) ?? [];
  const badge = (category: ExpenseCategory) => <span className={styles.status} data-active={category.active}>{t(category.active ? 'active' : 'inactive')}</span>;
  const actions = (category: ExpenseCategory) => <RowMenu id={'expense-category-' + category.id}
    label={t('recordActions', { name: category.name })}>
    <DropdownMenu.Item className="menu-item" onSelect={() => setAction({ mode: 'edit', category })}>
      <Pencil size={16} aria-hidden="true" />{t('edit')}
    </DropdownMenu.Item>
    <DropdownMenu.Item className="menu-item" onSelect={() => setAction({ mode: 'status', category })}>
      <CircleCheck size={16} aria-hidden="true" />{t(category.active ? 'deactivateCategory' : 'reactivateCategory')}
    </DropdownMenu.Item>
    <DropdownMenu.Separator />
    <DropdownMenu.Item className="menu-item" data-danger onSelect={() => setAction({ mode: 'trash', category })}>
      <Trash2 size={16} aria-hidden="true" />{t('moveToTrash')}
    </DropdownMenu.Item>
  </RowMenu>;
  const columns: RecordColumn<ExpenseCategory>[] = [
    { id: 'name', header: t('name'), cell: ({ row }) => <strong><bdi>{row.original.name}</bdi></strong> },
    { id: 'nameCn', header: t('nameCn'), cell: ({ row }) => <bdi lang="zh-Hans">{row.original.nameCn || '—'}</bdi> },
    { id: 'status', header: t('status'), cell: ({ row }) => badge(row.original) },
    { id: 'actions', header: t('actions'), cell: ({ row }) => actions(row.original) },
  ];
  const returnFocus = () => (action && 'category' in action && document.getElementById('expense-category-' + action.category.id)) ||
    document.getElementById('expense-category-add');
  return <>
    <Link className={styles.back} to="/expenses"><ArrowLeft size={16} aria-hidden="true" />{t('expenses')}</Link>
    <div className="workspace-heading">
      <h1>{t('expenseCategories')}</h1>
      <button type="button" className="button button-primary" id="expense-category-add" onClick={() => setAction({ mode: 'create' })}>
        <Plus size={16} aria-hidden="true" />{t('addCategory')}
      </button>
    </div>
    <section className={'surface workspace-panel ' + styles.panel}>
      <h2 className="panel-heading">{t('manageCategories')}</h2>
      <ListFilterBar>
        <ListSearch label={t('categorySearch')} value={search} onChange={setSearch} />
        <ListFilter icon={StatusIcon} label={t('status')} value={status} onChange={setStatus} options={[
          { value: '', label: t('allStatuses') }, { value: 'true', label: t('active') }, { value: 'false', label: t('inactive') },
        ]} />
        {filtered && <ClearFilters onClear={clear} />}
      </ListFilterBar>
      <QueryState query={query}>{records.length
        ? <DataTable key={needle + '|' + status} records={records} columns={columns} label={t('expenseCategories')}
            renderCards={items => <ul className={styles.cards}>{items.map(category => <li key={category.id}>
              <div><strong><bdi>{category.name}</bdi></strong>{category.nameCn && <bdi lang="zh-Hans" className="secondary-line">{category.nameCn}</bdi>}</div>
              {badge(category)}{actions(category)}
            </li>)}</ul>} />
        : <RecordState state={filtered ? 'noResults' : 'empty'} action={filtered ? clear : undefined} />}</QueryState>
    </section>
    {action && <CategoryDialog action={action} queryKey={query.queryKey} returnFocus={returnFocus} onClose={() => setAction(undefined)} />}
  </>;
}

function CategoryDialog({ action, queryKey, onClose, returnFocus }: {
  action: CategoryAction;
  queryKey: readonly unknown[];
  onClose: () => void;
  returnFocus: () => HTMLElement | null;
}) {
  const { t } = useTranslation();
  const cache = useQueryClient();
  const category = 'category' in action ? action.category : undefined;
  const [name, setName] = useState(category?.name ?? '');
  const [nameCn, setNameCn] = useState(category?.nameCn ?? '');
  const [used, setUsed] = useState(false);
  const mutation = useMutation({
    mutationFn: async (mode: CategoryAction['mode']) => {
      if (mode === 'trash') return void await trashExpenseCategory(category!.id);
      if (mode === 'status') return void await saveExpenseCategory({ active: !category!.active }, category!.id);
      await saveExpenseCategory({ name: name.trim(), nameCn: nameCn.trim() || null }, category?.id);
    },
    onError: (error, mode) => {
      if (mode === 'trash' && error instanceof ApiError && error.status === 409) setUsed(true);
    },
    onSuccess: async (_, mode) => {
      await cache.invalidateQueries({ queryKey });
      if (mode === 'trash') await cache.invalidateQueries({ queryKey: ['trash'] });
      onClose();
    },
  });
  const edit = action.mode === 'create' || action.mode === 'edit';
  const title = edit ? category ? 'editCategory' : 'addCategory' :
    action.mode === 'trash' ? 'trashExpenseCategory' : category?.active ? 'deactivateExpenseCategory' : 'reactivateExpenseCategory';
  const mode = used ? 'status' : action.mode;
  const label = edit ? 'save' : mode === 'trash' ? 'moveToTrash' : category?.active ? 'deactivateCategory' : 'reactivateCategory';
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!mutation.isPending && (!edit || name.trim()) && (!used || category?.active)) mutation.mutate(mode);
  }
  return <OfficeDialog title={t(title)} onClose={onClose} returnFocus={returnFocus} busy={mutation.isPending}>
    <form onSubmit={submit}><fieldset className={'office-dialog-body ' + styles.fields} disabled={mutation.isPending}>
      {edit ? <>
        <LabeledField label={t('name')}>{props => <input {...props} required maxLength={200} value={name} onChange={event => setName(event.target.value)} />}</LabeledField>
        <LabeledField label={t('nameCn')} hint={t('optional')}>{props => <input {...props} maxLength={2000} value={nameCn} onChange={event => setNameCn(event.target.value)} />}</LabeledField>
      </> : <>
        <strong><bdi>{category?.name}</bdi></strong>
        {action.mode === 'trash' && !used && <p>{t('deleteCatalogRecordWarning')}</p>}
        {action.mode === 'status' && category?.active && <p>{t('categoryDeactivationHint')}</p>}
      </>}
      {used && <p className="field-error" role="alert">{t('expenseCategoryInUse')}</p>}
      {mutation.error && (!used || mutation.variables !== 'trash') && <p className="field-error" role="alert">
        {mutation.error instanceof ApiError && mutation.error.validationMessage || t('saveFailed')}
      </p>}
    </fieldset><div className="office-dialog-actions">
      <button type="button" className="button" onClick={onClose} disabled={mutation.isPending}>{t('cancel')}</button>
      {(!used || category?.active) && <button type="submit" disabled={mutation.isPending || edit && !name.trim()}
        className={'button ' + (mode === 'trash' ? 'button-danger' : 'button-primary')}>{t(mutation.isPending ? 'saving' : label)}</button>}
    </div></form>
  </OfficeDialog>;
}
