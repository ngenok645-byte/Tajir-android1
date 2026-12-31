// Keep provider registration requirements shared by the Edge Function and its tests.
// Tractor owners may register as individuals; a company name is optional.
export function requiresBusinessDetails(roleCode: string): boolean {
  return roleCode === "mechanic" || roleCode === "auto_spares_owner";
}

export function requiresLocation(roleCode: string): boolean {
  return roleCode === "mechanic" || roleCode === "auto_spares_owner";
}
