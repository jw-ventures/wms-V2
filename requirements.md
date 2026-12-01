# JWL WMS v2 — Requirements

## Summary
JWL WMS v2 is a full rethink of JWL's warehouse mobile app. Floor staff, supervisors, auditors, gate staff and managers use it on Wi-Fi-only company Android devices to post warehouse work to Epicor: receiving, put-away, picking, transfers, counts, ex-bond and vehicle entry. The current app (.NET MAUI, `C:\Dev\apps\wms`) has a slow two-step login, a flat 13-tile menu, raw Epicor errors and no way to reach a supervisor. It also looks dull. v2 makes shifts start instantly and makes work scan-first and task-driven. It connects workers to help over Wi-Fi with calls, video and alerts, and gives supervisors live visibility of people and devices.

## Problem framing
### Problem statement
JWL warehouse staff and supervisors need a fast, scan-first way to see their work, post it to Epicor correctly, and get help the moment something goes wrong, because today's app makes them re-enter setup at every login, hunt through 13 equal tiles, decode raw Epicor errors and work alone with no link to a supervisor.

### Primary user snapshot
A picker or receiver on a shared, Wi-Fi-only company Android device (sometimes a rugged scanner), working a shift and often wearing gloves. Their English or Hindi literacy varies, and they're under time pressure.
- **Jobs:** pick, receive, put away and transfer stock without mistakes.
- **Frustrations and worries:** slow logins, not knowing what's next, cryptic errors, losing work when Wi-Fi drops, and being blamed for errors they couldn't see coming.

### Key scenarios
1. **Shift start.** A worker picks up any device, logs in once and unlocks with a PIN afterwards, then sees their assigned tasks. Outcome: working in under 10 seconds.
2. **Urgent pick.** A push alert announces an urgent DO. The worker scans the bin to prove location, then the items. Outcome: posted to Epicor in fewer taps.
3. **Damaged pallet at GRN.** The receiver takes photos or video and calls the supervisor by video in the app. The supervisor approves the short receipt. Outcome: the exception is resolved on the spot, with evidence attached.
4. **Wi-Fi dead spot.** The worker keeps scanning while transactions queue on the device. Outcome: they sync automatically, with clear status.
5. **Supervisor view.** The supervisor sees a live zone map of staff and devices, assigns the nearest worker, and broadcasts a shift notice.

### How might we
- …make starting a shift on a shared device feel instant but stay secure?
- …make "what do I do next" obvious without a menu of modules?
- …turn an Epicor rejection into a next step instead of a dead end?
- …connect a worker to help in one tap without a phone network?
- …make warehouse work feel energetic and rewarding rather than boring?

## Problem
- **Login is slow and confusing.** Every login asks for server URL, company, username and password, then plant and employee ID.
- **Tasks are hard to find.** A flat grid of 13 equal tiles gives no sense of what is assigned, urgent or next.
- **Errors are unclear.** Raw Epicor messages, no guidance and no escalation path.
- **Too many taps** for repetitive data entry.
- **The UI is boring.** It looks dated and has no feedback or energy.
- **Workers can't communicate.** No notifications, calls, video or broadcasts.
- **No visibility.** There is no view of where staff and devices are, or what devices are used for.

## Goals and success metrics
- Login in under 10 seconds after a device is enrolled. PIN unlock in under 3 seconds.
- 30% fewer taps per transaction than v1, measured on picking, GRN and put-away.
- Epicor error escalations resolved in under 5 minutes.
- Zero transactions lost to Wi-Fi drops (offline queue).
- Fewer wrong-location postings, because a bin or dock scan is required.

## Users
### Primary user
Floor staff: pickers, receivers and put-away operators.

### Secondary users
- **Supervisors:** assign tasks, approve exceptions, take calls, broadcast, watch the live map and progress.
- **Auditors:** cycle counts and audits.
- **Gate/security:** vehicle entry, reject and cancel.
- **Managers:** KPIs and stock status, mostly read-only.
- **IT/admin:** enrol devices with a QR code; handle password reset requests.

### Roles and permissions
The home screen and modules are filtered by role. Only supervisors and managers see the live map, device monitoring and approvals. Only IT/admin can enrol devices and change plant configuration. A supervisor can switch plant from their profile.

### Context of use
Mixed fleet: rugged Android scanners with hardware triggers, company phones that scan with the camera, and some tablets for supervisors. Devices are shared across shifts, have no SIM and run on Wi-Fi only. Conditions include gloves, noise, poor light, night shifts, Wi-Fi dead spots and time pressure.

## Core jobs (ranked)
1. Picking (order and group picking, sales unpick)
2. GRN and receiving (ASN, GRN lines, photos and evidence)
3. Put-away
4. Transfers (location, pallet, ex-bond)
5. Cycle count and audit
6. Vehicle entry at the gate (entry, reject, cancel, shipment checklist)
7. Lookups (part information, stock status)
8. DO entry and packing (pack entry and details)

## Scope
### Must have
- Device enrolment by admin QR code (URL, company, plant).
- Login with Epicor credentials once per shift, PIN unlock after idle, automatic logout at shift end.
- Forgot password: the user enters their username or employee ID, a reset request goes to IT/ERP support, and a temporary password comes back from them.
- Onboarding: intro slides, permissions walkthrough (location, Bluetooth, camera, microphone, notifications) explaining why each is needed, and a monitoring/privacy notice the user must accept. Then profile setup (photo, shift, language, zone) and a guided first task for the user's role.
- A task-driven home: what is assigned, urgent and next, filtered by role.
- All v1 modules and their sub-flows, redesigned scan-first.
- Input from hardware scanners (keyboard wedge or DataWedge intent) and from the camera.
- **RFID reading** on handhelds that have a reader (only some do):
  - **Tagged:** bins and locations, pallets and LPNs, items and cartons.
  - **Single read:** a tag read is accepted wherever a barcode scan is.
  - **Bulk read:** cycle count (sweep a bin) and GRN receiving (read a pallet or carton set against the ASN).
  - **Find item:** a proximity locator that says "getting warmer".
  - The UI shows only the input methods the device actually has: RFID, barcode trigger, camera.
- Bin or dock scan to verify location before posting put-away, pick or count.
- Epicor errors translated into plain English or Hindi with what to do next, plus one-tap "Call supervisor" with the transaction attached.
- Offline queue with clear sync status.
- Push task alerts and supervisor broadcasts.
- Voice and video calls between devices over Wi-Fi (VoIP/WebRTC).
- Photo and video evidence attached to transactions (Epicor `AttachmentSvc`).
- English and Hindi.
- Light and dark modes.

### Should have
- Live staff and device map by Wi-Fi zone or access point (supervisors).
- Device health: battery, Wi-Fi strength, last seen.
- Geofence: the app only works on premises.
- Shift progress and streak feedback (bold, energetic tone).

### Won't have (this version)
- App and browser usage monitoring inside the WMS app. This belongs to the MDM (Intune, Knox or similar); WMS may only show its results.
- Bin-level indoor positioning. Scanning the bin is the proof of location; BLE beacons are a possible later phase.
- Calls over a phone network or SMS.
- Writing or encoding RFID tags (read-only for now).
- Regional languages beyond Hindi.
- Leaderboards and full gamification.

## Content and data
- **Source of truth:** Epicor ERP (erp-application.jwllogic.com), company JWL. v1 uses `Ice.BO.UD` tables, `Erp.Bo.InvTransferSvc`, `Ice.BO.AttachmentSvc`, `Ice.BO.XFileRefSvc` and `Ice.BO.SysMonitorTasksSvc`.
- **New data (needs a backend beyond Epicor):** tasks and assignments, notifications, call signalling, device position, health and heartbeat, consent records, reset requests.
- **Sensitive:** employee location and activity (personal data under India's DPDP Act), credentials (never stored in plain text), photos.

## Platform and integrations
- Android, Flutter (v2), reusing the Epicor `TokenResource.svc` login pattern from the JW-One app.
- Wi-Fi only, with an offline queue and sync.
- Integrations: Epicor REST, MDM, push notifications, VoIP/WebRTC signalling, Wi-Fi zone mapping.

## Constraints
- Design the whole app now, then build in phases: (1) auth and onboarding, (2) home and tasks, (3) modules, (4) comms and tracking.
- No SIM on devices.
- Must work on rugged scanners as well as phones, with big tap targets that work with gloves.
- Legal: a monitoring and privacy notice that employees accept, recorded per user.

## Brand and tone
- **Personality:** bold, energetic, confident, fast, rewarding.
- **Must never feel:** boring, dated, cluttered, punishing.
- **References:** liked — none given yet. Disliked — the v1 app (pale blue blobs, flat tile grid).
- **Competitors:** not discussed.
- **Palette:** open to a completely new palette; it doesn't have to keep the current blue.

## Lifecycle
1. IT enrols the device by QR code.
2. First login: intro slides, permissions, monitoring notice, profile, guided first task.
3. Each shift: Epicor login once, then PIN unlock after idle, then automatic logout at shift end.
4. Returning use: lands on the task home.
5. Forgot password: a reset request goes to IT, and the user gets a temporary password back.
6. Notifications: task alerts, broadcasts, incoming calls, sync status.

## Edge cases and states
- Wi-Fi drop mid-task: the transaction is queued, and pending and synced status are shown.
- Epicor rejection: plain-language fix plus escalation.
- Empty states: no tasks assigned, no search results.
- Shared device: the previous user's session is cleared.
- Wrong bin scanned, or the device is outside the geofence.
- Permission denied: explain which feature is degraded.
- Call unanswered: fall back to a message or the next supervisor.
- Device lost or idle: flag it on the supervisor map.

## Assumptions (signed off)
1. Success metrics as listed above.
2. Core job ranking as listed above.
3. Input works from both hardware scanners and the camera.
4. Flutter for v2, reusing the JW-One Epicor login pattern.
5. Calls and video over Wi-Fi VoIP/WebRTC in the app.
6. A DPDP monitoring notice is accepted at onboarding and recorded per user.

## Open questions
- Which MDM product, if any, is in use or planned?
- Which backend hosts tasks, notifications, calls and positions (new service, or Epicor functions)?
- Are Wi-Fi access points mapped to warehouse zones?
- Device models in the fleet (scanner SDKs, DataWedge support)?

## Decision log
| Decision | Options considered | Chosen | Why |
|---|---|---|---|
| Users and devices | Rugged / phones / mixed | Mixed fleet | Real fleet |
| Redesign depth | Visual / flows / full rethink | Full rethink | Pain covers flow, comms and visibility |
| Forgot password | Request reset / Epicor self-service / SSO | Request reset to IT | Epicor owns passwords |
| Device setup | Admin QR / user each time / MDM push | Admin QR enrolment | Removes the slowest login step |
| Monitoring | MDM + WMS / WMS only / later | MDM + WMS | The only compliant way to see app and browser use |
| Location precision | Zone + bin scan / zone / beacons | Zone + bin scan | Accurate today without new hardware |
| Offline | Queue / block / read-only | Queue and sync | No lost work |
| Personality | Bold / calm / playful / dark | Bold and energetic | Fixes "boring" |
| Palette | Evolve blue / new / brand guide | Open to new | No attachment to v1 look |
| Language | EN / EN+HI / EN+regional | English + Hindi | Floor staff coverage |
| Sessions | Shift + PIN / biometric / full each time | Shift login + PIN | Fast and secure when devices are shared |
| Errors | Plain + escalate / plain / raw | Plain fix + escalate | Unblocks workers fast |
| Multi-site | One / several | Usually one; supervisors can switch | Matches QR enrolment |
| Delivery | Phased / deadline / design only | Design now, build in phases | Auth first, comms last |
| RFID (added in Phase 3) | Bins / pallets / items / vehicles; write or not; bulk-read uses | Read bins, pallets and items; no writing; bulk read for count and GRN; find-item locator; only some devices have readers | Handhelds have RFID readers and writers; writing is deferred |
