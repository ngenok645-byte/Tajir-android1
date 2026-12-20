-- Correctly qualify the target owner row in driver measurement RLS.
drop policy if exists tractor_land_measurements_driver_insert on public.tractor_land_measurements;
create policy tractor_land_measurements_driver_insert on public.tractor_land_measurements
  for insert to authenticated
  with check (
    measured_by_user_id = auth.uid()
    and (
      exists (select 1 from public.tractor_owner_profiles o
        where o.id = tractor_land_measurements.owner_profile_id and o.profile_id = auth.uid())
      or exists (select 1 from public.tractor_owner_service_bookings b
        where b.id = tractor_land_measurements.service_booking_id
          and b.owner_profile_id = tractor_land_measurements.owner_profile_id
          and b.assigned_driver_profile_id = auth.uid())
    )
  );
drop policy if exists tractor_land_measurements_driver_update on public.tractor_land_measurements;
create policy tractor_land_measurements_driver_update on public.tractor_land_measurements
  for update to authenticated
  using (measured_by_user_id = auth.uid())
  with check (
    measured_by_user_id = auth.uid()
    and (
      exists (select 1 from public.tractor_owner_profiles o
        where o.id = tractor_land_measurements.owner_profile_id and o.profile_id = auth.uid())
      or exists (select 1 from public.tractor_owner_service_bookings b
        where b.id = tractor_land_measurements.service_booking_id
          and b.owner_profile_id = tractor_land_measurements.owner_profile_id
          and b.assigned_driver_profile_id = auth.uid())
    )
  );
