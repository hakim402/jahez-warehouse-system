# Jahez Warehouse System agent guide

Jahez connects office purchase orders to warehouse receiving, dispatch and stock. Start with the owning app below. On this workstation, the [documentation index](documents/README.md) links its roadmap, plan, progress and design references. The repository deliberately excludes `documents/` from Git. In a fresh checkout, use the versioned source and runbooks below and obtain the local records when the task depends on them. Keep private documents, invoice samples, credentials and signing material local.

| App | Owns | Versioned entry points |
| --- | --- | --- |
| Backend | NestJS REST API, background jobs, authorization, stock ledger and migrations | [Setup](apps/server/README.md) · [Feature modules](apps/server/src/modules/) · [Migrations](apps/server/db/migrations/) |
| Office Web | React/Vite dashboard for owners and traders, with warehouse-scoped queries and live updates | [Features](apps/office-web/src/features/) · [API layer](apps/office-web/src/api/) · [Pilot checks](apps/office-web/test/README.md) |
| Worker Mobile | Flutter worker sessions, receiving, evidence, dispatch and offline recovery on iOS and Android | [Features](apps/worker-mobile/lib/features/) · [API layer](apps/worker-mobile/lib/api/) · [Offline store](apps/worker-mobile/lib/offline/) |

## Workflow for every step

1. Read the owning app’s roadmap, numbered plan and progress entry from the [index](documents/README.md#plans-and-progress). Check the current source and working tree. Use the latest dated evidence for the relevant environment.
2. Before editing app code, update the same step in its local plan with the change, dependencies and acceptance checks. For client work, read the [API contract](documents/api/BACKEND-INTEGRATION.md). For UI work, inspect the approved screen reference in the [design index](documents/designs/README.md) or the user’s attachment. If an approved image is missing and the implementation depends on it, ask for that reference.
3. Work within the requested apps and step. Reuse the owning feature’s services, request layer and UI controls. If a change touches multiple authorized apps, link their steps and update the API guide when the contract changes.
4. Run the checks appropriate to the change and the user’s requested scope. Record the date, result, environment and remaining checks in the matching local progress entry. Update plan status to match. For documentation changes, check paths, links and commands against the checkout.
5. Keep unrelated changes outside the commit. Respect the user’s review, test, commit and push checkpoints. Keep the existing Git exclusion for local documents. Deploy only on explicit request.

## Warehouse rules

- Enforce tenant, role and warehouse access on the server. Keep prices and costs out of worker responses and offline caches.
- Route stock changes through inventory. Use the same server operations for online receipts and offline replays. Preserve original worker attribution, idempotency and independent photo retries. Confirm dispatch online and publish stock events after commit.
- Keep regional configuration and credentials separate. Use synthetic or redacted records for checks. Start operational work with the [regional runbook](deploy/RUNBOOK.md) or the [Hostinger runbook](deploy/hostinger/RUNBOOK.md).

## Local checks

Run from the repository root with the owning app’s dependencies installed.

| App | Commands |
| --- | --- |
| Backend | `pnpm --dir apps/server typecheck` and `pnpm --dir apps/server build` |
| Office Web | `pnpm --dir apps/office-web build` (includes type checking) |
| Worker Mobile | From `apps/worker-mobile`, run `flutter analyze` and the relevant `flutter test` targets. Use the device requested for visual review. |
