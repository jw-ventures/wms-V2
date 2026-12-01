# JWL WMS v2 — Build plan (draft, awaiting answers)

## What exists
- **Old app** `C:\Dev\apps\wms\WMS`: .NET MAUI, MVVM. ~45 pages, 1 giant `WmsService.cs` (170 KB) calling Epicor REST
  (`Ice.BO.UD` tables, `Erp.Bo.InvTransferSvc`, `Ice.BO.AttachmentSvc`, ...), SQLite cycle-count cache, PDF + photo upload.
- **Design** `JWL-WMS-v2.figcraft`: 69 screens at 390x844 — auth/onboarding (01–16), worker core (17–28),
  modules M01–M21 + RFID find, comms C01–C05, supervisor H01–H06, Me P01–P05. Light theme only.
- **Briefs** in this folder: requirements.md, ux-brief.md, design-brief.md, ui-progress.md.

## Proposed structure (feature-first, BLoC)
```
lib/
  main.dart · app.dart            # MaterialApp.router, theme, BlocProviders for app-wide state
  core/
    api/epicor_client.dart        # dio, token, error -> plain-language mapping
    theme/tokens.dart             # colours, type, spacing from the design file
    l10n/                         # EN + HI (.arb)
    offline/queue.dart            # pending transactions, retry on reconnect
    scan/scan_input.dart          # hardware wedge / DataWedge / camera -> one Stream<String>
  widgets/                        # design-system components, one file each:
    button, scan_bar, bin_tiles, progress_segments, item_card, qty_stepper,
    banner, chip, bottom_nav, status_board, text_field, pin_pad, sheet
  features/<name>/
    bloc/   data/<name>_repo.dart   view/
    auth · onboarding · home · tasks · task_run (shared S20–S24 flow)
    picking · receiving · putaway · transfer · count · pack · gate · lookup
    comms · hub · me
```
One repo per feature talking to `EpicorClient`; no interface layers unless a second implementation appears.

**As built (2026-12-01):** event-based Blocs only (no Cubits). Each feature owns its logic:
`features/<name>/bloc/` (`<name>_bloc.dart` + `_event.dart` + `_state.dart` as `part`s), `data/` (Epicor repo), `view/` (screens).
Blocs: auth (Session, Login, Forgot, ChangePassword), enrol, onboarding, home (load + post), task_run. `core/` holds the
Epicor client, session store, offline queue and theme; `widgets/` holds the shared design-system widgets.

## Packages (proposed)
flutter_bloc, equatable, go_router, dio, flutter_secure_storage, mobile_scanner, intl/flutter_localizations,
and one local store for the offline queue (drift or hive — to decide).

## Phases (from requirements.md)
1. Auth + onboarding  2. Home + tasks  3. Modules  4. Comms + tracking

## Decisions (2026-12-01)
- Keep every screen as designed. Start with phase 1. Tasks, alerts and calls use mock data until a backend exists.
- Packages approved: flutter_bloc, go_router, dio, flutter_secure_storage, mobile_scanner.
  Also added: permission_handler (onboarding permission screens), pointycastle (Epicor password encryption, as JW-One).
- Login and plant lookup follow the Padeghar 3D Stock page: TokenResource.svc → UserFileSvc (companies) → PlantSvc (plants), `callsettings` header.
- Firebase (alerts) will reuse JW-One's project in phase 4.

## Phase 1 — built
Enrol (QR, or IT sign-in + company/plant picker) → confirm plant → login (checks company + plant in Epicor) →
onboarding (3 intro, 4 permissions, monitoring notice, profile) → set PIN → home placeholder.
Forgot password (mocked) → request sent. Change password (Epicor ChangePassword, encrypted). PIN unlock after 5 min idle. End shift.

## Phases 2–4 — screens built on mock data
All 69 design screens exist as Flutter screens. Data comes from `lib/core/mock.dart` (MockRepo) except login/plant
lookups and Switch plant (Epicor). Role (worker / supervisor / manager / gate) is a test toggle in Settings until
Epicor security groups are mapped. `test/screens_test.dart` builds every screen at 360 dp for all four roles.

Still to wire: Epicor transactions per module (old app's WmsService endpoints), offline queue persistence,
photo/video capture + AttachmentSvc, RFID/DataWedge SDKs, FCM alerts (JW-One project), Wi-Fi calls, backend for
tasks/positions/devices.

## Open items
- Setup QR format: placeholder JSON `{"server","company","plant","plantName","site"}`.
- Manual set-up uses IT's Epicor sign-in instead of an "IT PIN" (no PIN source exists).
- Temporary password: Epicor's ChangePassword needs a token; how IT marks temp passwords is unknown.
- Placeholders: password rules, shift names, zones, retention period, full policy text, idle-lock time.
- Fonts (Space Grotesk, JetBrains Mono, Noto Sans Devanagari) not bundled yet.
- Hindi strings: only the design's Hindi echoes are in; full l10n later.
