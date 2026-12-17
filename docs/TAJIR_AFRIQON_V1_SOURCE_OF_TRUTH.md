# TAJIR AFRIQON One — Version 1 Source of Truth

**Status:** Foundation specification — implementation must follow this document.  
**Product:** One native Android application, one shared dashboard shell, role-aware access.  
**Brand:** TAJIR AFRIQON (AFRIQON spelling), green and gold, official user-supplied logo.  
**Primary market:** Kenya.  
**Existing product references:** AppDeploy TAJIR AFRIQON One experience; prior native Flutter APK iterations; Apollo-style land measurement; Hello Tractor-style service discovery. References guide product decisions, not copying.

## 1. Product outcome

Deliver one dependable, professional, farmer-friendly Android app that brings together agricultural trading, tractor services, farm records and TAJIR HARVEST GUARD. Every account uses the same app shell and dashboard structure. The available actions and records are controlled by account permissions; private records and financial information are never exposed merely because the dashboard is shared.

This is a new, clean v1 implementation. Existing APKs, the AppDeploy web app and historical builds are references to audit—not proof that a feature is complete. Do not ship a WebView wrapper as the native app.

## 2. MOSCOW requirements

### MUST HAVE — v1 release blockers

**FR-001 — Native app and identity**
- Flutter native Android application; no WebView as the primary interface.
- App name TAJIR AFRIQON; use the approved logo for launcher icon and in-app brand locations.
- Green/gold agricultural visual identity, accessible contrast, large touch targets, readable labels and helpful icons on every major module.
- One shared navigation shell and one dashboard design for all account types.
- Dashboard actions displayed as colourful, well-spaced tiles/cards in rows, not a long plain list; responsive on small Android screens.

**FR-002 — Registration and sign-in**
- Kenyan phone number and 4-digit PIN; no email requirement and no OTP.
- Capture full National ID name and ID number; enforce unique ID number.
- All non-director roles can register independently without director approval.
- Director registration is restricted to the two identities designated by the owner: Mercy and Edwin (Edu). Do not expose an unrestricted public Director role.
- Ask for PIN again when the app is reopened/resumed after leaving it, rather than silently keeping a long-lived unlocked session.
- Clear, human-readable validation and sign-in errors; never show raw technical codes.
- Do not store a plain-text PIN. Secure credentials and sessions; rate-limit failed attempts and temporarily lock after three incorrect PIN attempts.
- Account recovery must not silently weaken identity security. Since the owner explicitly declined OTP, recovery needs a documented, auditable TAJIR-assisted identity-verification flow before implementation.

**FR-003 — Roles and access**
- Roles: Director (TAJIR), Client Buyer, Client Seller, Worker, Tractor Owner, Driver, Mechanic, Auto-spares Owner.
- One common dashboard framework; role-specific cards/actions and server-enforced permissions.
- Director oversight of all accounts, dashboards, records, branches, settings and authorised corrections.
- Director controls whether a client can use buyer, seller or both modes.
- Tractor owners can also use seller/trading capabilities.
- Clients must not see mechanic/auto-spares management actions unless separately authorised.
- Keep account ownership and audit history on edits, approvals, transfers and deletions.

**FR-004 — Trading marketplace**
- Product categories: maize, beans, wheat, rice, sorghum, millet and other cereals; fertilizers; seeds; pesticides/herbicides; animal feeds; other agricultural products. Directors can add categories.
- Support TAJIR store and approved traders/suppliers as branches; separate branch stock; authorised stock transfers.
- Record received quantity, shortages and optional quality inspection.
- One bag = 90 kg; show bag quantity and price per kg where configured.
- Only TAJIR/directors can set official selling prices. Buyers see price and total, not internal stock levels.
- Zero stock must not automatically block a buyer request/order; represent availability honestly and route for fulfilment.
- Payments/settlement records: cash, M-Pesa, bank transfer, credit purchase and credit sale.
- Non-catalogue requests capture product, description, quantity, unit and proposed price; support director approval/rejection/negotiation and offers/counteroffers in the client account.
- Branch managers may sell within director-approved price/limit rules and buy within assigned budgets/price limits; exceptions require director authority.
- Record branch cash, M-Pesa, bank activity and expenses; director reporting for profit/loss sharing.

**FR-005 — Tractor services**
- Primary dashboard module, discoverable by buyers/sellers and authorised service accounts.
- Services: ploughing/kulim, harrowing, tilling, spraying and transport.
- Booking captures county/region/village, farm/land, acres, preferred date and service.
- Quote/total calculated from configured service and area pricing; do not invent prices.
- Support booking status, owner contact and job assignment; owner contacts client, driver receives client contact when job is assigned/ready under the agreed workflow.
- Prefer suitable tractors already operating in the same area.
- Tractor owner can manage tractors, operating area, bookings, earnings and daily expenses; owners may also act as drivers.
- Drivers are linked to one owner at a time and receive an owner-assigned unique ID.
- Mechanic and auto-spares marketplace with role-appropriate director oversight.

**FR-006 — Land measurement and farm identity**
- Simple, understandable land measurement with visible measured boundary shape and calculated area.
- Must work offline for field measurement/recording where device location capability permits; clearly show accuracy/measurement limitations.
- Prevent duplicate active farm/land records for the same real parcel using location/boundary and owner/lessee checks plus a review flow; do not rely only on farm name.
- The same land can have multiple distinct tractor jobs (for example ploughing, harrowing and planting); prevent duplicate land identity, not legitimate service bookings.
- Store land owner/lessee identity and link land records to TAJIR HARVEST GUARD, tractor owner/driver and director views according to permissions.

**FR-007 — TAJIR HARVEST GUARD**
- Available in the shared app to every registered account; permissions protect private farm data.
- Includes farm management, harvest records, farm performance, research/advisory, risk/insurance and Farm AI.
- Farm records, crop/season, inputs, activities, harvest, costs, yields and outcomes.
- Research Centre: evidence-based agricultural research, agribusiness economics, market intelligence, farm management, risk/insurance, education/training. Clearly distinguish verified findings from estimates; show source and date when research is presented.
- AI crop/farm assistance must label uncertainty and must not present guesses as verified diagnosis.

**FR-008 — Offline records and sync**
- Offline capability focuses on permitted data capture and viewing cached/locally created records, not pretending that remote marketplace actions have completed.
- Queue eligible changes safely; show pending/synced/failed states and allow retry.
- Preserve records through app restart; handle duplicate submissions and sync conflicts without silent data loss.
- Clearly indicate when a feature needs internet.

**FR-009 — Common app navigation and support**
- Shared home/dashboard for all accounts with role-aware cards.
- Modules include Overview, Marketplace, Tractor Services, Farm Management, Harvest/TAJIR HARVEST GUARD, Farm Performance, Research & Advisory, Risk & Insurance, Farm AI, Messages and Accounts & Branches (restricted by role).
- Direct TAJIR contact/support entry point.
- Back navigation behaves correctly; no dead-end screens.

**FR-010 — Security, privacy and audit**
- Enforce permissions in backend/data layer, not just by hiding buttons.
- Protect National ID and personal data; restrict access to authorised roles.
- Audit important actions: account/role changes, price changes, stock transfers, approvals, payments, land edits, job assignment and deletions.
- Permanent deletion only where explicitly authorised and legally appropriate; retain required audit trail.

### SHOULD HAVE — after core flows are stable
- In-app update checking/download/install handoff for signed compatible APK releases; Android may still require user confirmation to install an update.
- Receipt/document reading and assisted data entry.
- Rich photos/messages on farm, product and service records.
- More complete director reports, branch profitability and profit/loss sharing.
- Better low-connectivity map tiles and measurement quality indicators.
- User-configurable notification preferences.

### COULD HAVE — later backlog
- Advanced AI crop image diagnosis and voice guidance in local languages.
- Expanded insurance-provider integrations and digital claims.
- Advanced market-price intelligence and predictive agronomy.
- Social growth, referrals, public seller storefronts and promotional campaign tools.
- Wider integrations with external agricultural platforms, subject to permission and commercial agreements.

### WON'T HAVE in v1
- A WebView-only APK presented as a native app.
- Public self-registration for Director.
- OTP-based sign-in or email-only sign-in.
- A different unrelated dashboard for every role.
- Displaying internal stock counts or private branch financials to ordinary buyers.
- Automatic approval of financial, pricing or identity-sensitive exceptions without configured authority.
- Unverified AI advice presented as confirmed fact.
- New features added during v1 without an FR ID and acceptance criteria.

## 3. Technical baseline

| Area | v1 decision |
|---|---|
| Android client | Flutter stable / Dart; native Android build |
| Architecture | Feature-first modules with MVVM-style presentation, repositories and services; shared design system |
| State management | One documented state-management approach selected and pinned before feature implementation; avoid mixed patterns |
| Backend | Audit existing Supabase project, migrations, functions and policies before reuse; keep one authoritative backend |
| Local storage | Encrypted/appropriate local database for permitted offline records and a durable sync outbox |
| Sync | Idempotent operations, explicit pending/synced/failed states, conflict handling and retry |
| Authentication | Kenyan phone + 4-digit PIN; secure server-side verification and protected device session; no plain PIN storage |
| Permissions | Role and record-level authorisation enforced by backend policies/functions |
| Android baseline | Minimum API 23 unless audited plugin/device requirements justify a documented change |
| Release | Signed APK/AAB with preserved signing identity; versionCode increases monotonically |
| Updates | Signed compatible package and explicit Android install consent; do not promise silent self-install |
| Quality | Automated unit/widget/integration checks plus manual acceptance on real Android devices |

**Architecture rule:** AppDeploy is a product/design reference and may remain a companion web experience, but native Flutter is the Android source of truth. Do not create two competing Android workflows or copy an AppDeploy URL into a WebView and call it done.

## 4. Delivery sequence

1. Audit current Dart source, bundled Flutter project, Supabase schema/functions/policies, app icon, signing configuration and all GitHub workflows.
2. Freeze v1 source-of-truth requirements and technical baseline.
3. Create clean native Flutter project structure and shared theme/navigation/dashboard.
4. Implement authentication, account roles and backend permission checks.
5. Implement offline foundation and sync before dependent data-heavy modules.
6. Implement land identity/measurement, then tractor services.
7. Implement marketplace and branch/finance controls.
8. Integrate TAJIR HARVEST GUARD modules and AI/research safeguards.
9. Add messaging, reports, support and update channel.
10. Run acceptance, edge-case, offline, compatibility, privacy and release-signing gates.
11. Produce and verify a new installable APK; publish checksum, version and build provenance.

## 5. Definition of Done

A feature is not complete because it compiles or appears on screen. It is done only when:
- Its FR ID is implemented and documented.
- Happy path, invalid input, permission denial, network failure and offline/retry behaviour are tested as applicable.
- Data persists after app restart and syncs without duplication.
- A user in the wrong role cannot access the action or underlying data.
- UI is legible and usable on a small Android screen; all important tiles have meaningful icons and labels.
- Automated tests pass and manual acceptance evidence is recorded.
- No unresolved critical/high-severity security or data-loss issue remains.

**APK release gate**
- App installs cleanly on a supported Android device.
- Package ID, app label, version and launcher icon are correct.
- APK is signed with the intended release key; update compatibility is verified against the user's installed app before replacing it.
- APK checksum and artifact are available.
- Build log is green; no silent fallback to an older APK or WebView wrapper.
- Smoke tests cover registration, login/PIN lock, each role's landing dashboard, one trading flow, one tractor booking, land measurement, Harvest Guard, offline capture/sync and app resume lock.

## 6. Known risks / decisions to resolve during audit

- The existing repository has a large monolithic `main.dart`, a legacy workflow that extracts a bundled Flutter ZIP and overwrites its `lib/main.dart`, and a second workflow that generates a WebView wrapper. Consolidate to one native Flutter workflow only after inspecting signing and source provenance.
- Existing APK signing identity must be preserved if users need an in-place update. Do not change application ID or signing key without an explicit migration plan.
- The requested no-OTP PIN recovery method requires secure manual identity verification; a phone number alone is not adequate proof.
- Offline location measurement depends on Android location permissions, GPS availability and recorded accuracy; offline basemap display is a separate capability.
- Existing Supabase migrations, RLS and Edge Functions must be audited before declaring authentication, director access, or data security production-ready.
- The owner has reported previous APKs did not show expected layout/features and that director access, offline records and land measurement needed verification. These remain open until retested on the actual build.

## 7. Scope change rule

Every new request must be classified as MUST / SHOULD / COULD / WON'T for the current release and linked to an FR ID. If it is not necessary for v1, record it in the backlog rather than expanding the active build.
