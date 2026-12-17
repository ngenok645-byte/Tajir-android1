# Native port map: AppDeploy workspace to Flutter

Captured from AppDeploy snapshot `1797476978472`. The original React, CSS, backend routes, package metadata and UI tests are preserved beside this file.

## AppDeploy workspace sections

| AppDeploy section | Native port direction |
|---|---|
| Overview | Keep the existing role-aware Flutter dashboards; adopt the compact green/gold visual language and clear action tiles. |
| Marketplace | Keep the existing Supabase-backed TAJIR and customer marketplace. Do not replace it with the three sample products in the AppDeploy preview. |
| Tractor Services | Keep the existing booking, owner/driver workflows, rate cards and shared land registry. Preserve offline land measurement and duplicate-land matching. |
| Farm Management | Add native farm profiles, crop activities, inputs and expense capture. Offline entries must queue locally and sync safely when connected. |
| Harvest | Add harvest quantity, bag weight, quality, buyer, sale price, date and profit/loss views. Clearly label planning estimates separately from measured results. |
| Research & Advisory | Add a research centre for dated, sourced findings, market intelligence, agribusiness economics, farm management and farmer training. |
| Risk & Insurance | Add farm risk assessments and insurance workflow only when backed by defined data, provider rules and user consent. |
| Farm AI | Port the question-and-answer flow to a verified native API integration. Ask for crop, variety, location, stage, symptoms and recent inputs when needed. Do not present AI suggestions as confirmed diagnosis. |
| Receipt reader | Port camera/gallery capture and receipt extraction; require the user to review and confirm extracted values before saving expenses. |
| Messages | Preserve the existing authenticated chat and photo attachment controls. Do not replace live messaging with a preview notice. |
| Accounts & Branches | Preserve Supabase role-based access and director oversight. Never add director credentials or bypass authorization in the client. |

## Existing native foundations to preserve

- Native Flutter application and Android release workflow (no WebView).
- Supabase authentication, role routing, marketplace and management workflows.
- Kenyan phone/PIN flows, secure local PIN storage and lockout protections.
- Tractor service bookings, owner/driver workspaces and shared land measurement.
- Local offline measurement and driver-update queues.
- Android release signing, package verification and SHA-256 checksum generation.

## Important source distinction

The AppDeploy React workspace includes demonstration products, demonstration tractor requests, and sample farm totals. Those are UI examples, not production records. Its backend currently provides account registration/login plus Farm AI question and receipt-reading routes. The native app has a separate Supabase account/data environment; accounts and records are not automatically shared between the two.

## Acceptance gates before publishing a combined APK

1. Port each missing Harvest/AI section into native Flutter widgets and connect only verified backend/data operations.
2. Confirm every role sees only its authorized actions; test director access without hard-coded credentials.
3. Test offline farm/harvest/expense/measurement capture in airplane mode, then reconnect and verify idempotent sync and no duplicates.
4. Test camera receipt capture, review-before-save, and Farm AI online-only behavior.
5. Run Flutter analysis and the repository release-invariant checks.
6. Build, verify package/version, verify the existing release signature, calculate SHA-256, and download the exact signed APK artifact.
7. Do not label the app complete until the acceptance tests pass on a real Android device.
