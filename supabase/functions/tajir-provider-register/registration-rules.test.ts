import { requiresBusinessDetails, requiresLocation } from "../_shared/registration-rules.ts";

Deno.test("tractor owner registration does not require a business name or location", () => {
  if (requiresBusinessDetails("tractor_owner")) throw new Error("tractor_owner must not require a business name");
  if (requiresLocation("tractor_owner")) throw new Error("tractor_owner must not require a location");
});

Deno.test("mechanic and auto-spares registrations require business details", () => {
  for (const role of ["mechanic", "auto_spares_owner"]) {
    if (!requiresBusinessDetails(role)) throw new Error(role + " must require business details");
    if (!requiresLocation(role)) throw new Error(role + " must require a location");
  }
});

Deno.test("worker and driver registrations do not require business details", () => {
  for (const role of ["worker", "driver"]) {
    if (requiresBusinessDetails(role)) throw new Error(role + " must not require a business name");
    if (requiresLocation(role)) throw new Error(role + " must not require a location");
  }
});
