# JWL WMS v2 — UX brief

Phase 2 output. Source: `requirements.md`. Status: **approved**. Hero screen for Phase 3: S20 Task execution (confirmed by the user).

## Problem (confirmed)
JWL warehouse staff and supervisors need a fast, scan-first way to see their work, post it to Epicor correctly, and get help the moment something goes wrong. The primary user is a gloved picker or receiver on a shared, Wi-Fi-only Android device, under time pressure.

## Chosen concept: hybrid "Next Up + Scan Anything + Shift Hub"
- **Workers:** the home screen is a **Next Up** card (the single most important task), with their assigned queue below. A persistent **Scan** button opens any barcode for ad-hoc work and lookups.
- **Supervisors and managers:** the home screen is the **Shift Hub**: live zone map, team, approvals, broadcasts and KPIs. They can still pick and scan like workers.
- **Mental model:** "The app hands me my next job. When something isn't in my queue, I scan it. When I'm stuck, help is one tap away."

### Rejected concepts
| Concept | Why it lost |
|---|---|
| A · Next Up alone | No home for ad-hoc work (transfers, walk-up GRN, lookups); nothing for supervisors. |
| B · Scan Anything alone | Assigned and urgent work isn't visible until you scan it; weak on camera-only phones. |
| C · Shift Hub alone | More taps to reach work, and it risks becoming the v1 tile grid again; overloaded for gloved workers. |

## 1. User journey map
| Stage | User goal | Actions | Thoughts / feelings | Pain points | Opportunities |
|---|---|---|---|---|---|
| Device enrolled (IT) | Get the device ready for the site | Scan the setup QR, confirm plant | "Hope this is quick" | v1 makes every user type the URL and company | One scan, and the settings are locked |
| First login | Get in and start | Log in, read slides, grant permissions, accept the notice, set up profile, set a PIN | Unsure: "Why does it need my location?" | Permission walls; tracking feels creepy | Explain the reason for each permission; honest notice in plain Hindi or English |
| First task | Not mess up in front of the supervisor | Guided first task with coach marks | Nervous | Fear of breaking something in Epicor | Practice-style guidance on a real task, with undo before posting |
| Routine shift (day 10) | Clear the queue fast | PIN unlock, Next Up, scan, post, repeat | In flow, wants speed | Taps, waiting on Epicor | Scan-first, optimistic posting with offline queue, satisfying feedback |
| Exception | Get unblocked | Error sheet, photo or video, call the supervisor | Stressed: "Is it my fault?" | Cryptic errors, no one to ask | Plain-language fix, one-tap call with context attached |
| Habitual (day 100) | Hit shift targets with no friction | Same, plus personal streaks and progress | Proud or bored | Monotony | Shift progress, streaks, quick recognition from the supervisor |
| Supervisor, daily | Keep the floor moving | Hub, map, assign, approve, broadcast, answer calls | Juggling | No visibility in v1 | Live zone map, approvals queue, nearest-worker assignment |

## 2. User flows

### F1 · Device enrolment (IT/admin)
1. A fresh install opens on the Splash screen, which detects that the device isn't enrolled and opens Enrolment.
2. Scan the setup QR (URL, company, plant, site code).
3. Confirm the details, then Enrol. The device registers with the backend for heartbeat and push.
4. Go to Login.
- **Alternative:** manual entry behind an admin PIN.
- **Failure:** invalid or expired QR, unreachable server, or no Wi-Fi. Show a plain error and a Retry button. The device stays unenrolled.

### F2 · Login, PIN and shift
```mermaid
flowchart TD
  A[Splash] -->|enrolled, no session| B[Login]
  A -->|session alive, locked| P[PIN unlock]
  B -->|ok, first time on app| O[Onboarding]
  B -->|ok, no PIN this shift| S[Set PIN]
  B -->|ok| H[Home]
  B -->|wrong creds| B
  B -->|Forgot password| F[Reset request]
  O --> S --> H
  P -->|ok| H
  P -->|3 fails / Switch user| B
  H -->|idle timeout| P
  H -->|shift end| X[End shift summary] --> B
```
- **Login:** username and password. Plant comes from enrolment and shows as a read-only chip. The employee ID comes from Epicor, so it isn't typed.
- **Failures:** wrong credentials show an inline error and, after 5 attempts, a "Forgot password?" nudge. An Epicor password expiry or temporary password leads to Change password. If the server is unreachable, show offline guidance (a login needs the network; PIN unlock works offline within the shift).
- **Shared device:** "Switch user" on the lock screen ends the previous session and clears its data, but keeps transactions that haven't synced yet, tagged to their owner.

### F3 · Forgot password
1. From Login, tap "Forgot password?".
2. Enter your username or employee ID.
3. Add an optional note, such as "locked out, night shift".
4. Send request. It goes to the IT/ERP support queue.
5. A sent screen shows the request ID and what happens next: "IT will give you a temporary password."
6. Later, log in with the temporary password, set a new password, then set a PIN.
- **Failure:** unknown user returns a generic "If this user exists, IT has been notified" (no user enumeration). Offline, the request is queued and sent when Wi-Fi is back.

### F4 · Onboarding (first login per user)
1. Intro slides (3): your next task comes to you · scan anything · help is one tap away. A Skip button is always visible.
2. Permissions, one screen each with the reason: Camera (scanning, evidence) · Location and nearby devices (verify the zone) · Microphone (calls) · Notifications (tasks and calls). "Not now" is allowed, and the feature it affects is marked.
3. Monitoring and privacy notice: what is tracked and why (in-app activity, Wi-Fi zone, device health; the MDM covers app and browser usage). Must be accepted to continue. The acceptance is recorded.
4. Profile: photo (optional), language (English or Hindi), shift, home zone.
5. Set a 4-digit PIN.
6. Home with a guided first task: coach marks on the Next Up card, scan button and help button.

### F5 · Core task pattern (used by every module)
1. Open a task from Next Up, the queue or a scan result.
2. **Location step:** "Scan bin B-04-02". A matching scan moves on; a wrong bin shows a warning with Rescan or Report.
3. **Item step:** scan the part, lot or pallet. The quantity defaults to expected; adjust it with +/- or the keypad.
4. Repeat for each line, with progress shown (3/8).
5. **Review:** a summary with any differences highlighted.
6. **Confirm**, then post to Epicor, or queue it if offline.
7. **Success:** feedback and the next task.
- **Alternatives:** skip a line (with a reason); split a quantity; report an exception (photo or video plus reason) at any step.
- **Failure:** Epicor rejects it. The error sheet shows the plain-language cause, what to do, Retry, and "Call supervisor" with the transaction attached. A network drop queues it and shows a pending badge.

### F6 · Picking (order, group, unpick) — core job 1
Next Up (urgent DO) → pick list (lines sorted by walking route) → F5 for each line → review → post → picked orders.
- **Group picking:** several orders in one walk. Each line shows which tote or order it belongs to.
- **Sales unpick:** reached from a picked order; it reverses the pick with a reason.
- **Failure:** stock short at the bin. Choose "Short pick", "Try alternative bin" (suggested) or "Call supervisor".

### F7 · Receiving (ASN → GRN, photos) — core job 2
Assigned ASNs → ASN detail (supplier, vehicle, lines) → GRN lines through F5 (no location step; the dock scan is the location) → photos and evidence → additional info → post.
- **Failure:** over- or under-receipt, or damage. Record the exception with photo or video, then request supervisor approval or start a call.

### F8 · Put-away — core job 3
Put-away tasks (or scan a pallet) → suggested bin → F5 → post. If the suggested bin is full, choose "Choose other bin" (scan) with a reason.

### F9 · Transfers (location, pallet, ex-bond) — core job 4
Usually ad-hoc: Scan → resolve the entity → "Transfer" → choose the type → scan From (pre-filled from the scan) → scan To → quantity → post. Ex-bond adds customs fields (bond and document numbers).

### F10 · Cycle count and audit — core job 5
Assigned counts → count header → F5 per bin (blind count: the expected quantity is hidden) → "Add item not on list" → review the differences → submit. The auditor flow is the same pattern against a count to verify.

### F11 · Gate vehicle entry — core job 6
Gate home (vehicle queue) → new entry (vehicle no., driver, seal, photos) → shipment checklist → Accept / Reject (reason + photo) / Cancel.

### F12 · Lookups — core job 7
Scan, or search a part or bin → part info or stock status detail (quantity by bin, lot, status) → actions such as Transfer or Print label.

### F13 · DO entry and packing — core job 8
DO entry → pack entry → pack details (cartons, weights) → additional pack info → shipment checklist → post.

### F14 · Get help (comms)
From any error or exception, or the Team tab: Call supervisor → voice call over Wi-Fi, which can switch to video. Context (task, line, photo) is attached automatically.
- **Failure:** no answer within 20 seconds offers "Try next supervisor" or "Send message with photo".

### F15 · Supervisor
Shift Hub → approvals (approve or reject with a note) · live map (tap a zone to see workers, then call or assign) · assign task (nearest available worker suggested) · broadcast (zone or shift, text or voice note) · device list (battery, Wi-Fi, last seen, flags).

## 3. Information architecture

**Bottom navigation (role-based; Scan is always in the centre):**
| Role | Tab 1 | Tab 2 | Centre | Tab 4 | Tab 5 |
|---|---|---|---|---|---|
| Worker / auditor | Home (Next Up) | Tasks | **Scan** | Team | Me |
| Supervisor | Hub | Tasks | **Scan** | Team | Me |
| Manager | Hub (KPIs) | Stock | **Scan** | Team | Me |
| Gate | Gate (vehicle queue) | History | **Scan** | Team | Me |

**Global (on every screen):** Scan · connection and sync chip (online / offline / N pending) · incoming call overlay · notification banner · help button in task screens.

**Contextual:** task step actions (skip, split, report), Start new work (under Tasks, grouped Inbound / Outbound / Inventory / Gate / Lookups), and supervisor actions on map items.

```
Splash
├── Enrolment (admin)
├── Login ─ Forgot password ─ Change password
├── Onboarding (slides → permissions → notice → profile → PIN)
├── Lock / PIN unlock
└── App (bottom nav)
    ├── Home / Hub / Gate
    │   └── Next Up → Task execution (F5)
    ├── Tasks
    │   ├── Queue (filters)
    │   ├── Start new work → module start screens
    │   └── Module lists (ASNs, picks, counts, packs …) → details → Task execution
    ├── Scan → result → actions → Task execution / Lookup
    ├── Team → contacts · calls · threads · broadcasts · notifications
    └── Me → profile · sync queue · settings · switch plant (supervisor) · end shift
```

## 4. Screen inventory
Key = a core job happens here or a big decision is made. Supporting = everything else.

### Auth and setup
| # | Screen | Purpose | Primary action | Secondary | Content (priority order) | States | Obvious at a glance | Type |
|---|---|---|---|---|---|---|---|---|
| S01 | Splash | Route to the right start | — (automatic) | — | Logo, status line | Loading; not enrolled → S02; no Wi-Fi | That it's starting | Supporting |
| S02 | Device enrolment | Bind the device to a site | Scan setup QR | Manual setup (admin PIN) | Instruction, camera viewfinder, help text | Scanning, invalid QR, server unreachable, success | "This device isn't set up. Ask IT." | Key |
| S03 | Enrolment confirm | Check site settings | Enrol device | Rescan | Company, plant, site, server | Registering, error | Which plant this device belongs to | Supporting |
| S04 | Login | Start a shift | Log in | Forgot password, language toggle | Plant chip, username, password (show/hide), connection status | Empty, validating, wrong credentials, locked, offline, expired password | Which plant; that you're online | Key |
| S05 | Forgot password | Request a reset from IT | Send request | Back to login | What happens next, username/employee ID field, optional note | Sending, queued offline, error | "IT will send you a temporary password" | Supporting |
| S06 | Request sent | Confirm the request | Back to login | — | Request ID, next steps, expected wait | — | That the request went through | Supporting |
| S07 | Change password | Replace a temporary or expired password | Save password | — | Rules, new password, confirm | Rule failures, success | The password rules | Supporting |
| S08 | Set PIN | Fast unlock this shift | Confirm PIN | — | Keypad, 4 dots | Mismatch, success | It's only for unlocking this shift | Supporting |
| S09 | Lock / PIN unlock | Resume quickly | Enter PIN | Switch user | User name and photo, keypad, pending sync count | Wrong PIN (3 tries → S04), offline | Whose session is locked | Key |
| S10 | End shift | Close the shift cleanly | End shift and log out | Stay logged in | Shift summary (tasks, lines, accuracy), unsynced warning | Unsynced items block or warn | That nothing is left unsynced | Supporting |

### Onboarding (first login per user)
| # | Screen | Purpose | Primary action | Secondary | Content | States | Obvious | Type |
|---|---|---|---|---|---|---|---|---|
| S11 | Intro slides (×3) | Explain the new model | Next / Get started | Skip | Next Up · Scan anything · Help in one tap | — | What's new, in 3 ideas | Supporting |
| S12 | Permission step (×4) | Get the permissions features need | Allow | Not now | Why it's needed, what breaks without it | Denied → feature marked degraded; permanently denied → link to Settings | The reason, in one line | Supporting |
| S13 | Monitoring notice | Informed acceptance (DPDP) | I understand and accept | Read full policy | What's tracked, why, who sees it, retention | Must accept to continue; acceptance recorded | Plain list of what's tracked | Key |
| S14 | Profile setup | Personalise | Continue | Skip photo | Photo, language, shift, home zone | — | Language choice | Supporting |
| S15 | Guided first task | Learn on a real task | Start task | Skip tour | Coach marks on Next Up, Scan and Help | — | Where to tap first | Supporting |

### Worker core
| # | Screen | Purpose | Primary action | Secondary | Content | States | Obvious | Type |
|---|---|---|---|---|---|---|---|---|
| S16 | Home · Next Up | Show the next job | Start (Next Up card) | Scan, see queue | Next Up card (type, ID, zone, priority, line count), shift progress, up-next list (3), broadcast banner | No tasks ("You're clear — scan to start ad-hoc work"), loading, offline (cached queue), first-time coach marks | What to do now and how urgent it is | Key |
| S17 | Tasks queue | See and choose work | Open task | Filter (type, urgent, zone), Start new work | Task rows (type, ID, zone, lines, due/priority) | Empty, loading, offline | What's urgent | Key |
| S18 | Start new work | Ad-hoc module entry | Choose module | — | Inbound (GRN, put-away) · Outbound (pick, group pick, DO/pack, unpick) · Inventory (transfers, count) · Gate · Lookups | Filtered by role | Grouped by job, not 13 equal tiles | Supporting |
| S19 | Scan + result | Resolve any barcode | Top suggested action | Other actions, rescan | Viewfinder or "Press trigger", then the entity card (type, ID, quantity, location) and an action list | Unknown barcode, ambiguous (choose type), offline (cached lookup) | What was scanned and what you can do | Key |
| S20 | **Task execution** | Do the work, step by step | Confirm step (the scan usually advances it automatically) | Skip line, split, report exception, help | Step prompt ("Scan bin B-04-02"), expected item and quantity, quantity stepper, line progress (3/8), task header | Waiting for scan, correct, wrong scan, quantity difference, offline, first-time hints | The one thing to scan next | **Key (hero)** |
| S21 | Review and post | Check before committing | Post to Epicor | Edit line | Summary, highlighted differences, evidence count | Posting, queued offline | The differences you're about to commit | Key |
| S22 | Success | Close the loop and keep momentum | Next task | Done | Result, Epicor reference, shift progress tick, next task preview | Queued variant ("Saved, will sync") | That it's done (or safely queued) | Supporting |
| S23 | Error sheet | Turn a rejection into a next step | Fix it (contextual) / Retry | Call supervisor, details | Plain cause, what to do, Epicor code (collapsed) | — | What to do next | Key |
| S24 | Exception report | Record a problem with evidence | Submit | Call supervisor | Reason chips, photo/video capture, note, quantity affected | Uploading, queued | That evidence is attached | Key |

### Modules (each uses S17/S18 → list → detail → S20 → S21 → S22)
| # | Screen | Purpose | Primary action | Content priority | Type |
|---|---|---|---|---|---|
| M01 | Pick list (order) | Lines for one DO, sorted by route | Start picking | Order, customer, due, lines by route | Key |
| M02 | Group pick | Several orders in one walk | Start group pick | Orders, totes, combined lines | Key |
| M03 | Picked orders | Review completed picks | Open order | Order, status, time | Supporting |
| M04 | Sales unpick | Reverse a pick | Unpick | Line, quantity, reason | Supporting |
| M05 | Assigned ASNs | Inbound to receive | Open ASN | Supplier, vehicle, ETA, lines | Key |
| M06 | ASN detail / GRN lines | Receive against an ASN | Start receiving | Header, lines expected vs. received | Key |
| M07 | Photos / evidence | Attach evidence | Capture | Thumbnails, upload state | Supporting |
| M08 | Additional info | Extra GRN or pack fields | Save | Required fields first | Supporting |
| M09 | Put-away tasks | Pallets to store | Start put-away | Pallet, part, suggested bin | Key |
| M10 | Transfer (location / pallet / ex-bond) | Move stock | Post transfer | From → to, item, quantity, (bond fields) | Key |
| M11 | Count list | Assigned counts | Open count | Count ID, zone, bins left | Key |
| M12 | Count header / add item | Set up a count, add items not on the list | Start count / add | Bins, items | Supporting |
| M13 | Auditor list → header → detail | Verify counts | Start audit | Count, variance | Key |
| M14 | DO entry / pack entry | Create a pack | Create pack | DO, customer | Key |
| M15 | Pack details (cartons) | Cartons, weights | Add carton | Cartons list, totals | Supporting |
| M16 | Shipment checklist | Final check before dispatch | Complete checklist | Checklist items, photos | Key |
| M17 | Gate · vehicle queue | Vehicles at the gate | New entry | Vehicle, status, time in | Key |
| M18 | Vehicle entry | Log a vehicle | Accept entry | Vehicle no., driver, seal, photos | Key |
| M19 | Vehicle reject / cancel | Refuse or cancel | Reject / cancel | Reason, photo | Supporting |
| M20 | Part information | Look up a part | Transfer / print label | Part, description, quantity by bin | Supporting |
| M21 | Stock status (+ detail) | Stock by location and status | Open detail | Part/bin, on hand, allocated, status | Supporting |

### Comms
| # | Screen | Purpose | Primary action | Content | States | Type |
|---|---|---|---|---|---|---|
| C01 | Team | Reach people | Call | On-shift people by role and zone, online status, supervisors first | Offline, no one online | Supporting |
| C02 | Call (voice / video) and incoming overlay | Get help live | Answer / end | Caller, attached task context, mute, video, speaker, switch camera | Ringing, connecting, poor Wi-Fi (falls back to voice), missed | Key |
| C03 | Thread | Async help with context | Send | Messages, attached task or photo cards | Queued offline | Supporting |
| C04 | Notifications and broadcasts | See alerts | Open item | Urgent tasks, approvals, broadcasts, missed calls | Empty | Supporting |
| C05 | Compose broadcast (supervisor) | Notify a zone or shift | Send | Audience, text or voice note, priority | — | Supporting |

### Supervisor and manager
| # | Screen | Purpose | Primary action | Content | States | Type |
|---|---|---|---|---|---|---|
| H01 | Shift Hub | Keep the floor moving | Open approvals | Approvals count, alerts, zone summary, team status, shift KPIs | Nothing pending | Key |
| H02 | Live zone map | See people and devices by zone | Tap zone → call / assign | Zone tiles with worker avatars and device flags | Stale position (last seen) | Key |
| H03 | Approvals | Decide on exceptions | Approve | Request, evidence, requester, quantity effect | — | Key |
| H04 | Assign task | Give work to someone | Assign | Task, suggested nearest worker, list | — | Supporting |
| H05 | Devices | Fleet health | Open device | Battery, Wi-Fi, last seen, user, flags (outside geofence, idle) | — | Supporting |
| H06 | Manager KPIs | Read-only performance | Change period | Throughput, accuracy, exceptions, stock highlights | — | Supporting |

### Me
| # | Screen | Purpose | Primary action | Type |
|---|---|---|---|---|
| P01 | Profile | Who and where I am | Edit | Supporting |
| P02 | Sync queue | See pending and failed posts | Retry all | Key (trust) |
| P03 | Settings | Language, theme, PIN, sounds and haptics | — | Supporting |
| P04 | Switch plant (supervisor) | Change plant | Switch | Supporting |
| P05 | Device and about | Device info, version, enrolment | — | Supporting |

### Requirement traceability check
- **Covered:** every must-have maps to a screen above.
- **Should-haves:** the geofence appears as a state on S09, S16 and H05; device health on H05.
- **Gap flagged:** handling IT reset requests is not in the app. IT uses its own queue or Epicor. This is an open question in the requirements.

## 5. Hero screen
**S20 · Task execution.** Every core job (pick, receive, put away, transfer, count) runs through it, hundreds of times a shift. It sets the design language for scan prompts, big gloved-hand targets, quantity input, progress, success and error feedback, and the always-present help button. If S20 is fast and energetic, the app is. Login and onboarding (S04 to S15) come next and use the same language.

## 6. UX principles
1. **The scan is the keyboard.** Every input accepts a scan first. Typing is the fallback, never the default.
2. **One thing to do, one big button.** Each screen has one obvious next action, within thumb reach at the bottom.
3. **Never a dead end.** Every error says what to do next and offers help in one tap.
4. **Work is never lost.** Optimistic posting, an offline queue, and sync state that is always visible.
5. **Feel the progress.** Every scan and post gets instant feedback (sound, haptic, visual) and moves shift progress forward.

### Voice and tone
Short, direct and friendly. Imperative verbs, with the most important word first. Hindi and English are equals (no machine-literal translations). Never blame the user.
- ✅ "Scan bin B-04-02" · ❌ "Please provide the location barcode"
- ✅ "Only 6 in this bin. Pick 6, or try B-04-03?" · ❌ "Error: QtyOnHand insufficient (ERP-2041)"
- ✅ "Saved. Will sync when Wi-Fi is back." · ❌ "Network failure"
