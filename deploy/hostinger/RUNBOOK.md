# Hostinger international deployment

The Jahez account runs the warehouse API, worker and PostgreSQL 16 in the `jahez-warehouse-intl` rootless Compose project. The warehouse API listens on `127.0.0.1:18744`. Company Nginx serves Office Web and proxies the API and Socket.IO on `127.0.0.1:13080`. Public Nginx owns TLS for `office.jahez.online` and `api.jahez.online`.

## Build and prepare privately

1. Use `~/apps/jahez-warehouse-system/source` for the Git checkout. Pin the full reviewed Git SHA as `release` and record the previous Git SHA, image, Office Web symlink target and database backup on updates.
2. Build the shared Server image from the repository root.

   ```sh
   docker build -f apps/server/Dockerfile -t "jahez-warehouse-intl:$release" .
   ```

3. Keep `VITE_API_BASE_URL=/api/v1` and `VITE_DEFAULT_WAREHOUSE_ID` in the app’s `config/office.env`. Use the assigned production warehouse UUID. Reuse this environment file for each Office Web build from the checkout root.

   ```sh
   docker run --rm --memory=1200m --cpus=1.5 --pids-limit=192 \
     --mount "type=bind,source=$PWD,target=/workspace" --workdir /workspace/apps/office-web \
     --env-file ../config/office.env node:22-bookworm-slim \
     sh -ec 'corepack enable; pnpm install --frozen-lockfile; pnpm build'
   ```

   Install `dist` in a new directory under `www/releases/`. Keep old hashed assets reachable for open browser tabs, then switch `www/current` by atomic symlink replacement. Verify the live HTML, configured assets and API readiness. Restore the previous symlink if verification fails.
4. Install the files from this folder into the app’s sibling `deployment` directory. Run `bash ../deployment/initialize.sh "$release"` from the checkout. It creates mode-600 credentials on first install, starts PostgreSQL, creates the separate roles, applies migrations with the migration credential and applies the runtime grants. The API and worker carry the restricted login. Private files start on the warehouse storage volume. External invoice extraction starts disabled.
5. Register port `18744` for Jahez in the administrator-managed bind and connect policies before publishing it. Verify existing services and company isolation. Install `warehouse.service` as `~/.config/systemd/user/jahez-warehouse.service`, then run `systemctl --user daemon-reload` and `systemctl --user enable --now jahez-warehouse.service`. Check `/api/v1/health/ready` on the loopback listener and check the background worker logs.

## Route the international domains

1. Install `company-nginx-proxy.conf` as `~/services/nginx/snippets/jahez-warehouse-proxy.conf` and `company-nginx.conf` as `~/services/nginx/conf.d/jahez-warehouse.conf`. Test the Jahez Nginx configuration and reload it. Probe both private virtual hosts with their `Host` headers.
2. The administrator installs `public-nginx-http.conf` as a separate site and creates `/var/www/jahez-warehouse-acme/.well-known/acme-challenge/`. Test and reload public Nginx, then issue a webroot certificate named `warehouse.jahez.online` for both domains. Install `public-nginx-https.conf`, test and reload, and configure a renewal deploy hook to reload Nginx for that certificate.
3. Wait for the new Nginx workers to take over after each reload. Verify HTTPS on both hosts, redirects, SPA route refresh, assets, API readiness and Socket.IO upgrades. Recheck the Jahez website and Shipping. Run the Office Web pilot checklist against synthetic data before staff onboarding.

## Operate and recover

- The production environment lives at `config/production.env`; the migration credential lives at `config/migration.env`. Keep both files mode 600. Reuse their credentials on updates and edit only the image tag for a new release. Use matching `deploy/compose.yml` and `deployment/compose.yml` files when running Compose manually.
- To enable international invoice extraction, set `INVOICE_AI_PROVIDER=deepseek` and supply the key as `INVOICE_AI_API_KEY` in `config/production.env`. Configure the intended endpoint and vision model if different from the provider defaults. Recreate `api` and `worker` with `docker compose up -d --no-deps --no-build --wait api worker` using those deployment files, then verify extraction on a synthetic invoice.
- Use PostgreSQL 16 tools for warehouse backups, for example `pg_dump` and `pg_restore` in the warehouse PostgreSQL container. Archive the private files volume with the database, encrypt the archives and retain an off-server copy. Restore into an isolated stack and verify records and files before enabling pilot accounts.
- For application rollback, stop the warehouse user service, restore the previous image tag and static symlink, and start the warehouse service after confirming schema compatibility. A schema rollback needs a verified restore prior to switching traffic back. Keep both persistent volumes throughout a rollback.

For migration `0047_sign_in_protection`, deploy the versioned Hostinger Compose overlay with `AUTH_PROXY_HOPS=2`. Confirm that only public Nginx can reach the Company Nginx listener and that the public proxy replaces `X-Forwarded-For` while the company proxy appends its peer address. Office Web must continue using `/api/v1` on the Office origin. Verify same-origin rejection on a synthetic request and test sign-in, cookie rotation and logout with an authorized temporary Office account. Check a legacy Worker login separately. Users of the new Office build with an older bearer session may need to sign in again when the previous access token expires. The same applies when rolling back Office Web from a cookie session.

## Prepare a separate WhatsApp activation

Step 12.7 ships with `WHATSAPP_ENABLED=false`. Keep that setting for releases and simulated provider checks. To prepare a separately authorized provider test, use the company WhatsApp Business account and a recipient who has opted in. Subscribe that account to the Meta `messages` webhook and approve a utility template in the intended language with a PDF document header and one positional body value for the receipt reference.

In mode-600 `config/production.env`, set `WHATSAPP_GRAPH_VERSION`, `WHATSAPP_BUSINESS_ACCOUNT_ID`, `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_TEMPLATE_NAME`, `WHATSAPP_TEMPLATE_LANGUAGE`, `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_APP_SECRET`, and `WHATSAPP_VERIFY_TOKEN`. Use a token with `whatsapp_business_messaging` on the selected account. Before using the setup token, configure both Nginx layers and any access telemetry to omit the query string for `/api/v1/webhooks/whatsapp`. Meta includes the verification token in that URL. Keep request bodies and authorization headers out of logs. Verify the redaction with a synthetic token.

After separate authorization, recreate the API and worker together when enabling or rotating configuration. Verify the queue and minute sweep, the signed callback, and the approved PDF on the authorized test number. A hold needs office review and explicit retry. An uncertain attempt needs a signed status or documented confirmation of nonacceptance before any resend.

## Configure Hostinger account email

Phone and email sign-in use the credentials saved in Users & access. Account email transport is used for separately authorized invitations and eligible password recovery. Configure these values in mode-600 `config/production.env` on the VPS:

```dotenv
ACCOUNT_EMAIL_PROVIDER=hostinger
ACCOUNT_EMAIL_SMTP_USER=info@jahez.online
ACCOUNT_EMAIL_SMTP_PASSWORD='ENTER_THE_MAILBOX_PASSWORD_PRIVATELY'
```

The account provider authenticates to `smtp.hostinger.com` on port `465` with implicit TLS and certificate verification. Enter the mailbox password through a private terminal editor on the VPS. Single quotes preserve literal characters in the Compose environment file. Account recovery and staff invitations have separate origin settings. Leave those origins unset until each feature is authorized. Document email and automated WhatsApp use separate activation flags.

## Prepare customer receipt email through Hostinger

After exact-release confirmation and backup verification for migration `0045_hostinger_receipt_email`, use the existing `ACCOUNT_EMAIL_SMTP_USER=info@jahez.online` and `ACCOUNT_EMAIL_SMTP_PASSWORD` values in the private environment. Set `DOCUMENT_EMAIL_PROVIDER=hostinger` and `DOCUMENT_EMAIL_ENABLED=true` for the separately authorized email cutover. Keep `WHATSAPP_ENABLED=false` for manual chat sharing. Recreate the API and worker together and wait for the `document.email` queue to register.

Hostinger SMTP submits approved customer vouchers and explicitly requested purchase-order PDFs (migration `0057_purchase_order_pdf`). The worker waits for the exact private PDF. Verify with a newly approved synthetic receipt in a separately authorized review-enabled warehouse and an approved test mailbox. Office shows SMTP acceptance. Confirm delivery in the test mailbox since this transport has no delivery callback. Ambiguous sends and expired active leases are held as uncertain. Verify the outcome from the mailbox or provider records before taking any manual action. The change creates no historical sends and leaves existing held emails for explicit Office review. Rolling back to an older application image keeps started SMTP attempts scoped to Hostinger.

## Prepare a separate Resend email activation

Leave `DOCUMENT_EMAIL_ENABLED=false` for a simulated release. After separate authorization, set `DOCUMENT_EMAIL_PROVIDER=resend`, verify the sending domain in Resend and set `ACCOUNT_EMAIL_FROM` to `Jahez <info@jahez.online>` in the private production environment. Set `ACCOUNT_EMAIL_RESEND_KEY` to a sending key scoped to the verified domain. If the account transport should also use Resend, set `ACCOUNT_EMAIL_PROVIDER=resend`. Set `ACCOUNT_PASSWORD_RESET_ORIGIN` and `STAFF_INVITATION_ORIGIN` to `https://office.jahez.online` for approved recovery and invitation mail.

Register `https://api.jahez.online/api/v1/webhooks/resend` for `email.delivered`, `email.bounced`, `email.failed` and `email.suppressed`. Store its signing secret in `DOCUMENT_EMAIL_WEBHOOK_SECRET`. Keep credentials, addresses, message payloads and attachments out of routine logs. Recreate the API and worker together and confirm that the `document.email` queue is registered. Set `DOCUMENT_EMAIL_ENABLED=true` only for the authorized delivery phase. Use an approved test mailbox to verify recovery, an invitation, the exact approved voucher attachment, the requested supplier workbook and signed delivery callbacks. Existing approved deliveries do not acquire email attempts automatically.

Manual customer and supplier WhatsApp sharing works through the signed-in WhatsApp Business app. Keep `WHATSAPP_ENABLED=false` for this workflow. Staff download the private document, open the saved recipient's chat and attach the file there.
