# Worker Mobile Plan

## First milestone

Let a worker record a receipt offline and sync it when the device reconnects.

1. Wire the API base URL and authenticated API client.
2. Store assigned orders and receipt drafts locally with Drift. Queue photos separately from receipt submission.
3. Sync receipts with stable operation IDs and display pending, synced, and failed states.

## Step 1 — App shell, regional API, and worker session

**Verified for iOS.** iPhone launch and iPad live sign-in, navigation, and session restoration passed. Android verification moves to the final device pilot in Step 8.

Build the iOS and Android shell so an assigned worker can sign in, resume a valid session, and sign out on a shared device.

1. Configure `API_BASE_URL` for the live Jahez API. Support deployment-provided `WAREHOUSE_ID` and optional `TENANT_ID`. Use `/auth/login`, `/auth/refresh`, `/auth/logout`, and `/warehouses/:id` through a shared client. Check the worker role and resolve the assigned warehouse through the server before opening the shell.
2. Use platform secure storage for a stable installation ID and one session record. Serialize rotating token refresh, retry protected requests once, and handle revoked sessions. End shared-device sessions after 15 minutes of inactivity, including time away from the app. Clear local session state on sign-out and revoke the server session when reachable.
3. Build the sign-in, home, settings, and session recovery screens in `apps/worker-mobile/lib/app` and feature folders. Use `01-sign-in.png`, `02-home.png`, `08-settings-and-session.png`, and `13-session-recovery-and-sign-out.png`. Reuse Jahez artwork and tokens. Support English, Arabic RTL, and Simplified Chinese with a remembered language choice and responsive layouts. Later workflows will use the shell navigation as their steps are built.
4. Run Flutter analysis and focused checks for sign-in, warehouse access, session recovery, revocation, idle sign-out, and worker switching. Exercise the shell on iPhone and iPad. Verify live API readiness and authenticate with a dedicated test worker assigned to Yiwu Warehouse.

**Dependencies**

Server Steps 1–2 provide phone/password sign-in and reads of known assigned warehouses. A PIN or worker-code flow and automatic warehouse selection need server support. Receiving, stock, dispatch, activity, and pending-work data belong to later steps.

**Build configuration**

`flutter run -d <device-id>` from `apps/worker-mobile` uses the live international API and the Yiwu warehouse published by Office Web. For another HTTPS deployment, pass public settings with `--dart-define-from-file=.env` using the app’s environment example. A live worker account must already have membership in the configured warehouse.

### Sign In UI refresh

**Approved on iPhone.** The owner approved the refreshed Sign In screen and spacing on the iPhone 17 simulator. The final layout follows the first panel of the supplied `login.jpg` (Gradient Style), with the taller Jahez gradient header, lower language controls, and the phone/password requirements from `01-sign-in.png`. Next is the Home screen UI review.

1. Rework the Sign In screen with a violet gradient header, a curved transition to a white form, and responsive scrolling for the iPhone keyboard. Reuse the form controllers, validation, password toggle, and sign-in feedback.
2. Put flag-only language buttons below Sign In. Reuse the shared selector's English, Arabic, and Simplified Chinese options and existing locale persistence. Keep accessible language names and a visible selection state.
3. Reuse Server Steps 1–2 for the existing phone/password sign-in and warehouse check. Reload on the iPhone 17 simulator for the owner's visual review. Skip automated checks for this review.
4. Give the gradient header a little more height and move the language flags and shared-device note down. Keep Sign In close to the password field and leave the form scrollable when the keyboard opens.

### Home UI refresh

**Reloaded on iPhone.** Home was visible in the signed-in Yiwu session on the iPhone 17 simulator. The approved reference with the Capture delivery note card replaces `documents/designs/worker-mobile/02-home.png`. The owner requested publication with the Stock refresh.

1. Update `lib/features/home` and its shell entry point with the Jahez header, receiving and dispatch cards, Sync & uploads summary, and rounded bottom navigation. Use existing scoped local data for order and upload counts, and show connection status from the existing receipt sync check. Use localized labels and directional layout for English, Arabic, and Simplified Chinese. Keep the page scrollable on smaller screens.
2. Add the Capture delivery note card below Sync & uploads. Animate one scan-line sweep when Home appears and show a still illustration when Reduce Motion is enabled. Open the existing Step 7 delivery-note capture screen from the card using the current worker and warehouse session.
3. Reuse the Step 2 receiving cache, Steps 4–5 receipt and photo queues, and Step 7 delivery-note controller. The existing Step 7 upload and status APIs stay in the capture flow. This refresh adds no requests, packages, or migrations.
4. Reload the updated app on the iPhone 17 simulator for owner review of the layout, scan sweep, and entry into the capture flow. Skip automated checks for this UI update.

### Settings UI refresh

**Approved on iPhone.** The owner approved the refreshed Settings screen on the iPhone 17 simulator. The approved two-panel Settings and sign-out mockup replaces the previous image at `documents/designs/worker-mobile/08-settings-and-session.png`.

1. Update Settings with flag-and-name language tiles, a visible selection, the read-only assigned warehouse and inactivity rule, and the rounded shell navigation. Reuse the existing language choices, persistence, Sign In flag control, and English, Arabic RTL, and Simplified Chinese layout support.
2. Match the confirmation sheet to the mockup while preserving the draft count, warnings, Cancel, and confirmed sign-out. Show the idle limit already configured in the session controller. Reuse the existing warehouse session and Server Step 2 sign-out API. This refresh uses the current API and database schema.
3. Reload Worker Mobile on the iPhone 17 simulator for owner review, then publish the approved update with the mockup and progress record. Skip automated checks for this UI update.

## Step 2 — Offline order queue and receipt drafts

**Verified for iOS.** The authenticated Yiwu queue, carton editing during a simulated outage, and offline draft recovery passed on iPhone and iPad simulators. Automated checks confirmed sign-out cleanup. Android device verification stays in Step 8.

1. Fetch the worker-safe `GET /orders/awaiting?warehouseId=…` response through the existing authenticated API client. Deserialize only the queue and receipt fields the worker needs. Use the signed-in tenant, worker, and server-verified warehouse to scope storage and requests.
2. In `apps/worker-mobile/lib/offline`, add Drift tables and the initial SQLite schema for cached orders and local receipt drafts. Replace the cached queue only after a successful, valid response. Give each draft a stable UUID, preserve local edits and the order snapshot across offline restarts, and retain drafts when their orders leave the refreshed queue.
3. Build the receiving queue and the carton draft editor in `apps/worker-mobile/lib/features/receiving`. Use the queue and Check goods panels of `03-receiving-flow.png`, the Receiving entry from `02-home.png`, and sign-out guidance from `08-settings-and-session.png` and `13-session-recovery-and-sign-out.png`. Use one focus at a time on iPhone and show the queue alongside a selected draft where iPad width allows. Receipt confirmation and submission belong to later steps.
4. Let a worker resume a previously verified warehouse session offline within the existing 15-minute idle policy. First sign-in requires server verification. Reject a known revoked session. Surface the local draft count before explicit sign-out, and purge private queue and draft data before a different worker can use the device. Define the policy for confirmed outbox work when that feature is added.
5. Verify price and cost fields are excluded, order cache and draft IDs survive offline relaunch, failed refresh leaves existing drafts intact, and sign-out purges private data before a different account signs in. Run Flutter analysis and exercise the workflow on iPhone and iPad with synthetic data. Use the live queue only with an assigned test worker. Android verification stays in Step 8.

Server Steps 2–3 provide warehouse authorization and the receiving queue. Step 2 requires no server changes or new server migrations.

## Step 3 — Three-step receiving

**Verified for iOS.** Both simulators loaded the live Yiwu test order, corrected the receipt after review, and retained an offline-confirmed partial receipt through an app restart. Android device verification stays in Step 8.

Let a Yiwu worker select an assigned order, check each line, review the delivery, and confirm it locally during an outage.

1. Update the receiving queue and receipt screens in `apps/worker-mobile/lib/features/receiving`. Use the three stages from `03-receiving-flow.png`, the size, weight, and damage panels in `10-receiving-item-details.png`, and the locally saved state in `11-receipt-confirmation-states.png`. Keep a separate receipt screen on phones and the side-by-side layout on tablets. Localize the controls in English, Arabic, and Simplified Chinese.
2. Keep outstanding cartons prefilled and editable, including zero for a line that did not arrive. Save each line’s carton dimensions in cm, total weight in kg, and damage flag. Calculate CBM from measured dimensions and received cartons. Accept supported decimal inputs, show missing and extra cartons per line, and let workers return to the lines to correct them before confirming. The worker queue exposes expected aggregate CBM and weight, with no carton dimensions to prefill. The server owns tolerance findings and replacement-product validation.
3. Migrate the private Drift database from version 1 to 2 in `apps/worker-mobile/lib/offline`. Preserve existing carton drafts, UUIDs, and order snapshots. Confirm by atomically moving the draft into a durable receipt for the original API, tenant, worker and warehouse scope. Store its stable operation ID, confirmation time, summary snapshot, and receipt lines in the published shape. Keep a locally confirmed receipt readable from Receiving, make repeat confirmation idempotent, and require its eventual sync before starting another receipt for that order on the device. Keep confirmed receipts scoped to their original worker through sign-out and idle expiry. Continue purging cached orders and unconfirmed drafts.
4. Use `GET /orders/awaiting` against the live API for assigned orders. Validate the local record against the Server Steps 3–4 `POST /receipts/confirm` contract. Transport, reconciliation, and stock updates belong to Worker Mobile Step 4. Photo capture belongs to Step 5, and delivery-note intake belongs to Step 7. No server or Office Web changes are required.
5. Run Flutter analysis, focused UI and SQLite checks, and an iOS debug simulator build. With the live Yiwu test order on iPhone and iPad, correct cartons after review, enter measurements, flag damage, and locally confirm a partial receipt during a simulated outage. Reopen it after restarting and compare its persisted summary and measurements. Check that the version 1 draft and worker isolation are preserved. Android device verification stays in Step 8.

## Step 4 — Receipt sync and reconnect

**Verified for iOS.** Automated checks, iPhone live replay, authenticated iPad catch-up, and the owner’s Office Web display check passed.

1. Add authenticated `POST /sync/push` and `GET /sync/pull` calls through the shared request and refresh layer. Serialize sync, reuse the saved operation ID and exact payload after transport ambiguity, and only send receipts for the signed-in original worker and warehouse. Recheck the session before further requests or writes.
2. Migrate Drift to version 3. Keep the Step 3 outbox, require a one-time review before releasing migrated receipts, and send newly confirmed receipts automatically. The two Step 3 simulator receipts describe the same test delivery and have distinct operation IDs. Keep both guarded on upgrade and use just one for the live replay check. Persist retry state and move accepted operations atomically into receipt history with their official number and server findings.
3. Use foreground startup, resume, confirmation, explicit retry, and periodic retry while the app is active to recover after reconnect. Apply paged changes by refreshing the authorized receiving queue before advancing the tenant and warehouse cursor. Keep a partial order available for the next receipt once the refreshed queue arrives, and maintain a separate read-only receipt history.
4. Add the receipt section from `04-sync-and-uploads.png` and the saved, synced, and failed states from `11-receipt-confirmation-states.png`. Keep phone and tablet layouts and the three app locales. Show the temporary reference until approval, the server receipt number on success, and a retry or office-review action appropriate to each failure. Photo uploads remain in Step 5.
5. Run Flutter analysis, focused tests for exact replay, cursor recovery, migration and worker isolation, and an iOS simulator build. Use the live Yiwu API on iPhone and iPad. Submit only one designated synthetic delivery for lost-response replay and verify one receipt number and one stock movement against the server and Office Web. Keep Android device verification in Step 8. Server Steps 4–5 supply the existing sync and stock APIs.

## Step 5 — Photo evidence and upload retries

**Verified for iOS.** Automated checks, the native simulator build, and authenticated iPhone and iPad upload replay passed. The owner confirmed the Office Web evidence display on `RCPT-000001`. Android device verification stays in Step 8.

1. Use the Photos and confirm panel in `03-receiving-flow.png`, the damage evidence panel in `10-receiving-item-details.png`, the receipt status in `11-receipt-confirmation-states.png`, and the Photos section in `04-sync-and-uploads.png`. Add camera capture, previews, and receipt, line, piece, and damage evidence controls. Localize capture, waiting, retry, and permission messages and retain the phone and tablet layouts. Use the explicit damage flag to show missing damage evidence. The current worker order contract has no per-piece evidence policy, so avoid guessing which items require it.
2. Compress captured photos once and save their bytes and metadata atomically in the app-private Drift database. Migrate from version 3 to 4 and preserve earlier receipts and drafts. Keep a stable upload UUID, local receipt operation ID, optional original order-line ID, photo purpose, capture time, and owner scope. Purge abandoned draft bytes with their drafts and keep confirmed pending evidence isolated to its original worker through sign-out and expiry.
3. Integrate with the existing receipt acknowledgment and the authenticated Server Step 6 Files API. Resolve whole-receipt evidence to the official receipt ID and line, piece, and damage evidence to official receipt-line IDs. Preserve server line IDs in new acknowledgments and fetch scoped receipt details when a version 3 record lacks them. Use `POST /files?warehouseId=…` with immutable compressed bytes and the intended entity pair. Verify that the response matches the upload and attachment before recording the file ID and removing local upload bytes.
4. Retry temporary failures with the same upload UUID, bytes, and target. Keep photos waiting for receipt confirmation in their own queue. Show individual upload states and an actionable retry in Sync & uploads. Keep stock posting and receipt sync independent of photo capture, upload, and attachment failures. Leave delivery-note photos for Step 7.
5. Run Flutter analysis and focused checks for restart, worker isolation, receipt-line mapping, permanent rejection and upload replay. Use synthetic images and dedicated Yiwu test receipts on iPhone and iPad against the live API. Use simulator photo-library fixtures where a simulator has no camera feed. Test offline capture or import, process restart, receipt sync, a lost upload acknowledgment, and retry, then verify one file on each intended receipt or line and check it in Office Web. Keep Android device verification in Step 8.

The fallback iPad may reuse the designated confirmed receipt when signed in as its original worker. Use a distinct piece photo and a temporary test build to verify that attachment without submitting a second receipt.

## Step 6 — Dispatch

**Verified on iPhone.** Offline draft recovery, an authenticated live shortage, the corrected dispatch and packing list, and exact replay passed. The owner moved iPad and Android device verification to Step 8.

1. Enable Dispatch on Home and the Stock tab. Use `05-stock-and-customer-marks.png` for the stock view, `06-dispatch-flow.png` for the two-step dispatch, and `12-dispatch-shortage-and-packing-list.png` for shortages and packing. Reuse the Jahez theme and support phone, tablet, and all three locales. Use the customer mark and product descriptions from stock. The worker API has no destination catalog, so keep destination optional without inventing choices.
2. Use the existing authenticated Server Steps 5 and 7 `GET /stock?warehouseId=…` and `POST /dispatches` contracts. Cache worker-safe balances with the active session scope and group by customer, supplier, brand, and product. Migrate Drift to version 5. Store one editable dispatch draft per worker and warehouse, with quantities and the stock descriptions needed offline. Purge cached balances and editable drafts on shared-device sign-out.
3. Persist the operation UUID and exact request before confirmation. Retain the locked request for its original worker across restart and session expiry if the result is uncertain. Require an explicit online confirm or retry, preserve request order for indexed shortages, and avoid repeating stock movements. When the API rejects for insufficient stock, show requested and available cartons and refresh the stock before allowing a corrected confirmation. Show the official server packing list after a matching acknowledgment.
4. Run Flutter analysis and focused checks for the schema upgrade, offline draft recovery, worker isolation, unchanged retries, and shortage mapping. On iPhone with dedicated synthetic Yiwu stock, verify offline preparation, successful online confirmation, and a competing dispatch leaving too few cartons. Verify the official packing list and stock movement using the synthetic stock. Repeat the applicable device checks on iPad and Android in Step 8.

Use `RCPT-000002` for the live iPhone check. Match its three-carton receipt lot to customer mark `QA-DSP-YIWU-01` and the designated product before dispatching. Use a temporary simulator build to force a stock read failure for offline preparation and submit one competing carton immediately before the reviewed three-carton request. Verify the shortage leaves the ledger unchanged, then correct the selection to one carton and check its packing list, exact replay, and lot-linked movement. Leave one carton in the test stock.

### Stock UI refresh

**Approved on iPhone.** The owner approved the refreshed Stock screen on the iPhone 17 simulator. The approved mockup replaces `documents/designs/worker-mobile/05-stock-and-customer-marks.png`.

1. Update `lib/features/stock` with the Jahez search field, a single scrollable filter row, a summary of the matching stock items and cartons, and quantity-first stock cards. Reuse the Home shell's rounded navigation on Stock. Keep English, Arabic RTL, and Simplified Chinese labels and layouts.
2. Read balances through the existing scoped Stock repository and authenticated `GET /stock` contract. Calculate the summary from the visible positive balances. Preserve search behavior, pull to refresh, cached-stock and retry feedback, and existing CBM formatting. The refresh uses the current API and database schema.
3. Reload the iPhone 17 simulator, open Stock in the active worker session, and leave it open for owner review. Skip automated checks for this UI update.

## Step 7 — Receiving without an existing order

**Verified on iPhone.** Offline photo recovery and upload replay passed. The live Yiwu check covered DeepSeek extraction, Office review and retake, retry on iPhone, and receiving three cartons against the confirmed order. iPad and Android verification stays in Step 8.

1. Add the no-matching-order entry point to Receiving. Use `09-delivery-note-capture.png` for photo capture, preview, retake, and Save on device. Offer photo-library selection for the iPhone simulator and localize worker actions in English, Arabic, and Simplified Chinese. Use `04-sync-and-uploads.png` for the delivery-note upload list and `14-delivery-note-review-concept.png` for the uploaded confirmation layout. Show only states the API can confirm.
2. Reuse the app's image picker, JPEG compression, and multipart request layer. Add a Drift version 6 migration for delivery-note metadata and pending bytes. Persist a stable upload ID and immutable JPEG bytes under the original worker, tenant, and warehouse. Run retries independently of receipt and receipt-photo sync. Retain explicitly saved pending notes for the original worker across sign-out and expiry, and clear local JPEG bytes after acknowledgment.
3. Use the Server Step 6 authenticated `POST /files?warehouseId=…` with purpose `delivery_note` and no entity association. Validate the acknowledgment against the upload ID, warehouse, purpose, size, and empty association. Show the uploaded file reference and a retry action for recoverable failures. Keep upload failure and review status distinct.
4. After upload, open the status layout from `14-delivery-note-review-concept.png`, with re-entry from the delivery-note row in Sync & uploads. Read `GET /delivery-notes/:fileId` using the original worker session and verify the response's file and warehouse. Refresh while viewing and keep the most recent confirmed state if the connection drops. Use `POST /delivery-notes/:fileId/extract` for legacy uploads or failed extraction. Reuse the capture screen for a requested retake with a new upload ID. Keep the existing Drift version and store only the original upload metadata.
5. For an order-ready note, fetch the same worker's live receiving queue and open only the returned order with that exact ID. Reuse the receiving editor, existing draft, and receipt outbox. A stale or unavailable order keeps the worker on the note detail. Translate status, actions, and recovery messages into English, Arabic, and Simplified Chinese.
6. Run Flutter analysis, the full test suite, and focused tests for status transitions, account and warehouse scope, retry and order matching. Build for the iPhone simulator. Use synthetic Yiwu data to verify extraction, trader review, normal order confirmation, and a synced receipt with one stock movement. Check extraction retry or retake with a synthetic photo and keep the previous offline capture and replay evidence. iPad and Android device verification remain in Step 8.

The international handoff is live on `df725b2` with migration `0013_delivery_note_imports` and the `invoice.extract` consumer verified. Trader review uses Office Web Step 7 Imports and the standard draft order confirmation screen.

## Step 8 — Device and regional pilot verification

**In progress.** The iPad live queue, stock, dispatch, and delivery-note-to-receipt workflow passed. Authenticated Android, physical camera, and regional checks remain open. Record results by device and build.

1. Inventory connected hardware and installed runtimes. Boot the iPad mini and an available Android phone target without erasing existing device data. Run Flutter analysis and the full test suite. Build the applicable iOS simulator bundle and Android APK. Check release signing and distribution readiness for the App Store, Google Play, and the direct Android install.
2. On iPad and Android, sign in with assigned Yiwu test workers and verify Home, order and stock loading, language switching including Arabic RTL, and the receiving layout at phone and tablet sizes. Use `03-receiving-flow.png`, `04-sync-and-uploads.png`, `08-settings-and-session.png`, and `13-session-recovery-and-sign-out.png` as the device references.
3. Exercise offline receipt draft recovery after restart, reconnect sync and exact replay, independent photo upload retry, and original-worker isolation. Use separate synthetic orders where a receipt changes live stock. Check the delivery-note review and exact order handoff against `09-delivery-note-capture.png` and `14-delivery-note-review-concept.png`. Check that queue and cache content exclude prices and costs.
4. Verify the packing list and shortage recovery with designated test stock on iPad and Android. Use `06-dispatch-flow.png` and `12-dispatch-shortage-and-packing-list.png`. Verify the rejected dispatch leaves the ledger unchanged and the accepted dispatch posts once.
5. On a physical device, check camera permission and capture a non-sensitive synthetic image in the app. Verify preview and retake, offline save where applicable, and the resulting upload or attachment through the authenticated live API and Office Web. Record any unavailable hardware or signing dependency.
6. Check warehouse Wi-Fi and mainland mobile-data access without a VPN when a tester in Yiwu is available. Use Server Step 11's deployed API and regional compatibility checklist. Capture the build, target, workflow results, and outstanding distribution or network checks in progress before committing. Keep fixes inside Worker Mobile unless a dependency needs a separate owning-app update.

The iPad received three cartons against the confirmed order from synthetic note `a1db75b3`. For Android, test the locally signed debug APK on the isolated emulator or an authorized physical Android device. Use a USB data cable with USB debugging enabled for physical Android installation. A physical iOS device needs a signed installation or TestFlight build.

## Dependencies and verification

Use the order and sync contracts in the [server plan](../server/PLAN.md). Verify that a draft survives an offline app restart, a receipt syncs once after reconnecting, and a failed photo upload can retry separately.

[Worker mobile progress](../../progress/worker-mobile/PROGRESS.md)
