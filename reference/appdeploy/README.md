# AppDeploy reference snapshot for TAJIR AFRIQON One

This folder preserves the AppDeploy source used as the reference for the native Flutter port.

- AppDeploy project: `tajir-afriqon-one-n7w5tv`
- Live web app: https://tajir-afriqon-one-n7w5tv.v2.appdeploy.ai/
- Captured snapshot: 1797476978472
- Captured on: 2026-12-17

## Porting rules

1. The Android app must remain a native Flutter application. Do not add a WebView wrapper.
2. Keep existing native Supabase, account, marketplace, tractor, measurement, offline-record and security workflows unless a reviewed migration replaces them.
3. Treat AppDeploy sample marketplace listings, tractor requests, and farm dashboard totals as preview/demo data, not live records.
4. Port Farm AI, receipt reading, and the workspace design only after wiring them to verified native endpoints and testing.
5. Never ship secrets or hard-coded director credentials in the Android client.
6. APK release must pass the repository's build, package, signature and checksum checks.

The files here are reference source, not a claim that these web components have already been converted to native Flutter.
