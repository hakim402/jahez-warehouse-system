-- Financial records and evidence remain retained after removal from active expenses.
ALTER TABLE expenses ADD COLUMN deleted_at timestamptz,
  ADD COLUMN deleted_by uuid,
  ADD FOREIGN KEY (deleted_by, tenant_id) REFERENCES users(id, tenant_id);

CREATE POLICY expenses_owner_update ON expenses FOR UPDATE
  USING (tenant_id=app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
    AND app_current_user_role()='owner' AND deleted_at IS NULL)
  WITH CHECK (tenant_id=app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
    AND app_current_user_role()='owner');

ALTER POLICY expenses_office_select ON expenses USING (
  tenant_id=app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader')
  AND (deleted_at IS NULL OR app_current_user_role()='owner')
);

-- Pin generated documents to the expense revision, including previously generated PDFs.
ALTER TABLE export_jobs ADD COLUMN expense_version integer,
  ADD COLUMN expense_pdf_layout_version integer;
UPDATE export_jobs j SET expense_version=e.version, expense_pdf_layout_version=1 FROM expenses e
  WHERE j.kind='expense_pdf' AND j.filters->>'expenseId'=e.id::text AND j.tenant_id=e.tenant_id;

DO $$ BEGIN
  EXECUTE format('GRANT UPDATE (expense_pdf_layout_version) ON export_jobs TO %I', current_setting('app.runtime_role'));
  EXECUTE format('GRANT UPDATE (amount,currency,expense_date,category_id,customer_id,order_id,invoice_file_id,no_invoice_note,version,deleted_at,deleted_by) ON expenses TO %I', current_setting('app.runtime_role'));
END $$;
