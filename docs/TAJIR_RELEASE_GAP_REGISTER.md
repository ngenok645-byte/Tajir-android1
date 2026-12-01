# TAJIR Release Gap Register

This register supplements `TAJIR_PRODUCTION_REGRESSION_CHECKLIST.md`. A source-code match is not a passing functional test. Items remain open until the named test is run and its evidence is recorded.

## Confirmed source observations (2026-12-01)

| Area | Current evidence | Status | Required closure evidence |
|---|---|---|---|
| Release source invariants | `scripts/check_tajir_release_invariants.py` runs in Android workflow before build | Static check passed in build #936; APK build still running | Completed build, artifact inspection, then device tests |
| Driver offline updates | Driver job status updates are queued in SharedPreferences and synced later | Partial | Test airplane-mode update, restart, reconnect, retry, and verify exactly one server update |
| Land measurement offline | Land measurements are locally retained with pending/synced status and upserted to `land_measurements` | Partial | Test area and route measurement offline, app restart, reconnect, and owner/director visibility |
| Trading offline writes | Generic cached reads and driver/measurement queues are present; no general transaction outbox was located in `main.dart` | Open | Implement durable idempotent outbox for sales, purchases, expenses, payments and stock movements; test retries and conflict handling |
| Receipts | Receipt display/copy flow exists in `showTajirReceipt` | Partial | Confirm unique references for each transaction type; add shareable/printable PDF if required; test totals and source records |
| Session lifecycle | Current lifecycle observer signs out on hidden/paused/detached | Open | Do not sign out on ordinary app switching or screen lock; sign out on an explicit exit/sign-out action; test Android back/home/app switch |
| Branch stock and transfers | Branch and supplier/payment migrations exist; UI/source string scan did not establish complete transfer workflow | Unverified | Trace branch stock schema/RPC/UI end-to-end; test authorized transfer, receiving confirmation, audit trail and reconciliation |
| Approved TAJIR logo | Current source still uses a generic agriculture mark; approved logo image asset is not in repository tree | Blocked on asset | Add the user's approved image asset; verify launcher icon, splash and in-app branding |
| Production registration | Production Edge Functions were observed on older versions while PR branch contains National ID + ID-name handling | Deployment outstanding | Deploy reviewed functions, then test new customer and provider registrations against production without exposing identity data |

## Release rules

1. Do not merge this development branch or publish a production release merely because the APK compiles.
2. Do not treat static source checks as device, RLS, database, or workflow tests.
3. Keep production Edge Function deployment separate from source changes and verify deployed versions after an authorized deployment.
4. Preserve existing user data and signing-key compatibility during upgrade tests.
5. Record the test date, build SHA, test account role, steps, expected result, actual result, and evidence for every closed item.

## Minimum end-to-end regression sequence

1. Fresh install and upgrade install; confirm sign-in, session persistence and no data loss.
2. Register and sign in each of the eight roles; verify role-specific dashboards and server-side access boundaries.
3. Buyer catalogue privacy, order creation at zero stock, seller listing, director buyer/seller permission changes.
4. Purchases, sales, mixed payments, balances, expenses, stock movement, branch transfer and profit reconciliation.
5. Tractor booking, rate calculation, owner/driver assignment, job completion, earnings, maintenance, mechanic and spares workflows.
6. GPS area/distance measurement, offline persistence, synchronization and director/owner visibility.
7. Offline trading outbox, retry/idempotency, conflict handling and duplicate prevention.
8. Receipts and references, update check/download/install, Android back navigation, logout and common network/error states.
9. Verify signed APK certificate continuity and test installation over the currently deployed TAJIR version.


## Follow-up implementation (2026-12-01)

| Area | Change made | Status | Required closure evidence |
|---|---|---|---|
| Session lifecycle | Updated `TajirSessionGuard` so hidden/paused/detached lifecycle states pause the foreground idle timer instead of signing out. Returning to the app restarts the 15-minute foreground idle timer. Explicit sign-out and server-side revocation remain effective. Added a static regression invariant. | Implemented in `fix/session-background-persistence`; pending merge and device validation | On Android, sign in; switch to another app and return; lock/unlock; leave in background longer than 15 minutes; confirm session remains. Then leave TAJIR in foreground idle for 15 minutes and confirm timeout signs out. |


## Follow-up implementation (2026-12-01, account and order cleanup)

| Area | Change made | Status | Required closure evidence |
|---|---|---|---|
| Mistaken order deletion | Added a Director-only RPC migration and app action for unpaid/unfulfilled draft, pending, cancelled or declined orders. It refuses orders with linked customer payments, sales, deliveries or refunds, removes only orphaned sales-order item rows, and writes an audit log before deletion. | Source implemented; migration not yet deployed; CI pending | Apply migration through reviewed production deployment; test each order source with and without linked records; verify audit log and that paid/completed orders remain undeletable. |
| Account deletion | Customer account management currently supports archive/disable and restore while retaining financial history. Permanent anonymization/deletion from the deleted-account list is not yet implemented. | Partial | Confirm whether director deletion should cover customer accounts only or all eight role account types; implement safe tombstone/anonymization and auth removal with audit trail. |
| Approved TAJIR logo | No approved logo image asset is present in the repository. | Blocked on asset | Reattach the approved green-and-gold TAJIR logo image so it can be added as the actual launcher icon and verified in the generated APK. |
