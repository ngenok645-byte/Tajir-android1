# TAJIR AFRIQON — V1 Source of Truth

**Status:** Baseline for the clean native Android rebuild  
**Product:** One TAJIR AFRIQON Android application, one shared dashboard shell, role-aware capabilities  
**Primary market:** Kenya  
**Rule:** This document is the source of truth. Features not listed here belong in the backlog.

## 1. Product outcome

Deliver one professional, colourful, farmer-friendly **native Flutter Android app**. Every account uses the same dashboard structure, navigation and visual language. The home screen adapts its data and available actions to the signed-in account's permissions; it must not become a different app for each role.

The Android app is not a WebView wrapper. AppDeploy is a product/UX reference and web preview; Flutter is the Android client. One documented backend/API contract must serve all clients. Business rules must not be forked between web and Android.

## 2. MOSCOW requirements

### MUST HAVE — V1 release blockers

**FR-001 — One app and shared dashboard**
- One TAJIR AFRIQON app identity and one native Android package.
- One shared dashboard shell, top-level navigation, visual language and responsive tile/card layout.
- Dashboard tiles appear in rows, use clear supporting icons/illustrations, readable labels and short descriptions.
- Shared account header shows signed-in user's name and role.
- Each role sees only actions and records allowed by server-enforced permissions.
- TAJIR HARVEST GUARD is a shared module entry for all registered account types; private farm, financial and operational records remain permission-controlled.

**FR-002 — Accounts and sign-in**
- Support TAJIR Director, Client Buyer, Client Seller, Worker, Tractor Owner, Driver, Mechanic and Auto-spares Owner.
- Independent registration; ordinary accounts are not held for director approval.
- Director registration/privileges remain restricted to authorised director identities configured by the company. Names previously supplied: Mercy and Edwin (Edu). Never grant director rights from a user-selected role alone.
- Kenyan mobile number and four-digit PIN; no email or OTP dependency in the agreed sign-in flow.
- Registration captures full National ID name and National ID number; duplicate ID numbers are rejected. Never expose ID/PIN values in logs, dashboards or analytics.
- Forgot-PIN recovery must securely verify control of the registered phone; no insecure reset bypass.
- Clear inline validation and understandable English errors; never expose raw backend codes.
- Require PIN re-entry when the app resumes after leaving the foreground/locking the session, according to the agreed security timeout. Do not destroy a session on ordinary app switching.
- Three incorrect PIN attempts trigger a temporary lockout with a clear message.
- Server-side authorization and database row-level security are mandatory; hiding UI controls is not security.

**FR-003 — Marketplace / TAJIR Trading**
- Buy and sell maize, beans, wheat, rice, sorghum, millet and other cereals; fertilizers; seeds; pesticides/herbicides; animal feeds and other agricultural products.
- TAJIR-owned store and approved suppliers/traders can operate as branches/listing sources under central TAJIR oversight.
- Buyers browse product, description, unit and price, submit requested quantity and view their own order/request status.
- Buyers must not see internal branch stock quantities or stock availability. A zero-stock internal record must not prevent a buyer submitting an enquiry/request.
- Price visibility/editing is restricted to authorised TAJIR roles; approved buyer-facing prices are displayed to clients.
- Sellers create/manage permitted product listings.
- Non-catalogue requests capture product/description, quantity, unit and proposed price. Authorised TAJIR staff can approve, reject or negotiate/counteroffer; offers and responses appear in the relevant account.
- Support cash, M-Pesa, bank transfer, credit purchases and credit sales. Record method, amount, reference and outstanding balance.
- Use bags as the agreed cereal selling unit where applicable; one bag = 90 kg. Store underlying quantity/unit explicitly.
- Record purchases, sales, expenses, payments, shortages, stock movements and optional quality inspection. Branch stock and authorised transfers must reconcile.
- Branch managers operate within director-approved budgets and price limits; exceptions require director approval.

**FR-004 — Tractor Services**
- Primary dashboard feature, accessible to buyers/sellers and relevant service roles.
- Book ploughing/kulim, harrowing, tilling, spraying and transport.
- Capture county/region/village, farm/field, acres, preferred date, service, price basis and booking status.
- Calculate estimated total from measured/entered acreage and approved service rates; show rate and calculation before confirmation.
- Tractor owners manage tractors, operating areas, bookings, drivers, maintenance, earnings and daily expenses.
- Drivers see assigned work and necessary job details only. Owner assigns a unique driver ID and links a driver to one owner at a time.
- Owner contacts the client for a booking; driver receives client contact details only when assigned/authorised.
- Prefer available tractors serving the same area where practical.
- Tractor Service pricing is separate from produce/product prices.

**FR-005 — Land measurement**
- Simple GPS land-area and route-distance measurement for farmers, tractor owners and assigned drivers.
- Show a live trace/shape and area in acres, hectares and square metres; show route distance/perimeter where applicable.
- Capture GPS accuracy/point count and warn about weak GPS or implausible traces.
- Save locally while offline and sync safely later without duplicate records.
- Store recorder, timestamp, land owner/lessee where provided, and related booking/tractor owner.
- Prevent duplicate active farm/land records for the same real parcel using a review/matching workflow; never block separate jobs (ploughing, harrowing, planting) on the same land.
- Label GPS area as an operational estimate, not a certified legal survey.
- Restrict coordinates and farm details to the recorder, authorised owner/assigned operator and authorised TAJIR oversight.

**FR-006 — TAJIR HARVEST GUARD**
- Visible shared module for every registered account.
- V1 entry points: Farm Management, Harvest records, Farm Performance, Research & Advisory, Risk & Insurance and Farm AI.
- Record farm/crop/season, activities, costs, harvest and performance where the account has permission.
- Keep private farm records private; access is based on ownership, assignment and role.
- AI outputs are guidance/estimates, not verified diagnosis or guaranteed yield/insurance outcomes.

**FR-007 — Reliability and usability**
- Clear loading, empty, offline, permission-denied, validation and server-error states.
- Android back navigation works; forms prevent accidental duplicate submission.
- Legible text, adequate touch targets, icon plus text labels, good contrast and scalable layouts.
- Offline mode supports local capture for explicitly supported records; cached data is visibly marked and never represented as live server data.
- Pending writes are durable across restarts, idempotent and retried safely; conflicts are surfaced rather than silently overwritten.

**FR-008 — Safe updates and release**
- Versioned native APK, correct package identity and version code.
- Preserve release signing-key continuity. Never commit keystore/passwords.
- In-app update check can download a signed APK and guide the user through Android installation approval. Android does not permit an ordinary app to silently replace itself.
- Verify APK, signature, download and upgrade over the currently distributed signed app before release.

### SHOULD HAVE — after V1 core passes
- In-app messages/offers and notifications for order, booking and negotiation status.
- Director reports across branches: sales, purchases, expenses, payments, stock and profit reconciliation.
- Receipts with unique transaction references and share/print support.
- Optional product quality inspection and supplier performance.
- Mechanic repair requests and auto-spares ordering integrated with tractor-owner workflows.
- Local-language support and optional voice guidance.
- Research Centre with dated citations and separation of verified findings from estimates.

### COULD HAVE — backlog
- AI crop/photo diagnosis with sourced agronomy guidance.
- Advanced farm budgets, forecasts, insurance risk scoring and crop calendars.
- Market-price intelligence, farm leasing marketplace and expanded logistics.
- Rich analytics, external integrations and fleet optimisation.

### WON'T HAVE in V1
- A WebView-only Android app.
- Separate unrelated dashboards/apps for each role.
- OTP/email as a required step in the agreed Kenyan phone + PIN flow.
- Silent APK installation or bypassing Android security prompts.
- Public exposure of branch stock, PINs, National ID data, private farm coordinates or other users' records.
- Unverified AI advice presented as guaranteed fact.
- Unplanned features not approved into this document.

## 3. Technical baseline

| Concern | V1 decision |
|---|---|
| Android client | Native Flutter/Dart; no WebView shell |
| UI architecture | Feature-first modules with MVVM-style separation: screens/widgets → view models/controllers → repositories → API/local data sources |
| State | One consistent state-management approach across features |
| Backend | Existing TAJIR Supabase project and reviewed Edge Functions/RPCs, after schema and RLS audit |
| Security | Server-side role checks and RLS; sensitive identity/PIN data never logged |
| Offline | Durable local store/cache plus transactional outbox, stable IDs, idempotency and explicit sync status |
| GPS | Android location permissions, accuracy-aware capture, preserved samples and timestamps |
| Updates | Signed GitHub release APK; updater downloads and opens Android package installer |
| CI | GitHub Actions: format/analyze/test, Android build, signing verification, artifact/release checks |
| Environments | Development/staging separated from production; no demo records in production |

**Initial repository audit finding and rebuild action:** The original main-branch workflow extracted Flutter source from TAJIR_flutter_app.zip and overwrote its lib/main.dart with a duplicate root main.dart. On this rebuild branch, the app source has been moved into a checked-in native/ Flutter project with native/pubspec.yaml and native/lib/main.dart as the single source of truth; the duplicate WebView APK workflow and misspelled inactive workflow directory have been removed from this branch. Android scaffolding is still generated in CI for now. Before merging, the native build must pass CI and the package/signing identity must be verified. Do not discard tested business logic or signing identity without tracing it first.

Set and document actual minSdk, targetSdk and compile SDK after inspecting plugin requirements and current Play policy. Keep existing Android application ID and signing certificate for upgrade compatibility unless a deliberate migration is approved.

## 4. Development guardrails
- Every issue, branch and pull request names the FR IDs it implements.
- Implement only MUST HAVE requirements until V1 passes its quality gate.
- If a requested change is not listed, ask whether it is necessary for V1; otherwise add it to backlog.
- API/database changes include authorization, error-state and migration tests.
- Source inspection alone is not proof of completion.

## 5. Definition of Done
A requirement is Done only when:
1. Implementation matches the requirement without unrelated scope expansion.
2. UI works on small and large Android screens with clear icons/labels and shared-dashboard behaviour.
3. Loading, empty, invalid input, permission denied, offline, retry and server failure states are handled.
4. Server-side authorization/RLS tests prove users cannot access another role's private data.
5. Automated unit/widget/integration tests, formatting and static analysis pass.
6. Acceptance and edge-case tests are run and actual results recorded.
7. Offline tests include airplane mode, force-close/restart, reconnect and duplicate/retry checks where applicable.
8. Release APK builds, signature verifies, artifact is downloadable and version metadata is correct.
9. Fresh-install and upgrade-install checks pass; existing user data is preserved.
10. Evidence records FR ID, build SHA, test date, test role, steps, expected/actual result and result.

## 6. V1 sequence
1. Audit existing Dart features, Supabase schema/functions/RLS, assets, package ID and signing certificate.
2. Establish clean checked-in Flutter project structure without losing working business logic.
3. Build shared branded dashboard, navigation, role-aware actions and account/session flow.
4. Verify registration/login and server-side permissions for all eight roles.
5. Verify marketplace, stock, payments and branch workflows.
6. Verify tractor booking, owner/driver workflows and GPS measurement.
7. Verify Harvest Guard shared entry and protected farm records.
8. Implement durable offline queue/sync for agreed V1 records.
9. Run full regression/quality gate and signed upgrade test.
10. Publish only after all release blockers have evidence.

## 7. Open decisions to resolve by audit, not guesswork
- Exact production application ID and signing certificate from the last distributed APK.
- Current Supabase schema, deployed Edge Function versions, RLS policies and production environment variables.
- Whether the official TAJIR AFRIQON logo source asset is in the repository or must be re-uploaded.
- Secure phone-based PIN recovery method; no insecure reset bypass.
- Android target SDK and current Play Store compliance requirements at release time.
