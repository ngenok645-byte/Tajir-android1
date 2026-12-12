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

app = read("main.dart")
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
    "GPS land measurement rejects invalid and weak-accuracy samples": (\n        "p.accuracy.isFinite" in app\n        and "p.accuracy<=0" in app\n        and "p.accuracy>20" in app\n        and "this sample was not recorded" in app
        and "measuring=false;message='GPS tracking stopped:" in app\n    ),\n    "GPS land measurement has local pending storage and sync": (
        "tajir_land_measurements_" in app
        and "sync_status" in app
        and "from('land_measurements').upsert" in app
    ),
    "land measurement filters invalid and weak GPS samples": (
        "p.accuracy>20" in app
        and "GPS signal is weak" in app
    ),
    "land measurement rejects implausible GPS jumps": (
        "metres/seconds>15" in app
        and "unexpected GPS jump" in app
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
}

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(f'{"PASS" if passed else "FAIL"}: {name}')
print(f"\n{len(checks) - len(failed)}/{len(checks)} static release invariants passed.")
if failed:
    sys.exit(1)
