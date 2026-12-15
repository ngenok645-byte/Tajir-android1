# TAJIR Full Product Comparison and Feature Integration Plan

Date: 2026-12-12
Baseline: main commit c2cb5907fb26e9f6de6aad84b339ac34ac7ec9a9 (TAJIR v985)

## Purpose

This is the acceptance scope for turning TAJIR into one coherent agricultural trading, farm-services and machinery marketplace. Use the useful public product patterns of Apollo Agriculture, Hello Tractor and established marketplaces as references. Do not copy their source code, brand assets, proprietary screens or claim a partnership.

A feature is not complete because a class, database table, SQL migration or label exists. It is complete only when a real user can complete the workflow, data is saved correctly, role permissions are enforced server-side, offline behaviour is safe where promised, and the workflow passes a test on Android.

## What the current source already indicates

These are source-level observations, not production acceptance results:

- Eight role areas are represented: TAJIR/director, buyer, seller, worker, tractor owner, driver, mechanic and auto-spares owner.
- Buyer/seller permissions are separate; product ordering, farmer listings, custom product requests, marketplace chat and customer reviews have source implementations.
- Branches, purchasing, sales, stock, payments, expenses, receipts and some director record oversight are represented.
- Tractor service booking, fleet, operator assignment, job progress, payments, expenses, maintenance and reports are represented.
- GPS area and route measurement, local pending records and sync routines are represented.
- Driver job updates have an offline retry path.
- Local four-digit PIN storage and lockout are represented.

Do not assume these workflows are complete, correctly connected to production Supabase, or visible to every intended role.

## Reference comparison and TAJIR requirements

### 1. Apollo Agriculture — farmer and agribusiness support

Bring the following useful capabilities into TAJIR HARVEST as a distinct farmer-support layer:

- Farmer/farm profiles: farm location, acreage, crops, seasons, production history and consent-controlled records.
- Farm planning: crop calendar, land preparation, planting, input planning, field activities and harvest records.
- Agronomy and advisory: practical crop guidance, pest/disease issue reporting, input-use guidance and escalation to a qualified adviser.
- Input access: seed, fertilizer, crop-protection and animal-feed catalogue, availability, order history and delivery/collection status.
- Farm economics: itemised production costs, expected versus actual yield, sales, gross margin and season comparisons.
- Risk and resilience: weather-risk notices where reliable data is connected, crop-risk records and insurance enquiry/referral workflow. Do not present an insurance policy or credit approval as guaranteed.
- Finance readiness: consent-based farm and transaction history that can support a future lender/insurer assessment; TAJIR must not claim to lend or insure unless the relevant regulated partner and product are actually integrated.
- Research Centre: dated, sourced research, market intelligence, field trials and clear separation of verified findings from estimates.

Acceptance: a farmer can maintain a season record, receive/view advice, order an input, record field activity and compare budget with actual results. Advisory content must identify its source/date and must not invent a diagnosis or guaranteed yield.

### 2. Hello Tractor — machinery access and fleet operations

Strengthen the existing tractor-service area into the primary service workflow:

- Customer booking: service type, county/region/village, map pin or location description, acreage, preferred date/time and contact.
- Service catalogue: ploughing, harrowing, tilling, planting, spraying and transport, with service-specific units and rates.
- Matching and dispatch: show suitable available providers for the area/date; allow owner acceptance or authorised TAJIR assignment; avoid assigning an unavailable tractor.
- Booking lifecycle: requested, quoted, accepted, assigned, scheduled, in progress, completed, cancelled and disputed, with timestamped history.
- Owner fleet: tractor profile, operating area, availability, service rates, calendar, earnings, expenses, utilisation and maintenance schedule.
- Driver operations: assigned tractor/job, farmer contact only when needed for the assigned job, navigation/location details, job start/finish, hours and issue reporting.
- Measurement: Apollo-informed simple GPS area and route capture; show accuracy and estimated status; attach measurement to booking; offline save and one-time sync; owner/director visibility according to access rules.
- Maintenance: service intervals, engine hours, repair history, downtime and return-to-service status.
- Settlement: quoted charge, verified cash/M-Pesa/bank payments, outstanding balance, owner share, TAJIR commission if configured, and auditable expenses.
- Service quality: completion confirmation, customer feedback, complaint/dispute handling and provider performance history.

Acceptance: a farmer can request a job, a suitable owner can accept or be assigned, a driver can execute it, acreage and price reconcile, payment is recorded, and the customer can confirm completion.

### 3. Marketplace apps — product discovery and trust

Improve both TAJIR's own trading catalogue and farmer/provider marketplace:

- Search by product, category, seller and location; filters for product type, unit, price range and availability where safe to disclose.
- Clear listing cards with real product images, description/specification, seller identity, location, unit, price and last-updated date.
- Seller tools: create/edit/pause listings, stock quantity, unit, photos, fulfilment area and order status.
- Buyer tools: product comparison, saved/favourite listings, basket or multi-item request, order history and clear status updates.
- Secure buyer-seller messaging linked to a listing/order; keep phone/contact disclosure controlled.
- Ratings and reviews only after a completed transaction; report listing, block abuse and dispute workflows.
- Order fulfilment: pickup/delivery choice, address/location, delivery progress, proof of handover and cancellation/refund rules.
- Trust and safety: verified/approved provider labels only where actually verified; report suspicious listing; audit price and status changes.
- Preserve TAJIR's special rule: TAJIR/directors control official TAJIR catalogue prices. A customer order must not be blocked solely because stock is zero; stock and fulfilment are handled transparently after the request.

Acceptance: a seller publishes a listing, a buyer discovers and enquires/orders, both communicate safely, order status is tracked, completed transactions can be reviewed, and unauthorised users cannot see private stock or records.

## TAJIR-specific non-negotiable requirements

- Eight role dashboards remain distinct with independent registration/operations and centralised TAJIR management/oversight.
- Director access is restricted to the approved director identities; director powers are never inferred from a display name.
- National ID number and ID-printed full name are required at registration, handled securely and never displayed in public marketplace screens.
- Phone and four-digit PIN sign-in; prompt for PIN whenever the app returns to foreground; three incorrect attempts trigger the configured temporary lockout.
- A normal app switch or phone lock must not unexpectedly sign the user out. Explicit sign-out must remain available.
- Offline sign-in must work only for a previously authenticated device/account with a securely cached PIN; new registration and server-only actions must explain when connectivity is required.
- Trading offline outbox must cover purchases, sales, stock adjustments/transfers, expenses and payments with stable idempotency keys, retry state, conflict handling and no duplicate posting.
- Branch stock is separate; transfers require authorised dispatch and receiving confirmation; all movements are auditable.
- Product quantities support bags and kilograms with 1 bag = 90 kg; price/kg remains the source pricing basis where configured.
- Supported payments include cash, M-Pesa, bank transfer, credit and split/multiple methods; references and verification are recorded.
- Client buyers/sellers must not see mechanic, spares, staff or other clients' private operations.
- Director can inspect all authorised business areas, account access, activity and audit history without silently impersonating users.
- Use the approved TAJIR logo (Africa map and tractor concept requested by the user) consistently for launcher icon, splash and in-app branding. Do not substitute a generic icon and call it approved.

## Priority implementation sequence

### P0 — Correctness and release blockers
1. Verify the installed app is built from the intended repository commit and displays the correct version/build identifier.
2. Audit and fix all navigation actions that are inert, read-only unexpectedly, hidden in the wrong role or routed to the wrong dashboard.
3. Verify authentication, foreground PIN lock, offline sign-in, registration and role routing against production configuration.
4. Verify Supabase migrations, Edge Functions, RLS and RPCs match the client source; do not deploy schema or function changes without reviewing impact and preserving data.
5. Fix the trading offline outbox and branch stock transfer/receiving workflows.
6. Verify the approved logo asset is included in all Android branding locations.

### P1 — Complete the core business workflows
7. Complete tractor booking, matching, owner acceptance, driver dispatch, completion, measurement and settlement end-to-end.
8. Complete marketplace listing, discovery, messaging, order fulfilment, reviews and dispute/report paths.
9. Complete branch, purchase, sale, payment, expense, stock and profit reconciliation.
10. Complete director oversight and role access controls, including editing and permanent deletion where authorised and legally appropriate.

### P2 — Add the farmer-support layer
11. Add farm profiles, seasons, crop calendars, field activity, farm budgets and harvest records.
12. Add a sourced advisory and Research Centre content workflow.
13. Add weather/risk notices only when a reliable data source is connected.
14. Add finance/insurance enquiry/referral workflows only with clearly identified real providers and consent.

### P3 — Quality and launch
15. Improve low-literacy navigation, role-specific dashboard cards, large controls, plain-language errors and accessibility.
16. Test small-screen Android, slow connections, airplane mode, interrupted sync, app restart and upgrade from the currently installed signed release.
17. Run role-by-role end-to-end acceptance and database/RLS tests.
18. Verify signing certificate continuity, release asset and update mechanism.
19. Publish one release only after all release-gate checks pass.

## Evidence required before calling TAJIR complete

For every test record: test date, APK version and source SHA, role/account used, steps, expected result, actual result, pass/fail, and screenshot/log or database evidence. Mark untested items as NOT VERIFIED, never PASS.

Required test roles: director, buyer-only, seller-only, dual buyer/seller, worker, tractor owner, assigned driver, mechanic and auto-spares owner.

Required environment coverage: fresh install, upgrade install, online Wi-Fi, mobile data, offline airplane mode, app force-close/reopen and Android background/resume.

## Immediate known gaps carried forward

- Generic offline transaction outbox for trading is not established by the current source audit.
- Branch stock transfer and receipt reconciliation require end-to-end verification.
- GPS accuracy, interrupted tracking, offline restart recovery, idempotent sync and role-based record visibility require real-device/database testing.
- Approved Africa-map-and-tractor logo asset is not present in the repository asset tree reviewed for v985.
- Production registration Edge Function and Supabase migration deployment must be checked independently from source commits.
- A successful signed APK build is not evidence that the visible UI or business workflows have changed or passed acceptance.
