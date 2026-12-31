// Registration rules shared by the provider Edge Function and its tests.
// Tractor owners may register as individuals; a company name and location are optional.
export function requiresBusinessDetails(roleCode: string): boolean {
  return roleCode === "mechanic" || roleCode === "auto_spares_owner";
}

export function requiresLocation(roleCode: string): boolean {
  return roleCode === "mechanic" || roleCode === "auto_spares_owner";
}
