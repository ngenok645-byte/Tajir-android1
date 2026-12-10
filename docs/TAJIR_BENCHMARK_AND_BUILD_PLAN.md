# TAJIR AFRIQON: Integrated Platform Benchmark and Build Plan

**Status:** Design and source-audit baseline; not a claim that all features are implemented or tested.  
**Reference products:** Hello Tractor, Apollo Agriculture (Kenya), and Jiji.  
**Product principle:** Learn from publicly observable user workflows and general product patterns. Do not copy proprietary code, branding, screens, or protected content.

## 1. Product direction

TAJIR AFRIQON will be one connected agricultural commerce and services platform with role-based dashboards and a central management layer. It should be simple enough for farmers and first-time smartphone users, but provide reliable records, controls, and reporting for business operators.

The reference products inform different parts of the design:

| Reference | Product patterns to study | TAJIR application |
|---|---|---|
| Hello Tractor | Farmer-to-tractor booking, equipment owner workflows, job allocation, location and service records | Tractor Services marketplace, dispatch, owner/driver operations, maintenance, utilisation and earnings |
| Apollo Agriculture (Kenya) | Farmer-centred services, access to inputs, agronomic support, data-informed farm decisions and risk-aware services | Farmer profiles, farm plans, input access, education, research-backed guidance and future finance/insurance integrations |
| Jiji | Searchable listings, categories, seller profiles, location filters, buyer enquiries and simple contact flows | Trading marketplace for cereals, farm inputs, machinery, spares and services |

This is a product benchmark, not an assertion that TAJIR already has partnerships, finance facilities, insurance underwriting, or every capability offered by the reference companies.

## 2. TAJIR platform modules

1. **TAJIR Trading** — company and approved branch inventory; cereals, fertilisers, seeds, pesticides, feeds and other agricultural goods; buyer/seller listings; orders, offers and counteroffers; purchasing, sales, payments, expenses and stock movements.
2. **TAJIR Tractor Services** — service discovery and booking; ploughing, harrowing, tilling, spraying and transport; area/distance capture; location-aware allocation; job status; owner, driver and client workflows; maintenance, costs and earnings.
3. **TAJIR Farmers** — farmer and farm profiles; plots, crops, seasons, inputs, activities, yields, budgets and farm records; clear practical guidance with sources and dates.
4. **TAJIR Research Centre** — agricultural research, agribusiness economics, market intelligence, farm management, risk and insurance research, education and training. Distinguish verified findings from estimates and validate recommendations in practical projects.
5. **TAJIR Marketplace** — searchable products and services, approved sellers/providers, categories, location filters, enquiries and safe contact workflows.
6. **TAJIR Finance and Records** — transaction ledger, receipts, payment allocation, balances, branch budgets, expenses, owner earnings and reconciled reports. Any lending, payments or insurance products require separately approved providers, legal review and appropriate safeguards.
7. **TAJIR Management** — director overview, branch and account administration, permissions, approvals, audit trails, operational reports and performance comparisons across departments.

## 3. Account and security rules

Preserve the agreed eight account areas: Director/TAJIR, Client Buyer, Client Seller, Worker, Tractor Owner, Driver, Mechanic and Auto-spares Owner.

- Ordinary account roles should be able to register directly, subject to complete required details and validation. Director identities remain restricted to authorised people.
- Require full National ID name and National ID number; enforce uniqueness across all account types at the database/server boundary, not merely in one registration screen.
- Use phone number and four-digit PIN as the agreed sign-in experience; do not expose PINs to directors or other users.
- Enforce role access in server-side policies and functions. Hiding a button is not authorisation.
- Directors need company-wide oversight with scoped, audited access. Oversight must not silently impersonate users or expose credentials.
- Preserve buyer/seller permissions independently; a client may have one or both only as authorised.
- Backgrounding the app should lock it for PIN re-entry without unintentionally signing the user out. Explicit sign-out remains separate.

## 4. UX and operating principles

- One clear home dashboard with large, understandable entry points for Trading, Tractor Services, Farmers, Marketplace and Records.
- Role-specific views; users should not see unrelated private work from other roles.
- Search and filters should work by product, category, location and service.
- Show buyers product prices and totals without exposing internal stock counts or stock status, as already specified.
- Keep the agreed bag conversion (one bag = 90 kg) consistent wherever bags and kilograms are used.
- Support offline work with visible pending/synced states, durable queues, retry safety and duplicate prevention. Do not label cached information as live.
- Make measurement records usable by tractor owners and authorised directors, including date, location, measured area/distance, operator and sync status.
- Use plain language, clear empty/error states, accessible contrast, and practical confirmation steps for important transactions.

## 5. Source audit findings already recorded

The repository's existing production regression checklist and release gap register identify these items as not yet proven complete:

- General trading offline writes need a durable, idempotent outbox; existing offline support is partial.
- Land measurement persistence/sync is partial and needs airplane-mode, restart and reconnection tests.
- Branch stock transfers and receiving confirmation need end-to-end verification.
- The approved Africa-and-tractor brand asset is not yet in the repository; current icon/mark is not evidence that the requested final logo is installed.
- Registration changes need production Edge Function deployment verification and real registration tests.
- APK build success is not equivalent to device, database, permissions, or end-to-end acceptance testing.

These observations are from the repository's documented gap register and must be rechecked against the current source and deployed backend before implementation decisions are finalised.

## 6. Implementation sequence and release gates

### Phase A — Audit and protect
- Map current Flutter screens, data models, Supabase tables, RPCs, Edge Functions, row-level security policies and migrations.
- Record which requirements are implemented, partial, missing or unverified.
- Confirm production schema/function versions and signing-key continuity.
- Preserve working behaviour and existing customer data.

### Phase B — Stabilise the foundation
- Fix registration, global National ID uniqueness, phone/PIN authentication, role routing and server-side permissions.
- Verify background PIN lock, three-attempt lockout and offline unlock behaviour.
- Add durable, idempotent offline queues for supported business transactions.
- Establish reliable audit logs, transaction references and error handling.

### Phase C — Complete core commerce
- Verify product catalogue privacy, seller listings, order lifecycle and offers.
- Complete purchases, sales, mixed payments, expenses, stock movements, branch transfers and reconciliation.
- Verify director oversight and role boundaries against real test accounts.

### Phase D — Complete tractor operations
- Complete booking, pricing, location allocation, owner/driver assignment, job completion and status history.
- Complete GPS area/distance measurement persistence and offline sync.
- Complete tractor earnings, daily expenses, maintenance, mechanic requests and spare-parts workflows.

### Phase E — Farmer, research and marketplace services
- Add farm and crop records, practical guidance, market intelligence and research outputs.
- Clearly label source, publication date, evidence strength and whether a recommendation is verified or an estimate.
- Add broader listings and discovery without weakening seller/provider verification or user privacy.

### Phase F — Acceptance and release
- Run the repository regression checklist plus end-to-end tests on supported Android devices.
- Test fresh install and upgrade install, all eight roles, offline/reconnect flows, duplicate prevention, payments, reporting and PIN lock.
- Verify APK signature continuity, versioned release asset and download.
- Publish only after the required release gates pass; record open limitations honestly.

## 7. Definition of done

A module is not complete because its screen exists or its source compiles. It is complete only when:
- the intended role can perform the full workflow;
- server-side permissions prevent unauthorised access;
- records persist correctly and reconcile with related records;
- offline behaviour is safe where promised;
- errors and retries do not create duplicate or lost transactions;
- regression tests pass; and
- the release build is verified on a real Android device.

## 8. Immediate next engineering work

Start with a code-and-backend audit of authentication/roles, transaction and branch schemas, offline queues, tractor/measurement workflows, and the current logo/build pipeline. Convert each finding into a small, reviewable change with tests. Do not attempt a risky all-at-once rewrite of the existing app.
