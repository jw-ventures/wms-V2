# JWL WMS v2 — Design brief (handoff to the UI phase)

This brief is self-contained. Detail lives in `requirements.md` and `ux-brief.md`.

## Product
JWL WMS v2 is an Android app (Flutter) that JWL warehouse staff use to post warehouse work to Epicor ERP: picking, receiving (ASN/GRN), put-away, transfers (location, pallet, ex-bond), cycle counts and audits, gate vehicle entry, DO entry and packing, and stock lookups. It replaces a dated .NET MAUI app that had a two-step login, a flat 13-tile menu, raw Epicor errors and no communication. v2 hands workers their next job, lets them scan anything for ad-hoc work, translates errors into next steps, and connects them to a supervisor by voice or video over Wi-Fi.

**Problem statement:** JWL warehouse staff and supervisors need a fast, scan-first way to see their work, post it to Epicor correctly, and get help the moment something goes wrong, because today's app makes them re-enter setup at every login, hunt through 13 equal tiles, decode raw Epicor errors and work alone.

## Primary user and context of use
A picker or receiver on a **shared, Wi-Fi-only (no SIM) company Android device**: a rugged scanner with a hardware trigger, or a phone that scans with its camera. They often wear gloves and work in noise, poor light and night shifts, under time pressure. Their English or Hindi literacy varies.
**Secondary users:** supervisors (sometimes on tablets), auditors, gate/security, managers (read-only).

## Concept and mental model
**Hybrid "Next Up + Scan Anything + Shift Hub".**
- **Workers:** the home screen is a single Next Up card plus the assigned queue. A central Scan button handles ad-hoc work.
- **Supervisors and managers:** the home screen is the Shift Hub: approvals, live zone map, team, broadcasts, KPIs.
- **Mental model:** "The app hands me my next job. When something isn't in my queue, I scan it. When I'm stuck, help is one tap away."

## Core flows (condensed)
- **Enrolment (IT):** scan the setup QR (URL, company, plant), confirm, enrol. Done once per device.
- **Login:** username and password, with the plant shown as a read-only chip. First login per user goes to onboarding. Then set a PIN and land on Home. After idle: PIN unlock. "Switch user" leads back to Login. Shift end shows a summary and logs out.
- **Forgot password:** enter your username or employee ID, send the request to IT, see a confirmation with the request ID. Then log in with the temporary password and change it.
- **Onboarding:** 3 intro slides → 4 permissions, each with its reason (camera, location and nearby devices, microphone, notifications) → monitoring notice (must accept; DPDP) → profile (language, shift, zone, photo) → PIN → guided first task.
- **Core task pattern (every module):**
  1. Open a task.
  2. "Scan bin X". A wrong bin warns.
  3. Scan the item; the quantity defaults to expected and can be adjusted.
  4. Repeat for each line, with progress (n/N).
  5. Review the differences.
  6. Post. Offline, it queues.
  7. Success, then the next task.
  - **Anytime:** skip, split, or report an exception (photo/video).
  - **On an Epicor rejection:** an error sheet with the plain-language fix and one-tap "Call supervisor" with context.
- **Get help:** call a supervisor (voice, can switch to video, over Wi-Fi) with the task attached. No answer leads to the next supervisor, or a message with a photo.
- **Supervisor:** Hub → approve exceptions · live zone map (call or assign) · assign to the nearest worker · broadcast · device health.

## Navigation
Five bottom tabs that change by role. **Scan is always the raised centre button.**
| Role | Tabs |
|---|---|
| Worker / auditor | Home (Next Up) · Tasks · **Scan** · Team · Me |
| Supervisor | Hub · Tasks · **Scan** · Team · Me |
| Manager | Hub (KPIs) · Stock · **Scan** · Team · Me |
| Gate | Gate (vehicle queue) · History · **Scan** · Team · Me |

**Global elements:** connection and sync chip (online / offline / N pending), incoming call overlay, notification banner, help button on task screens.

## Screen inventory (journey order)
Format: **Screen** — primary action — content priority — Key or Supporting.

**Auth and setup**
- **S01 Splash** — automatic — logo, status — Supporting
- **S02 Device enrolment** — Scan setup QR — instruction, viewfinder, help — Key
- **S03 Enrolment confirm** — Enrol device — company, plant, site, server — Supporting
- **S04 Login** — Log in — plant chip, username, password, connection status; Forgot password; EN/HI toggle — Key
- **S05 Forgot password** — Send request — what happens next, username/employee ID, note — Supporting
- **S06 Request sent** — Back to login — request ID, next steps — Supporting
- **S07 Change password** — Save — rules, new, confirm — Supporting
- **S08 Set PIN** — Confirm — keypad — Supporting
- **S09 Lock / PIN unlock** — Enter PIN — user and photo, keypad, pending sync, Switch user — Key
- **S10 End shift** — End shift — shift summary, unsynced warning — Supporting

**Onboarding**
- **S11 Intro slides ×3** — Next — Next Up · Scan anything · Help in one tap — Supporting
- **S12 Permission ×4** — Allow — reason, what breaks without it — Supporting
- **S13 Monitoring notice** — Accept — what's tracked, why, who sees it, retention — Key
- **S14 Profile setup** — Continue — language, shift, zone, photo — Supporting
- **S15 Guided first task** — Start — coach marks — Supporting

**Worker core**
- **S16 Home · Next Up** — Start — Next Up card (type, ID, zone, priority, lines), shift progress, next 3, broadcast banner — Key
- **S17 Tasks queue** — Open task — rows by priority, filters, Start new work — Key
- **S18 Start new work** — Choose module — grouped Inbound / Outbound / Inventory / Gate / Lookups — Supporting
- **S19 Scan + result** — top suggested action — entity card, action list — Key
- **S20 Task execution (HERO)** — Confirm step (a scan usually advances it) — step prompt, expected item and quantity, quantity stepper, progress, header, help — Key
- **S21 Review and post** — Post — summary, differences, evidence — Key
- **S22 Success** — Next task — result, Epicor ref, progress, next preview — Supporting
- **S23 Error sheet** — Fix / Retry — plain cause, what to do, Call supervisor, code collapsed — Key
- **S24 Exception report** — Submit — reason chips, photo/video, note, quantity — Key

**Modules (all use S20 → S21 → S22)**
- **M01 Pick list** (Key) · **M02 Group pick** (Key) · **M03 Picked orders** · **M04 Sales unpick**
- **M05 Assigned ASNs** (Key) · **M06 ASN detail / GRN lines** (Key) · **M07 Photos** · **M08 Additional info**
- **M09 Put-away tasks** (Key) · **M10 Transfer**: location / pallet / ex-bond (Key)
- **M11 Count list** (Key) · **M12 Count header / add item** · **M13 Auditor** (Key)
- **M14 DO / pack entry** (Key) · **M15 Pack details** · **M16 Shipment checklist** (Key)
- **M17 Gate vehicle queue** (Key) · **M18 Vehicle entry** (Key) · **M19 Reject / cancel**
- **M20 Part information** · **M21 Stock status**

**Comms:** **C01 Team** · **C02 Call / incoming overlay** (Key) · **C03 Thread** · **C04 Notifications and broadcasts** · **C05 Compose broadcast**
**Supervisor and manager:** **H01 Shift Hub** (Key) · **H02 Live zone map** (Key) · **H03 Approvals** (Key) · **H04 Assign** · **H05 Devices** · **H06 Manager KPIs**
**Me:** **P01 Profile** · **P02 Sync queue** (Key) · **P03 Settings** · **P04 Switch plant** · **P05 Device and about**

## Hero screen: design first
**S20 · Task execution.** Every core job runs through it, hundreds of times a shift.
- **Must make obvious:** the one thing to scan next, how far through the task you are, and the help button.
- **States to design:**
  - Waiting for scan (trigger and camera variants)
  - Correct scan
  - Wrong scan
  - Quantity difference
  - Offline / queued
  - First-time hint
- Login (S04) and onboarding (S11–S15) follow next, in the same language.

## UX principles
1. **The scan is the keyboard.** Scan first; typing is the fallback.
2. **One thing to do, one big button.** One primary action per screen, within thumb reach at the bottom.
3. **Never a dead end.** Every error has a next step and one-tap help.
4. **Work is never lost.** Offline queue; sync state always visible.
5. **Feel the progress.** Instant sound, haptic and visual feedback; shift progress always moves forward.

**Voice:** short, imperative, the most important word first, never blaming. Hindi and English are equals.
- "Scan bin B-04-02"
- "Only 6 here. Pick 6, or try B-04-03?"
- "Saved. Will sync when Wi-Fi is back."

## Brand and tone
- **Personality:** bold, energetic, confident, fast, rewarding.
- **Must never feel:** boring, dated, cluttered, punishing.
- **References:** liked — none given. Disliked — the v1 app (pale blue blobs, flat equal tiles, tiny low-contrast text buttons).
- **Competitors:** none named.
- **Brand constraints:** none. The company name is **JWL**. Open to a completely new palette, with no need to keep v1 blue. Must support light and dark mode.

## Platform, sizes, accessibility
- **Platform:** Android only, Flutter, portrait first.
- **Device sizes:**
  - Rugged scanners and phones: 360–412 dp wide, including small 4–5" screens.
  - Supervisor tablets: 600–840 dp, used by the Hub and map.
- **Gloves:** minimum touch target **56 dp**; primary actions full-width at the bottom.
- **Readability in harsh light:** body text at least 16 sp. Key prompts and quantities large (at least 28 sp). WCAG AA contrast minimum, AAA for scan prompts and quantities.
- **Status signals:** never by colour alone; pair colour with an icon and text. Correct and wrong scans also use distinct sound and haptic.
- Supports system text scaling up to 200% and the TalkBack screen reader.
- **Languages:** English and Hindi (Devanagari), so layouts must tolerate longer strings.
- **Hardware scan trigger:** the hardware trigger works on every scan step; a camera button appears on devices without a scanner.
- **RFID (some devices):**
  - A tag read counts as a scan everywhere.
  - The screen shows which inputs the device has: RFID, barcode, camera.
  - Multiple tags in range: ask the user to move closer or choose a tag.
  - **Bulk read:** cycle count and GRN, with a live tag counter against expected.
  - **Find item:** a proximity locator.
  - No tag writing in this version.

## Must-haves vs. won't-haves (don't invent features)
**Must:**
- QR enrolment
- Login, forgot password (request to IT), change password, PIN and shift sessions
- Onboarding (slides, permissions, monitoring notice, profile, guided task)
- Next Up home and task queue
- Global scan with entity actions
- Shared task pattern for all v1 modules
- Bin-scan location verification
- Plain-language errors and escalation
- Offline queue and sync
- Push alerts and broadcasts
- Wi-Fi voice and video calls
- Photo and video evidence
- English and Hindi; light and dark mode

**Should:** live zone map, device health, geofence states, shift progress and streaks.

**Won't (this version):**
- App and browser usage monitoring UI (that belongs to the MDM)
- Bin-level indoor positioning or beacons
- Calls over a phone network or SMS
- Regional languages beyond Hindi
- Leaderboards and badges
