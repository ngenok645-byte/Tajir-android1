#!/usr/bin/env python3
"""Release-gate source invariants for TAJIR.

These checks are deliberately static: they catch regressions in critical wiring,
but do not replace device, database/RLS, or end-to-end acceptance tests.
"""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]

def read(path: str) -> str:
    file = ROOT / path
    if not file.is_file():
        raise SystemExit(f"FAIL: required source file is missing: {path}")
    return file.read_text(encoding="utf-8")

app = read("native/lib/main.dart")
customer = read("supabase/functions/tajir-customer-register/index.ts")
provider = read("supabase/functions/tajir-provider-register/index.ts")
identity_migration = read(
    "supabase/migrations/20261130210000_require_national_id_for_provider_registration.sql"
)

checks = {
    "all eight account areas remain represented": all(
        token in app for token in (
            "director", "buyer", "seller", "worker", "tractor_owner",
            "driver", "mechanic", "auto_spares_owner"
        )
    ),
    "buyer and seller permissions remain independently enforced": (
        "marketplace_can_buy" in app and "marketplace_can_sell" in app
    ),
    "customer registration validates ID number and ID-printed name": (
        "national_id_full_name" in customer
        and "nationalIdFullName.length < 2" in customer
        and "nationalIdFullName.length > 120" in customer
        and "replace(/\\s+/g" in customer
    ),
    "customer registration calls the seven-argument identity RPC": (
        "p_national_id_full_name: nationalIdFullName" in customer
        and "p_customer_type: customerType" in customer
    ),
    "provider registration validates and stores National ID securely": (
        "national_id_full_name" in provider
        and "register_tajir_provider_identity" in provider
        and "p_national_id: nationalId" in provider
        and "p_national_id_full_name: nationalIdFullName" in provider
    ),
    "provider registration is wired from the app form": (
        "'national_id': idNumber" in app
        and "'national_id_full_name': idName" in app
    ),
    "identity RPC is service-role-only": (
        "revoke all on function public.register_tajir_provider_identity" in identity_migration
        and "to service_role" in identity_migration
    ),
    "GPS land measurement has local pending storage and sync": (
        "tajir_land_measurements_" in app
        and "sync_status" in app
        and "from('land_measurements').upsert" in app
    ),
    "driver offline job updates have a retry/sync path": (
        "queueTajirDriverJobUpdate" in app
        and "syncTajirOfflineDriverUpdates" in app
    ),
    "versioned in-app update path remains present": (
        "checkTajirUpdate" in app
        and "downloadAndInstall" in app
        and "signed" in app
    ),
    "secure local PIN storage is wired to staff, provider and customer sign-in": (
        "FlutterSecureStorage" in app
        and "cacheTajirLocalUnlockPin(pin.text)" in app
        and "cacheTajirLocalUnlockPin(customerPin)" in app
        and "readTajirLocalUnlockPin" in app
    ),
    "background and idle locking preserves the Supabase session": (
        "AppLifecycleState.paused" in app
        and "await _lockIfConfigured()" in app
        and "await Supabase.instance.client.auth.signOut()" not in app[
            app.find("class _TajirSessionGuardState"):app.find("class AuthGate")
        ]
    ),
    "provider registration activates ordinary roles without director approval": (
        "verification_required: false" in provider
        and 'status: "active"' in provider
        and "register_tajir_provider_identity" in provider
    ),
    "receipt generation remains present": (
        "showTajirReceipt" in app and "receiptNumber" in app
    ),
    "tractor services are directly reachable from the mobile primary navigation": (
        "NavigationDestination(icon: Icon(Icons.agriculture), label: 'Tractor')" in app
        and "if (v == 4) {\n                      selectPage(5);" in app
        and "if (v == 5) {\n                      selectPage(5);" in app
    ),
    "independent customer land measurements do not require a tractor assignment": (
        "if(assignment!=null){ownerProfileId=assignment['owner_profile_id'].toString();serviceBookingId=assignment['id'].toString();}" in app
        and "if(record['owner_profile_id']!=null)" in app
        and "from('land_measurements').upsert(legacy)" in app
    ),
    "GPS farm measurements register or match a shared farm and retry offline": (
        "tajir_register_or_match_farm" in app
        and "'farm_id':row['farm_id']" in app
        and "'farm_id':record['farm_id']" in app
        and "'p_service_booking_id':serviceBookingId" in app
    ),
    "farm deduplication is server-serialized and keeps service jobs independent": (
        "create table if not exists public.tajir_farms" in read("supabase/migrations/20261212050000_tajir_shared_farm_registry_and_deduplication.sql")
        and "pg_advisory_xact_lock" in read("supabase/migrations/20261212050000_tajir_shared_farm_registry_and_deduplication.sql")
        and "add column if not exists farm_id" in read("supabase/migrations/20261212050000_tajir_shared_farm_registry_and_deduplication.sql")
        and "tractor_service_jobs" in read("supabase/migrations/20261212050000_tajir_shared_farm_registry_and_deduplication.sql")
        and "tractor_owner_service_bookings" in read("supabase/migrations/20261212050000_tajir_shared_farm_registry_and_deduplication.sql")
    ),
    "GPS measurement requests precise fixes and rejects weak or implausible samples": (
        "LocationAccuracy.bestForNavigation" in app
        and "p.accuracy>25" in app
        and "metres/seconds>80" in app
        and "openLocationSettings()" in app
        and "openAppSettings()" in app
    ),
    "customer tractor bookings can reuse a member farm across independent jobs": (
        "customer_list_my_farms" in app
        and "'p_farm_id':selectedFarmId" in app
        and "if(usesLandArea&&selectedFarmId==null)" in app
        and "Navigator.pop(context,{'acres':acres,'farm_id':record['farm_id']})" in app
        and "customer_list_my_farms" in read("supabase/migrations/20261213090000_customer_tractor_bookings_link_shared_farm.sql")
        and "farm_id" in read("supabase/migrations/20261213090000_customer_tractor_bookings_link_shared_farm.sql")
    ),
    "client dashboard opens the shared TAJIR HARVEST GUARD workspace": (
        "TAJIR HARVEST GUARD" in app
        and "TajirHarvestWorkspace()" in app
        and "Manage your farm, activities, expenses and harvest records" in app
    ),
    "offline measurement retries legacy and owner-linked records independently": (
        "var rowSynced=true;" in app
        and "try{await Supabase.instance.client.from('tractor_land_measurements').upsert(shared);}catch(_){rowSynced=false;}" in app
        and "await Supabase.instance.client.from('land_measurements').upsert(legacy);" in app
    ),
}

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(f'{"PASS" if passed else "FAIL"}: {name}')
print(f"\n{len(checks) - len(failed)}/{len(checks)} static release invariants passed.")
if failed:
    sys.exit(1)
