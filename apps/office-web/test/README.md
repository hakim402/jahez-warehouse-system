# Office Web regional pilot verification

The local pilot smoke uses the real API, PostgreSQL, pg-boss job consumer and Socket.IO. It uses generated data, private temporary disk storage, and the deterministic extraction provider. It creates and removes a unique disposable database and restricted role for each run.

Build the server and Office Web from the repository root. Supply `TEST_ADMIN_DATABASE_URL` through the local environment using a loopback PostgreSQL administrator connection that can create databases and roles. The database named in that URL is used only as the connection for provisioning the disposable database.

```bash
pnpm --dir apps/server build
pnpm --dir apps/office-web build
node apps/office-web/test/pilot-smoke.cjs international
node apps/office-web/test/pilot-smoke.cjs cn-mainland
```

For an isolated worker catalog-photo regression, use the same disposable database connection and run `node apps/office-web/test/pilot-smoke.cjs international --worker-product-photos`. This checks the image authorization boundaries and product metadata in the worker queue, stock, movements, dispatch and held receipt review.

Run `node apps/office-web/test/pilot-smoke.cjs international --worker-session-week` to verify the worker seven-day expiry, refresh rotation, existing-session cap, bearer expiry, and owner session behavior on a disposable database.

Use the same release revision in both staging environments. Record the region, deployed revision, latest migration, test time, role and test result for each row in the [Office Web Step 8 progress log](../../../documents/progress/office-web/PROGRESS.md#step-8--regional-pilot-verification). Keep synthetic credentials and raw logs that contain tokens outside Git. Setup, backup and restore checks live in the [deployment runbook](../../../deploy/RUNBOOK.md).

| Check | Staging acceptance |
| --- | --- |
| Network and assets | Open the staging Office Web URL. Verify valid HTTPS, redirect from HTTP, fonts and lazy route assets. Check same-origin `/api/v1/health/ready` and a Socket.IO WebSocket upgrade over TLS. Capture mainland results from Yiwu without a VPN. |
| Sign-in and permissions | Sign in as synthetic owner and trader. Check existing assigned warehouse and direct links. Verify owner settings access, trader denial, cross-company isolation, permission change and session revocation. Check worker commercial-route denial using the worker client contract. |
| Order to stock | Confirm a synthetic purchase order. Send a partial receipt using the previous supported Worker Mobile release. Verify order progress, receipt, discrepancies, balances, movement history and stock age. Resolve a finding and view private evidence. Exercise dispatch and an adjustment. |
| Live recovery | Observe a receipt live in the dashboard. Disconnect Office Web, submit a second receipt, then reconnect and verify REST catches up. Confirm a non-member cannot subscribe. Test configured warehouse scope in separately provisioned builds where applicable. |
| Private files and invoices | Upload a synthetic purchase and expense invoice. Verify private original and evidence downloads, review gates, correct fields, commits and manual fallback. Check the actual S3/OSS provider and the region’s DeepSeek/Qwen extraction with approved synthetic inputs. |
| Reports | Request a filtered Excel export and a trilingual purchase-order workbook. Confirm queue completion, workbook columns, row counts and totals, filename and authorized download. Record embedded product photos and exact client workbook parity as Server Step 9 gaps until delivered. |
| Visual and keyboard | Compare current screens with the approved Office Web references. Check EN, Arabic RTL and Simplified Chinese on desktop, tablet and phone. Tab through filters, dialogs and actions. Verify focus return, table scrolling and print preview. |

Local profile passes validate the application workflow with local providers. Record staging results from the real regional infrastructure and configured providers.

### Receiving review queue, correction, and approval browser checks

With the server built, build a separate Office bundle against the synthetic warehouse used by this check. Set `CHROME_EXECUTABLE` when Chrome is outside the default macOS path.

```bash
test_dist=$(mktemp -d)
VITE_API_BASE_URL=/api/v1 \
  VITE_DEFAULT_WAREHOUSE_ID=11111111-1111-4111-8111-111111111111 \
  pnpm --dir apps/office-web build --outDir "$test_dist"
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --review-queue-browser
```

This mode uses the same disposable database, restricted runtime role, API, and job worker as the pilot smoke. Chrome serves the synthetic Office bundle and forwards its REST traffic to that API. The fixture covers owner and trader scoping, held and released quantities, unavailable assignees, stale reassignment, server cursors, loading and empty states, and narrow Arabic RTL and Simplified Chinese. It also covers the 400-piece packing dispute, split and inferred packs, correction and stale draft recovery, exact retry, private paperwork in receipts and dispatches, legacy findings, and keyboard navigation. Approval checks cover warehouse and assignment denial, missing evidence and CBM, priced and unpriced snapshots, documented consent, customer-only preview, stale and lost-response retries, partial stock release, historical receipts, and narrow layouts in all three languages. Set `OFFICE_BROWSER_ARTIFACTS` to an existing directory to keep local screenshots.

### Purchase-order PDF sharing

The worker needs LibreOffice Calc (`soffice` on `PATH`, or `LIBREOFFICE_EXECUTABLE`). Using the disposable database and synthetic Office bundle above:

```bash
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --purchase-order-documents-browser
node apps/office-web/test/pilot-smoke.cjs international --document-email-only
node apps/office-web/test/pilot-smoke.cjs international --upgrade-purchase-order-pdf --hostinger-receipt-email-only
```

These checks cover PDF template text, private downloads, supplier/role/tenant restrictions, preview and focus, desktop and narrow EN/AR/ZH, native WhatsApp file sharing, explicit email with byte-matched attachments, duplicate requests and definitive rejection recovery. Email and WhatsApp interactions are simulated; no real recipient is contacted. The upgrade mode applies migration 0057 to a populated 0056 database and verifies migration rerun safety.

### Expense PDF and evidence sharing

After building Server and Office Web, use the disposable PostgreSQL configuration above:

```bash
node apps/server/test/expense-pdf.cjs
node apps/server/test/expense-pdf-layout.cjs
node apps/server/test/purchase-order-email.cjs
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --expense-documents-browser
node apps/office-web/test/pilot-smoke.cjs international --upgrade-expense-pdf --document-email-only
node apps/office-web/test/pilot-smoke.cjs international --upgrade-expense-actions --document-email-only
node apps/office-web/test/pilot-smoke.cjs international --upgrade-expense-trash --document-email-only
node apps/office-web/test/pilot-smoke.cjs international --hostinger-receipt-email-only
```

Expense checks verify exactly one landscape page per expense with all embedded evidence images beside the details, calendar dates/amounts, documented no-invoice exceptions, private access gates, customer/order contact fallback, preview/focus, direct WhatsApp and exact PDF downloads, email recipient locking/one-off inputs and EN/AR/ZH narrow layouts. The layout suite checks one, two and 25 images, exceptions, non-image original filenames and long bilingual values without clipping. Older layout documents must be regenerated before current sharing. The browser suite also checks owner-only prefilled edit/delete, retained invoice evidence, stale-revision conflicts, stale PDF/email denial, tenant/warehouse RLS, queued-email guards, concurrent correction/deletion and report/audit retention. The PDF upgrade applies migration 0058 to a populated 0057 database; the expense-actions upgrade applies 0059 to a populated 0058 database and verifies existing PDF revision backfill. Both check historical records and migration reruns. SMTP and Resend-style tests remain simulated; no real recipient is contacted. Non-image PDF/XLSX evidence is listed in the generated document and remains separately downloadable.

Expense Trash regression runs within `--expense-documents-browser`: portrait screenshot thumbnails remain within row/card bounds; preview/edit/cancel restore keyboard focus; document controls wrap in EN/AR/ZH; unsent email is labelled correctly. Owner deletion creates warehouse-scoped Trash, browser restore recovers values/totals with a new revision/PDF requirement, permanent removal and expiry preserve financial records/evidence/audit, and restore/purge races have one winner. Existing catalog restore/cleanup is checked too. The `--upgrade-expense-trash` mode applies 0060 to populated 0059 and verifies that previously deleted expenses retain their original deletion date and remaining 30-day window.

### Purchase-order expense recording and all-invoice sharing

After the same builds, run with a disposable local PostgreSQL administrator URL:

```bash
node apps/server/test/order-expense-snapshot.cjs
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --order-expenses-browser
node apps/office-web/test/pilot-smoke.cjs international --upgrade-order-expenses --document-email-only
```

The browser mode includes existing expense/PDF/owner/Trash regressions and verifies locked order/customer prefill, actual invoice upload, automatic linkage, a combined landscape PDF containing all and only active linked expenses with images, exact email/WhatsApp bytes, missing contacts without catalog edits, recipient locking, concurrent job reuse, Hostinger claim support, stale additions/evidence/edits/deletes/restores, queued-email mutation denial, warehouse/role boundaries and EN/AR/ZH narrow controls. `--order-expenses-only-browser` runs just the new workflow for diagnosis. The upgrade applies 0061 to the previous 0060 schema and checks the existing document email lifecycle and migration rerun. All contacts, messages and invoice fixtures are synthetic. Multipart browser requests use a loopback HTTP proxy to preserve binary upload bytes.

### Customer-owned deliveries

Use the disposable PostgreSQL and synthetic Office bundle above. These modes use synthetic identities, restrict network traffic to the local API, and capture document delivery with a simulated email provider.

```bash
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --customer-delivery-browser
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --customer-delivery-documents-browser
```

The review mode exercises the queue, no-PO receipt and issue links, customer and product mapping, a worker reply for the second row, row-scoped evidence, stale approval, exact retry, and the release of 22 cartons from a 4.124 CBM delivery. The document mode adds private PDF preview and authenticated download, inspection of the approved workbook, explicit email and retry, and staff confirmation after the WhatsApp download-and-chat action. Set `OFFICE_BROWSER_ARTIFACTS` to an existing local directory to retain synthetic screenshots.

### Unexpected receiving products

With the same disposable PostgreSQL connection, run `international --unexpected-products` for fresh migration 0050 and `cn-mainland --upgrade-unexpected-products` for the previous 0049 schema. These modes cover wrong/additional/unidentified goods, review-disabled rejection, catalog match/create and exact retries, correction acceptance reset, immutable originals, evidence and authorization gates, actual stock, dispatch, approval snapshots, rendered workbook quantities, reports and PO balances. Explicit unexpected goods resolved to the original SKU still do not fulfill the order.

Use `OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --unexpected-products-browser` with the synthetic Office bundle above. Chrome checks hold and catalog creation, uncertain-response retries without duplicate products, blocked approval, quantity comparison, history/evidence, and narrow English, Arabic RTL and Simplified Chinese layouts. Existing photo and seven-day-session modes remain separate regressions.

### Purchase invoice reconciliation

Use the same disposable database and synthetic Office bundle.

```bash
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --invoice-reconciliation-browser
```

Chrome checks the source and calculated figures, live payment and date warnings, warning acknowledgment, order creation, and narrow Arabic and Simplified Chinese layouts. The regional API runs check extraction, access, validation, and the saved order using generated invoices.

The regional API runs also print synthetic searchable purchase PDFs in Chrome. They verify a single-page English invoice and a multipage Chinese invoice with repeated headers, wrapped text and a summary row. The assertions cover private source access, local extraction, quantity inference, payment and date warnings, and the manual and scanned-PDF paths. Set `CHROME_EXECUTABLE` when Chrome is outside the default macOS path. The fixture uses the sample provider for the scanned PDF.

### Staff inbox and browser push checks

Run `node apps/office-web/test/pilot-smoke.cjs international --upgrade-office-attention --office-attention-browser` with the synthetic Office bundle and disposable PostgreSQL connection above. This checks worker dispatch replay, live notice delivery, warehouse-scoped unread badges, snapshot acknowledgment, held receipts, and dispatch detail navigation.

Build the synthetic bundle using the warehouse ID above. Set `OFFICE_BROWSER_DIST` and run:

```bash
node apps/office-web/test/pilot-smoke.cjs international --staff-inbox-browser
```

The local proxy forwards browser REST and Socket.IO requests to the disposable Nest application. The test covers owner and trader access, warehouse settings, cursor pagination, foreground and reconnect catch-up, duplicate live signals, review and issue links, separate open and view writes, stale alerts, account switching, keyboard access and narrow layouts in all three languages. Browser push uses a synthetic subscription and Chrome's service-worker event injection with the Office page closed. A real provider and Yiwu network check need a configured regional service and an authorized browser.

### Approved delivery documents and WhatsApp recovery

Use the same disposable PostgreSQL URL and Office browser build as the receiving review browser checks.

```sh
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --delivery-documents-browser
```

This runs the Office UI in Chrome with the real API, export worker and private storage. It compares the order and approved receipt workbooks, checks voucher access and same-job retry, and exercises consent, owner reconciliation and a separate retry using a simulated WhatsApp provider. It verifies the exact PDF bytes and prefilled recipient for the manual download-and-open action, and uses a simulated native share API for user activation, errors, and cancellation. The runner does not contact WhatsApp or test browser push.

### Office sign-in email and automatic document email

Use the same disposable PostgreSQL URL and build setup.

```sh
node apps/office-web/test/pilot-smoke.cjs international --document-email-only
node apps/office-web/test/pilot-smoke.cjs international --upgrade-document-email --document-email-only
```

The focused runs use synthetic recipients and an in-process email provider. They verify staged and verified sign-in email, exact voucher and workbook attachments, receipt replay, signed callbacks, ambiguous outcomes and migration compatibility. The document browser checks verify customer and supplier WhatsApp chat URLs without opening an external chat. The Settings browser check covers the owner-managed sign-in email field.

To verify customer receipt delivery through the Hostinger transport, run the following with the disposable PostgreSQL configuration. Nodemailer submits to a loopback SMTP server with synthetic addresses. The server checks duplicate prevention, exact PDF bytes, explicit rejections, uncertain SMTP results, and unresolved leases. The 0042 upgrade also verifies that prior Resend attempts retain their transport and send key.

```sh
node apps/office-web/test/pilot-smoke.cjs international --hostinger-receipt-email-only
node apps/office-web/test/pilot-smoke.cjs international --upgrade-manual-trash --hostinger-receipt-email-only
```

The approved delivery browser check also verifies the distinct Hostinger acceptance status in Office.

Owner-managed sign-in checks use the same disposable setup. The suite disables mail and tests email-only, phone-only, and both identifiers across worker, trader, and owner accounts.

```sh
node apps/office-web/test/pilot-smoke.cjs international --managed-sign-in-only
node apps/office-web/test/pilot-smoke.cjs international --upgrade-managed-sign-in --managed-sign-in-only
```

### Settings and expense category Trash checks

Use the synthetic browser build and disposable database setup above.

```bash
node apps/office-web/test/pilot-smoke.cjs international --settings-expense-browser
node apps/office-web/test/pilot-smoke.cjs cn-mainland --upgrade-expense-category-trash
```

The browser path covers the Settings navigation, device menu, user actions, expense category creation and editing, Trash and restoration, deactivating referenced categories, trader access and narrow EN/AR/ZH views. The normal pilot and upgrade runs exercise category retention, other-warehouse references, role and tenant isolation, concurrent expense creation and restore conflicts.

Use `--upgrade-manual-trash` to rehearse migration 0043 from 0042. The pilot checks owner and warehouse boundaries, repeated and concurrent deletion, restore races, audit redaction, shared catalog photos and retention of the original private invoice file. The Settings browser mode also checks Trash search and the permanent-delete confirmation.

### Account profile and verified email

Run the regional pilot against a fresh database and with `--upgrade-office-profile` to cover the pre-profile schema, profile media access, and owner-managed sign-in. Use `--upgrade-managed-user-photos` to verify the 0041 upgrade preserves existing photos. Run `--settings-expense-browser` with the synthetic Office bundle described above to check the Account shortcut, name editing, assigned email display, email sign-in and managed-user photos in desktop tables and phone cards. These checks use disposable accounts and send zero external messages.

Run the pilot with `--upgrade-office-password` to verify upgrading from migration 0030. The pilot checks owner/trader password updates, invalid and expired links, verified-email eligibility and tenant scope, provider failure, concurrent redemption, session revocation, and the existing owner reset. The Settings browser mode also exercises the change dialog and email-reset form in Chrome. Mail and recovery links are simulated locally with a disposable database.

### Active devices and account activity

Run the regional pilot with `--upgrade-office-devices` for an upgrade from migration 0031 and without the upgrade flag for a fresh database. The account checks verify preserved legacy sessions, device labels on refresh, concurrent bulk revocation, retained current session, revoked push targets, account isolation, and pagination with identical audit timestamps. The Settings browser mode covers the confirmation, activity paging, shared-browser account switching, and narrow English, Arabic RTL and Simplified Chinese.

### Workspace preferences

Run the regional pilot with `--upgrade-office-workspace` for an upgrade from migration 0032. The API fixture covers simultaneous partial updates, account and tenant isolation, invalid and lost assignments, and web-push suppression with the inbox still accessible. The Settings browser mode covers switching, persisted defaults and language, start-page and deep-link navigation, shared browsers and narrow localized layouts.

### Staff invitations

Run the regional pilot on a fresh database and with `--upgrade-staff-invitations` for an upgrade from migration 0033. The API checks cover simulated email, email-only invitations, owner and warehouse scoping, replay, link rotation, expiry, revocation, acceptance and sign-in. Run `--upgrade-invitation-phone --staff-invitations-only` to verify that upgrading from 0040 preserves a pending invitation with a phone number. The `--settings-expense-browser` mode also verifies separate Settings tabs and follows an invitation through account activation in Chrome. All invitation messages are captured locally.

Append `--staff-invitations-only` after the profile or upgrade flag to run the migration and invitation API checks on their own.

### Owner two-step verification

Run the regional pilot with `--owner-mfa-only` and repeat with `--upgrade-owner-mfa --owner-mfa-only` to check migration from 0034. The disposable fixture supplies a synthetic encryption key and exercises owner enrollment, the sign-in challenge before session creation, expired and reused credentials, account-based throttling, password reset, recovery, replacement and session enforcement. For Chrome, use the synthetic Office bundle above and run `international --owner-mfa-browser`. The browser flow exercises the QR and manual key display, keyboard setup, authenticator and recovery sign-in, trader denial and narrow EN/AR/ZH. The fixture uses a local authenticator code generator.

### Sign-in protection and Office cookie sessions

```sh
node apps/office-web/test/pilot-smoke.cjs international --sign-in-protection
node apps/office-web/test/pilot-smoke.cjs international --upgrade-sign-in-protection --sign-in-protection
OFFICE_BROWSER_DIST="$test_dist" node apps/office-web/test/pilot-smoke.cjs international --sign-in-browser
```

The API checks exercise concurrent throttling across email and phone, network limits, generic failures, cookie origin enforcement, replay and logout, and legacy bearer compatibility. The browser checks the approved layout, temporary cooldown, localized narrow layouts and Office logout. The owner MFA browser mode checks that the refresh cookie rotates when the access token expires.
