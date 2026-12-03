# Old WMS vs new app: gap report (3 Dec 2026)

How this was checked: every old page/view model and its Epicor calls (`docs/epicor-api-map.md`) against the v2 code,
plus a search of v2 for buttons that do nothing or only show a message, plus the phone log from today's run
(RMX3782, Android 15: no Dart exceptions, only vendor noise).

**Status key**
- **Real**: talks to Epicor (or works fully on the device).
- **Sample**: the screen works but shows built-in sample data; nothing reaches Epicor.
- **Fake action**: a button shows a success message but does nothing.
- **Dead**: a button does nothing at all.
- **Missing**: the old app has it; v2 has no screen or step for it.

## 1. Sign-in and device

| Feature | v1 | v2 status | Notes |
|---|---|---|---|
| Login with Epicor | ✓ | **Real** | TokenResource → UserFile → PlantSvc. Fixed 1 Dec (login loop). |
| Plant selection | Plant page after login | **Real** | Set at enrolment (QR or IT sign-in). Supervisors: Switch plant reads Epicor's plant list. |
| Roles | Menu BAQ per company | **Real** | From security groups via Epicor User Codes `WMSROLE`. Not yet tested on Pilot. |
| App version check | `CompanySvc` version | **Missing** | v1 blocks old app versions. |
| Change password | — | **Real, untested** | Epicor needs a valid sign-in; temporary-password case unverified. |
| Forgot password | — | **Sample** | No backend to send the request to IT. |
| PIN, lock, end shift, onboarding, consent | — | **Real (on device)** | Consent is stored on the phone only. |
| Setup QR | — | **Real, format assumed** | JSON `{server, company, plant}` until IT confirms. |

## 2. Picking and outbound

| Old page | v2 screen | v2 status | Gap |
|---|---|---|---|
| OrderPicking + Detail | M01 Pick list → task run | **Real, untested on Pilot** | Lists from `VSApp_PickingTasks/Details`, posts through the IssueReturn sequence via the offline queue. v1 checks before posting not yet ported: on-hand check (`VS_CheckWhsQtyAvail`), warehouse lookup for the scanned bin, shipping docks. |
| GroupPicking + Detail | M02 Group pick | **Sample** | Totes are UI only; v1 posts each line with `PerformMaterialMovement`. |
| PickedOrdersList | M03 Picked orders | **Sample** | v1 `PickedOrdersSvc/GetRows`. |
| SalesUnpick | M04 Unpick | **Sample + fake action** | v1 5-call unpick sequence. |
| ShipmentChecklist | M16 Shipment checklist | **Sample** | v1 also creates the shipment (`PrePickedOrders` → `ProcessPickedOrder`) and reads gate pass / PO. **Missing** in v2. |
| AssignedPack, PackEntry | M14 Pack entry | **Sample** | |
| PackDetail 1–3, AdditionalPackInfo | M15 Pack details | **Sample**, "Enter weight" **dead** | v1: ship lines, legal number, ship-head flags, unpick from pack, product → pallet. Legal number and pack additional info **missing**. |

## 3. Receiving and put-away

| Old page | v2 screen | v2 status | Gap |
|---|---|---|---|
| GRNEntry, AssignedASN | M05 Receiving | **Sample** | |
| ASNDetail, GRNLines | M06 ASN detail | **Sample** | ~21 v1 calls: receipt lines, UOM conversion, next lot, PCID, warehouse, legal number, quality reasons. Lot/PCID/UOM steps **missing** from the design flow. |
| AdditionalInfo | M08 (inside ASN photos and info) | **Sample** | v1 patches receipt header fields. |
| Photos, PhotoView | M07 / proof buttons | **Camera real, upload missing** | Photos are taken but not sent to `AttachmentSvc`. Viewing existing attachments is **missing**. |
| PutAway, PutAwayDetail | M09 Put away → task run | **Sample** | v1 `VSApp_PutawayTasks/Details` + bin transfer (`InvTransferSvc`). |

## 4. Inventory

| Old page | v2 screen | v2 status | Gap |
|---|---|---|---|
| LocationTransfer | M10 Move · Location | **Sample + fake action** | v1 `InvTransferSvc` 3-step commit. |
| PalletTransfer | M10 Move · Pallet | **Sample + fake action** | v1 product→pallet and pallet→pallet with 11 validation calls. Building/splitting pallets is **missing** from the v2 flow. |
| ExBondTransfer | M10 Move · Ex-bond | **Sample + fake action** | v1 BOE search, bonded pallets, UD21 update. BOE search **missing**. |
| CycleCounts / List / Header / Detail / Add | M11 Count list, RFID sweep, M12 Count by hand | **Sample** | RFID sweep is simulated (no reader SDK). v1 UD103/UD14/UD15 updates. |
| Auditor + Header + Detail | M13 Auditor | **Sample**, "Send back for recount" **fake action** | |
| PartInformation | M20 Part info | **Sample** | v1 `VSApp_PartInfo` by part/bin/pallet. |
| StockStatus + Details | M21 Stock status | **Sample** | v1 filters by customer, part, warehouse and batch; v2 only searches bin/part, so those filters are **missing**. |
| ProductInfo popups | S21 Scan result | **Sample** | Guesses by code pattern; v1 looks it up in Epicor. "Report" is a fake action. |

## 5. Gate

| Old page | v2 screen | v2 status | Gap |
|---|---|---|---|
| VehicleEntry, VehicleOption | M17 Gate queue, M18 Vehicle entry | **Sample** | v1 `VSApp_VehicleRej*` BAQs + UD16 posts. |
| VehicleRej, VehicleCancel | M19 Reject / cancel | **Sample + fake action** | Rejection reasons come from Epicor in v1. |

## 6. New in v2 (no old equivalent; needs a new backend)

Team, calls (voice/video), chat, notifications, broadcast, Shift Hub, live map, approvals, assign, devices, KPIs.
All **sample data**. Fake actions: broadcast send, approve/reject, assign, find device, send details to IT.
Dead: notifications "Mark all read", chat "Attach", broadcast "Hold to add a voice note".

## 7. Cross-cutting

| Item | Status |
|---|---|
| Hindi | **Missing**: only the design's Hindi sub-titles; the language switch changes nothing. |
| Design fonts | **Missing**: falls back to the system font. |
| Hardware scanner | Keyboard-wedge only; DataWedge intent mode **missing**. |
| RFID | Simulated; reader SDK **missing**. |
| Push alerts (Firebase) | **Missing** (planned with JW-One's Firebase project). |
| Offline queue | **Real** for picks only. |

## Count

- Old app: 45 pages, 135 Epicor calls.
- Real in v2: login/plant/roles/enrolment/switch plant and picking (list + post). About 12 of the 135 calls.
- Everything else in modules M02–M21 is sample data.
