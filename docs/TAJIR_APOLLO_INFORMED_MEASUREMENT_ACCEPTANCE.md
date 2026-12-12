# TAJIR Land Measurement — Apollo-Informed Acceptance Plan

The user has personally used Apollo Agriculture's measurement experience and confirmed it is suitable as a usability reference for TAJIR. TAJIR should reproduce the useful workflow principles in its own implementation, not copy Apollo's source code, branding, visual assets or proprietary interface.

## Existing TAJIR implementation found in source

`main.dart` currently includes:
- GPS boundary/route capture using Geolocator.
- Area calculation from recorded GPS boundary points, displayed in acres, hectares and square metres.
- Route distance in metres and kilometres, plus boundary perimeter.
- A simple drawn trace of the recorded points.
- GPS accuracy and point-count display.
- Local persistence of measurements while offline, with a connectivity-triggered retry.
- Measurement metadata for the recording user, tractor owner and, where assigned, service booking.
- A "Use this area" return action so measured acreage can feed a service workflow.

These are source-level observations only. They do not establish that GPS accuracy, offline restart recovery, Supabase row-level security, or owner/director visibility have passed device and production tests.

## Required user experience

Keep the flow straightforward for farmers and tractor operators:
1. Open **Measure Land** from the tractor-owner/driver workflow.
2. Choose **Land Area** or **Route Distance**.
3. Start GPS capture and walk/drive the boundary or route.
4. See the trace update, GPS point count, latest accuracy and live result.
5. Finish, review acres, hectares, square metres and perimeter.
6. Save the record and optionally attach the measured acreage to the relevant tractor-service booking.
7. Keep the record locally if offline; synchronise it when connectivity returns and clearly show pending/synced/error state.

## Measurement quality and record controls

- Reject GPS samples whose reported accuracy is invalid, non-positive, or worse than 20 metres; explain to the operator that they should move to an open area. This is a conservative capture filter, not proof of survey-grade accuracy.
- Warn when the GPS trace has too few points or an implausible jump.
- Preserve the original coordinate samples and timestamps for auditability.
- Allow a user to discard an incomplete measurement and clearly confirm before saving.
- Store who measured, tractor owner, booking (if any), measurement type, units, area, perimeter/distance, accuracy summary and capture time.
- Avoid duplicate uploads on retries; use a stable measurement ID and idempotent upsert.
- Keep offline measurements after app restart and device reboot.
- Enforce database access so the recording user, assigned owner and authorised TAJIR directors can see the appropriate records; unrelated clients must not see private farm coordinates.
- Clearly label GPS output as an operational estimate, not a certified legal survey.

## Required acceptance tests

1. Walk a known rectangular test area and compare the result with a trusted reference measurement.
2. Test a non-rectangular boundary and confirm the polygon closes correctly.
3. Test a route and confirm segment distances add correctly.
4. Confirm invalid/zero/negative and worse-than-20-metre GPS samples are excluded with a clear prompt; also test permission denied, GPS disabled and interrupted tracking.
5. Save offline, force-close/restart the app, then reconnect; confirm the record syncs once and remains visible.
6. Confirm the acreage can be returned to a tractor-service booking without unit conversion errors.
7. Verify access separately as owner, assigned driver, authorised director and unrelated client.
8. Confirm no data loss when a sync attempt fails partway through the legacy and tractor measurement writes.

## Release gate

Do not claim Apollo-equivalent measurement quality or production readiness until the above tests have been completed on real Android devices and against the deployed Supabase schema/RLS policies.
