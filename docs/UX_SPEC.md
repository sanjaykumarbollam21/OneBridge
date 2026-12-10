# OneBridge UX & Product Specification (v1.0)

## 1. Product Principles

1. **Voice-First**: Voice is the natural, primary modality. Interaction requires zero visual hunting; tap-to-talk, speaking, and listening are always one primary action away.
2. **Status Always Visible**: Connection state, listening mode, and paired device availability are instantly discernible at a glance across both mobile status bar and desktop tray.
3. **Minimal Setup**: First pairing completes in seconds via QR code or a short 6-character code with zero complex network topology configuration.
4. **Privacy Transparent**: What is stored, learned, or sent is completely visible. No audio leaves the client unless a voice turn is actively started by the user. Logs contain zero payload text or audio bytes.
5. **Safe by Default**: Actions affecting phone state, outgoing SMS, or calls always require confirmation. Banking and authenticator notifications are strictly excluded by default. Phone numbers are always masked to the last 4 digits in voice synthesis and visual display.
6. **Calm Aesthetic**: Warm, distraction-free espresso/chocolate aesthetic with smooth state transitions, stadium pill shapes, no flashing banners, and high-contrast typography conforming strictly to WCAG 2.1 AA.

---

## 2. Personas & Top 8 User Journeys (with Failure Paths)

### Personas
- **Arjun (Software Developer)**: Works on Windows PC all day, keeps phone on wireless charging pad across the room. Needs PC call answering, desktop notification replies, and voice commands while typing.
- **Priya (Active Multitasker)**: Moves between desktop and phone frequently. Wants clipboard sync, handover ("continue reading on PC"), and quick SMS sending without picking up her phone.

### Top 8 User Journeys & Failure Handling

#### Journey 1: First Run Onboarding (Mobile)
- **Happy Path**: User opens app -> Welcome screen explaining privacy guarantees -> Enters Hub URL or scans network QR -> Instant ping verification -> Permission wizard walks through Notification, Phone, SMS, and Microphone access with clear rationales -> Completes with a quick test voice command: *"Hey OneBridge, what can you do?"*
- **Failure Path**: Hub unreachable at entered IP. App performs HTTP GET `/health` with a 3-second timeout. On failure, an inline error card appears: *"Cannot reach Hub at http://192.168.1.10:8000. Ensure both devices are on the same Wi-Fi network."* Includes a *"Retry Connection"* button and manual IP entry field. *(Note: Automated local subnet `/24` sweeping is **[PROPOSED]**; the current app relies on manual IP entry or QR code pairing per `onebridge_mobile/lib/main.dart:288-340`)*.

#### Journey 2: Pair Second Device (PC)
- **Happy Path**: Desktop app opens -> Shows 6-character pairing code & QR code on first launch -> Mobile user taps "Pair Device" -> Scans desktop QR code -> Hub validates single-use pairing code within 60s -> Both devices immediately appear in each other's device list.
- **Failure Path**: Pairing code expires (after 60 seconds) or is mistyped. Desktop card displays *"Pairing code expired"*, automatically requests a new code from Hub (`POST /pairing/start`), and regenerates the QR code. Mobile displays *"Invalid or expired code. Please scan the refreshed QR code."*

#### Journey 3: Voice Command on Phone
- **Happy Path**: User taps the prominent Voice Button on Mobile Home -> Orb transitions from calm glow (`Idle`) to breathing ring (`Listening`), ripples (`Transcribing`), then orbiting dots (`Thinking`) -> Action executes (e.g. *"Set volume to 40%"*) -> Spoken voice feedback confirms execution (*"Volume set to 40%"*).
- **Failure Path**: Ambient noise causes VAD silence timeout or network drops during audio stream. Orb shakes horizontally (6px), turns warm terracotta (`Error`), and speaks: *"I didn't catch that. Please tap and try again."* UI displays a discrete retry chip below the orb.

#### Journey 4: Voice Command on PC
- **Happy Path**: User presses global hotkey (`Win + Alt + B`) from any desktop window -> Floating Voice Overlay appears at center-bottom -> User speaks *"Lock my phone"* -> Hub routes command -> Phone locks -> Voice feedback confirms *"Phone locked"*.
- **Failure Path**: Target phone is offline or disconnected from Hub. Assistant speaks: *"Phone is currently offline and cannot be locked."* Desktop overlay shows phone card with warm amber offline badge and timestamp of last contact (*"Last seen 12m ago"*).

#### Journey 5: Incoming Call Handled from PC
- **Happy Path**: Incoming call rings on phone -> Desktop Call Overlay appears instantly with caller name / redacted number (`Mom ••••• 4321`) -> User clicks "Answer" -> Phone speakerphone/headset connects. Or user clicks "Decline" -> Call disconnected without touching phone.
- **Failure Path**: User clicks "Answer" after the caller has already hung up or network latency delays the command. Hub responds with `CALL_ENDED`. Desktop overlay smoothly transitions to: *"Call already ended on device"*, auto-dismissing after 2 seconds without an error horn.

#### Journey 6: Inline Notification Reply from PC
- **Happy Path**: WhatsApp or messaging notification arrives on phone -> Toast notification appears on Windows -> User expands notification card in Desktop Notification Panel, types reply, hits Enter -> Background service on phone relays reply action directly to native Android notification bridge.
- **Failure Path**: Target app does not support RemoteInput or notification was dismissed on phone before reply sent. Phone returns `NOTIFICATION_EXPIRED`. Desktop panel displays inline note: *"Notification no longer active on phone"*, removes the card, and prevents duplicate submissions.

#### Journey 7: Voice SMS with Hard Confirmation
- **Happy Path**: User speaks: *"Send SMS to Mom saying I will be home by 8 PM"* -> Hub resolves contact name and verifies phone number -> **Hard Confirmation Card** appears on screen displaying `Mom ••••• 4321` and message text -> Assistant speaks: *"Send SMS to Mom (ending in 4321) saying: 'I will be home by 8 PM'? Say yes or tap Confirm."* -> User says *"Yes"* or taps `[Send SMS]` -> SMS dispatched through phone modem.
- **Failure Path**: User says *"Cancel"*, taps `[Cancel]`, or 30-second confirmation window expires (`CONFIRMATION_TIMEOUT_SECONDS = 30.0` in `hub/config.py`). Action is aborted, Hub purges pending execution, and assistant speaks: *"SMS cancelled."* No text is transmitted over the cellular network.

#### Journey 8: Review & Delete Personal Data
- **Happy Path**: User navigates to Settings -> Personalization & Privacy -> Views learned facts and routines in plain text cards -> Taps "Delete Everything" -> Hard confirmation dialog requires explicit confirmation -> Hub purges all preferences, facts, and routine records instantly.
- **Failure Path**: Hub connection drops mid-deletion. App catches network error, keeps cached state visible in read-only mode, displays warning: *"Failed to delete server records. Please reconnect to Hub and try again."*, and does not clear local display until Hub confirms `200 OK`.

---

## 3. Dedicated Architectural Flows

### Flow A: Hub Unreachable at First Run
1. Mobile app boots and finds no cached Hub credentials.
2. Prompts user for Hub URL (defaults to `http://<local-ip>:8000`).
3. Client pings `GET /health` with 3.0s timeout.
4. If socket fails or times out:
   - UI displays `HubUnreachableCard` with the entered URL.
   - Diagnostic guidance:
     - [1] Verify computer running OneBridge Hub is turned on.
     - [2] Verify both phone and PC are connected to the same Wi-Fi network (AP isolation disabled).
     - [3] Windows Firewall check (allow port 8000 inbound).
   - "Scan Subnet" button is **[PROPOSED]** (requires mDNS discovery daemon or ICMP/TCP /24 ping sweep); current production flow provides manual IP input and QR scanning (`onebridge_mobile/lib/main.dart:288-340`).

### Flow B: Device Revocation
1. User opens Settings -> Devices on Desktop or Mobile.
2. Selects a device and clicks "Revoke Device".
3. Hub executes revocation:
   - Invalidates device JWT and marks device inactive in DB (`hub/db.py:27`).
   - Disconnects live WebSocket using standard WebSocket close code `1008 (Policy Violation)`:
     `hub/security/revocation.py:27` (`await registry.disconnect_device(device_id, code=1008, reason="Device revoked")`) and `hub/ws.py:74`.
4. Revoked client immediately:
   - Detects HTTP 401 or WS 1008 close event.
   - Clears local credentials and tokens from storage (`onebridge_desktop/main.js:186`).
   - Halts foreground sync service.
   - Displays full-screen modal: *"Device Revoked. This device has been disconnected by the Hub administrator."*
   - Offers single primary action: `[Pair Again as New Device]`.

### Flow C: Cross-Device Handover
1. Triggered via voice (*"Continue reading on PC"*) or UI button on Mobile.
2. Mobile captures current context: active URL, document title, or task snippet.
3. Mobile calls `POST /handover/create` with `{target_device: "desktop", payload: {...}}`.
4. Hub issues secure single-use ticket and pushes `handover_ready` notification to Desktop.
5. Desktop displays banner: *"Incoming Handover from Phone: [Link Title] • [Open] [Dismiss]"*.
6. Tapping [Open] consumes ticket at `GET /handover/consume?ticket=...` and launches default desktop browser.

### Flow D: Cross-Device File Send
1. User selects a file in Desktop dropzone or speaks: *"Send report.pdf to my phone"*.
2. Initiates `POST /transfer/upload` on Hub with file hash, name, and mime type.
3. Hub generates transfer session; target device receives `file_transfer_offered`.
4. Target device confirms acceptance (auto-accept toggle available for paired trusted devices).
5. File streams in 64 KB chunks over encrypted local connection.
6. Target saves to standard downloads directory, verifies SHA-256 integrity, and posts completion notification with *"Open File"* action.

### Flow E: "Delete Everything" (Personalization & Memory Wipe)
1. User opens Settings -> Personalization & Privacy -> Danger Zone.
2. Taps `[Delete Everything]`.
3. Modal Dialog appears with high visual weight:
   - Title: *"Erase all assistant memory and personalization?"*
   - Description: *"This permanently deletes all learned facts, contact preferences, custom routines, and conversational history from the Hub database. This action cannot be undone."*
   - Requirement: User must tap `[Permanently Erase Everything]`.
4. Client sends authenticated `DELETE /personalization` to Hub.
   - Implemented in backend: `hub/personalization/api.py:50-56` (`@router.delete("")` calling `preference_store.reset_user_data(...)`).
   - Implemented in Mobile UI: `onebridge_mobile/lib/settings/personalization_screen.dart:89-109` (`_resetAll()` with confirmation dialog).
   - Implemented in Desktop UI: `onebridge_desktop/settings/personalization_view.js:72-78` (`PersonalizationViewController.resetAll()`).
5. Hub executes transactional purge:
   - `DELETE FROM user_facts WHERE user_id = :id;`
   - `DELETE FROM user_routines WHERE user_id = :id;`
   - `DELETE FROM user_preferences WHERE user_id = :id;`
6. Hub responds with `{"status": "ok", "message": "All personalization data deleted"}`.
7. Client clears all local memory caches and displays success banner: *"All personalization data permanently erased."*

---

## 4. Skills & Real Confirmation Level Matrix

Directly reflecting the actual implementation in `hub/skills/*.py`, `hub/confirm.py`, and `hub/config.py`:

| Skill Name (Identifier) | Confirmation Level | Default Target | Supported Platforms | Source File | Description |
| :--- | :---: | :---: | :---: | :--- | :--- |
| `answer_call` | **SOFT** | `phone` | android | `hub/skills/calls.py` | Answer an incoming phone call on the paired Android phone |
| `clear_notifications` | none | `phone` | android | `hub/skills/notifications.py` | Dismiss all currently mirrored notifications for the user |
| `continue_on_device` | none | `pc` | windows, android | `hub/skills/handover.py` | Seamlessly hand over the current conversation, task plan, or link to another paired device |
| `copy_to_device` | none | `self` | windows, android | `hub/skills/clipboard.py` | Copy text or link directly to another paired device's clipboard |
| `create_routine` | **SOFT** | `self` | windows, android | `hub/skills/personal.py` | Create a saved multi-step routine |
| `delete_routine` | **SOFT** | `self` | windows, android | `hub/skills/personal.py` | Delete a saved routine by name |
| `dismiss_notification` | none | `phone` | android | `hub/skills/notifications.py` | Dismiss a mirrored notification from the phone and PC |
| `find_file` | none | `self` | windows, android | `hub/skills/files.py` | Search approved local folders on a device for a file by name or type |
| `forget` | none | `self` | windows, android | `hub/skills/personal.py` | Forget a previously remembered fact or note (or forget everything) |
| `list_preferences` | none | `self` | windows, android | `hub/skills/personal.py` | List all current user preferences, default targets, and settings |
| `lock_device` | **HARD** | `pc` | windows, android | `hub/skills/system.py` | Lock the screen or secure workstation/phone |
| `open_app` | none | `self` | windows, android | `hub/skills/system.py` | Launch or open an application by name |
| `paste_from_device` | none | `self` | windows, android | `hub/skills/clipboard.py` | Retrieve and paste clipboard content from another device |
| `read_notifications` | none | `self` | windows, android | `hub/skills/notifications.py` | Read a spoken summary of mirrored phone notifications |
| `recall` | none | `self` | windows, android | `hub/skills/personal.py` | Recall or retrieve remembered facts or notes |
| `reject_call` | none | `phone` | android | `hub/skills/calls.py` | Reject or end a phone call on the paired Android phone |
| `remember` | none | `self` | windows, android | `hub/skills/personal.py` | Remember a fact or personal note for the user |
| `reply_to_notification` | **SOFT** | `phone` | android | `hub/skills/notifications.py` | Reply inline to a mirrored phone notification |
| `run_routine` | none | `self` | windows, android | `hub/skills/personal.py` | Run a saved multi-step routine by name |
| `send_file` | **SOFT** | `self` | windows, android | `hub/skills/files.py` | Find and transfer a file across paired devices |
| `send_message` | **HARD** | `phone` | android | `hub/skills/messaging.py` | Send a text message or WhatsApp message to a contact |
| `send_sms` | **HARD** | `phone` | android | `hub/skills/sms.py` | Send an SMS text message from the user's Android phone to a saved contact or phone number. |
| `set_alarm` | none | `phone` | android | `hub/skills/reminders.py` | Set an alarm for a given time on phone |
| `set_reminder` | none | `self` | windows, android | `hub/skills/reminders.py` | Set a task reminder or note with optional trigger time |
| `set_volume` | none | `self` | windows, android | `hub/skills/system.py` | Set the media/system volume percentage (0 to 100) |
| `toggle_flashlight` | none | `phone` | android | `hub/skills/system.py` | Toggle or turn phone flashlight on or off |

### Confirmation Handling Architecture

1. **Hard Confirmations (Skills)**:
   - `lock_device`: Screen lock on PC or phone. Requires explicit verbal ("Yes") or physical tap confirmation modal.
   - `send_message`: Outgoing messaging app dispatch. Modal Read-Back card with recipient & text.
   - `send_sms`: Outgoing cellular text message. Modal Read-Back card with contact name & masked 4-digit number (`Mom ••••• 4321`), with 30s timeout (`CONFIRMATION_TIMEOUT_SECONDS = 30.0`).
2. **Soft Confirmations (Skills — 3-Second Undo Countdown)**:
   - `answer_call`: Answering incoming voice call on Android phone. 3.0s visual countdown banner with undo/cancel action.
   - `send_file`: Cross-device file dispatch. 3.0s progress ring undo window.
   - `reply_to_notification`: Mirrored notification reply. 3.0s countdown banner with undo.
   - `create_routine` / `delete_routine`: Routine store mutations. 3.0s undo snackbar.
3. **Client-Side REST Destructive Hard Confirmation**:
   - `DELETE /personalization` (`hub/personalization/api.py`): Irreversible erasure of all memories, user preferences, and routines. This is a REST API endpoint, **not a skill**. Hard confirmation is enforced on the client UI via a high-priority red danger dialog requiring explicit confirmation before calling the endpoint (`onebridge_mobile/lib/settings/personalization_screen.dart:89-109`).

---

## 5. Navigation Architecture & Floating Navigation Bar

### Mobile: Floating Pill Navigation Bar
Instead of an edge-attached rectangular bar, OneBridge Mobile uses a detached floating stadium pill:
- **Geometry**: Height 64dp, horizontal margin 16dp, bottom margin 12dp + system gesture/safe-area bottom inset. Fully rounded stadium pill (`radiusPill = 9999dp`).
- **Material & Shadow**: Background surface `#3A2418` (94% opacity), 1dp border `#4A4A46` (warm graphite), and a soft diffused drop shadow (`0 6px 16px rgba(0, 0, 0, 0.40)`).
- **Active Indicator**: Animated sliding caramel pill (`#A88462`) with dark espresso text & icon (`#1A120E`, 5.40:1 contrast). Unselected items render in Sand (`#D5C4AE`, 8.53:1 contrast).
- **Motion**: 180ms easeInOutCubic slide; disabled (`Duration.zero`) when system reduced-motion is requested.
- **Content Protection**: Scroll views use `extendBody: true` with bottom padding computed via `BeruFloatingNavBar.totalBottomPadding(context)` = 64 + 12 + bottomInset + 16dp. Content is never clipped or occluded.
- **Keyboard Avoidance**: When the virtual software keyboard opens (`viewInsets.bottom > 0`), the bar hides immediately (`SizedBox.shrink()`), preventing awkward screen overlap.
- **Destination Count Decision (4 Destinations Justified)**:
  - 360dp narrow viewport test: Usable width inside the bar is 360 - 32 - 8 = 320dp.
  - With 5 destinations, cell width is 64dp, causing labels like "Notifications" (13 letters) to severely wrap or truncate at 1.3x accessibility text scale.
  - OneBridge unifies 5 destinations into **4 cohesive tabs**:
    1. **Home**: Primary voice orb, quick action chips, text command prompt.
    2. **Devices**: Paired devices, link status, cross-device actions (lock, ping, handover, file send).
    3. **Alerts**: Unified phone mirroring (Notification allow-list + Call monitoring & remote reply). Includes unread badge counter.
    4. **Settings**: Personalization memories, routines, Hub configuration, data purge.
  - At 4 destinations, each cell receives 80dp width, ensuring labels remain 100% visible, touch targets exceed 48×48dp, and 1.3x text scaling renders without clipping.

### Desktop: Floating Sidebar Panel
- **Geometry**: 16px margin from window edge, large border radius (20px), floating card container with surface `#3A2418` (94% opacity), 1dp border `#4A4A46`, soft shadow (`0 8px 24px rgba(0, 0, 0, 0.45)`).
- **Collapsible**: Toggles between expanded (240px) and compact icon rail (68px).
- **Keyboard Navigable**: Arrow Up/Down navigates destinations, Tab moves into active pane, `aria-current="page"` marks active route.

---

## 6. Per-Screen State Coverage Matrix (with Exact Copy & Loader/Orb Mappings)

Every screen explicitly handles all 7 states with exact user-facing microcopy and designated BeruLoader / BeruOrb states:

| Screen | Loading State | Empty State | Success State | Error State | Offline State | Permission Missing | Hub Unreachable |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Home (Voice)** | `BeruOrb(state: thinking)` + `BeruEmberSpinner` ("Connecting to Hub...") | `BeruOrb(state: idle)` ("Tap to talk or type below") | `BeruOrb(state: executing)` ("Action completed") | `BeruOrb(state: error)` banner: "Could not process audio. Tap to retry." | `BeruOrb(state: disabled)` + `BeruPullRefresh` ("Offline • Commands cached") | `BeruOrb(state: disabled)` card: "Microphone access required for voice commands" | `BeruOrb(state: disabled)` + `BeruPullRefresh` ("Hub unreachable at http://... • Check Wi-Fi") |
| **Devices** | `BeruSkeleton` (3 device card shimmers, 1.4s sweep) | Illustration + text: "No paired devices • Tap Pair to add your PC" | Toast with checkmark: "Device paired successfully" | Alert card: "Failed to reach device. Tap to retry." | Badge + `BeruPullRefresh`: "Disconnected • Last seen 14m ago" | N/A (Standard local network socket) | Banner + `BeruPullRefresh`: "Hub connection lost • Reconnecting in 5s..." |
| **Alerts (Notifs & Calls)** | `BeruSkeleton` (5 notification row shimmers) | Illustration + text: "No alerts yet • Connect phone to mirror notifications & calls" | Status badge: "Alert mirroring active (3 apps allowed)" | Card: "Failed to relay reply to phone. Tap to retry." | Badge + muted text: "Phone offline • Alerts paused" | Contextual card: "Notification & Phone permissions required to mirror alerts" | Banner + `BeruPullRefresh`: "Hub unreachable • Local alerts queueing" |
| **Personalization** | `BeruSkeleton` (habit & memory card shimmers) | Illustration + text: "No habits or facts learned yet" | Toast: "Memory updated successfully" | Error card: "Failed to save preference to Hub" | Badge: "Read-only mode • Changes will sync when online" | N/A | Banner: "Cannot load facts from Hub • Server offline" |
| **Desktop Transfers** | `BeruSkeleton` transfer queue rows | Dropzone text: "Drag files here or ask OneBridge to send a file" | `BeruProgressRing(100%)` + toast: "File transferred and verified" | Alert card: "Transfer failed • SHA-256 integrity mismatch" | Badge: "Target device offline • Transfer queued" | Card: "Storage permission required to save incoming transfers" | Banner + `BeruPullRefresh`: "Hub transfer service unavailable" |

---

## 7. Voice UI State Machine, The Ember Orb & Loader Set

### Voice State Machine Flow

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Listening: Tap Mic / Persistent Notification / Desktop Hotkey
    Listening --> Transcribing: Speech End (VAD Silence Detected)
    Transcribing --> Thinking: Complete Transcript Received
    Thinking --> Confirming: Action Requires Confirmation (Soft or Hard)
    Confirming --> Executing: Confirmed (Voice "Yes" / Tap Confirm)
    Confirming --> Idle: Cancelled (Voice "No" / Timeout / Tap Cancel)
    Thinking --> Executing: Action Safe (No Confirmation Needed)
    Executing --> Speaking: Spoken Response Audio Ready
    Speaking --> Idle: TTS Playback Complete
    Listening --> Error: VAD Timeout / Audio Stream Interrupted
    Thinking --> Error: Routing Failure / Target Device Offline
    Error --> Idle: Auto-reset after 3 seconds / User Tap
```

### The Ember Orb: Technical & Motion Specification
All animations are built in pure code (`CustomPainter` with a single `AnimationController` on Flutter; HTML5 Canvas + CSS on Desktop). **Zero video, GIF, Lottie, or third-party animation asset dependencies.**

- **Target Framerate**: 60 fps on mid-range Android devices. Wrapped in `RepaintBoundary` to prevent parent layout invalidation.
- **Visual Identity**:
  - **Core**: Glowing warm amber gradient: Sand `#D5C4AE` -> Caramel `#A88462` -> Dark Chocolate `#3A2418`.
  - **Ember Rings**: 3 concentric organic rings (Saddle Brown `#6B4A2E`, Caramel `#A88462`, Sand `#D5C4AE` at 35% opacity) rotating with low-frequency harmonic noise: `r(θ) = R₀ + 3.5 sin(3θ + φ) + 2.0 cos(2θ − φ)`.
  - **Ambient Glow**: Soft caramel radial gradient over espresso at the top of the canvas (`radius = size * 0.48`).
  - **Ember Particles**: 8 tiny particles drifting upward at random speeds (0.15–0.40), fading out as they rise. Drops to zero in low-power/reduced-motion modes.
  - **Minimum Touch Target**: Guaranteed at least 72×72dp (`effectiveSize = max(size, 72.0)`).
- **Reduced Motion Fallback**: When `MediaQuery.disableAnimations` or `prefers-reduced-motion` is active:
  - Rotations, breathing scales, particle drift, and ripples are completely stopped.
  - Renders a clean static orb with distinct status icon and high-contrast border. State transitions occur instantly without flashing.

### The Ember Orb Parameter Matrix

| State | Core Scale & Motion | Rings Count & Radii | Angular Velocity (ω) | State Glyph / Feature | Auxiliary Tint | TalkBack Semantics Label |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Idle** | Breathing 1.00→1.03 (6.0s sinusoidal) | 3 rings: 1.18R, 1.34R, 1.50R | ω₁=+0.2, ω₂=−0.3, ω₃=+0.15 | Mic outline icon | Caramel `#A88462` | *"Voice Assistant Idle. Double tap to talk."* |
| **Listening** | Responsive 1.00 + 0.12×Amp | 2 outer rings expand 1.25R→1.45R×(1+0.35Amp) | ω₁=+0.6, ω₂=−0.5 | Mic waves pulse | Caramel `#A88462` | *"Listening. Speak your command now."* |
| **Transcribing** | Static core 1.00 | 3 radial ripples traveling outward (1.0R→1.65R) | Travel speed 0.8/s | Live text stream | Sand `#D5C4AE` | *"Transcribing speech: [live text]"* |
| **Thinking** | Core dims to 0.92 scale | Circular track at 1.35R with 3 orbiting bright points | Orbit speed 1.8 rad/s | Orbiting dots | Sand `#D5C4AE` (Dots & Ring) with Graphite `#4A4A46` dimmed core | *"Thinking. Processing request."* |
| **Confirming** | Static core 1.00 | Soft: 3s countdown arc (1.32R, 2π→0); Hard: steady ring | Countdown duration 3.0s | "?" or Cancel | Derived Amber `#DE8F3A` | *"Awaiting confirmation."* |
| **Executing** | Settle pulse | Rings contract to 1.25R outer settle ring | Instant snap & settle | Path-drawn checkmark | Derived Sage `#78A36E` | *"Executing action."* |
| **Speaking** | Warm core 1.00 | 12 radial wavebars around orb perimeter (1.30R) | Heights modulated by TTS amplitude | Audio frequency bars | Caramel `#A88462` | *"Speaking: [response]"* |
| **Error** | Double horizontal shake (6px offset, 150ms) | Thin outer warning ring at 1.28R | Shake frequency 12 Hz | "!" alert glyph | Derived Terracotta `#DE725B` | *"Error occurred. Tap to retry."* |
| **Disabled** | Static desaturated core | Single muted border at 1.00R | Zero rotation | Diagonal slash glyph | Muted `#8C7662` / Graphite | *"Voice Assistant Offline."* |

### BeruLoaders Component Catalog
A unified family of lightweight, code-only loaders sharing the warm aesthetic:

| Component Name | Geometry & Motion | Usage in OneBridge | Reduced Motion Fallback |
| :--- | :--- | :--- | :--- |
| **`BeruEmberSpinner`** | 270° circular arc segment with fading tail, rotating at 900ms/turn | Inline button actions, connect spinners | Static 75% determinate circular arc |
| **`BeruOrbitDots`** | 3 warm dots (Sand, Caramel, Saddle Brown) orbiting at 1400ms/turn | Hub discovery, LLM routing / thinking | 3 static dots aligned in a row |
| **`BeruWaveBars`** | 5 vertical bars with staggered height sinusoids (1000ms period) | Voice overlay, active speaking indicator | 5 static bars with tiered heights |
| **`BeruSkeleton`** | Surface `#3A2418` to Elevated `#48372D` linear gradient sweep (1.4s) | Card and list shimmer placeholders | Static `#3A2418` container with rounded corners |
| **`BeruProgressRing`** | Determinate circular arc with centered percentage text | File transfer progress, onboarding step | Determinate arc with percentage text |
| **`BeruCountdownRing`** | 3.0s shrinking countdown arc with centered "X" cancel icon | Soft-confirmation undo button | Static countdown with remaining seconds text |
| **`BeruPullRefresh`** | Indeterminate linear shimmer line (1200ms sweep) | Offline reconnection banner, pull-to-refresh | Static colored status bar |

> [!NOTE]
> **No new packages are required for BeruOrb and BeruLoaders.** They are implemented 100% in code using Flutter's built-in `CustomPainter` / `AnimationController` and standard HTML5 Canvas / CSS animations.

### Mobile Voice Activation Decision & Justification
- **Decision**: Mobile voice activation is strictly **Push-to-Talk on the Home Screen** plus a **Persistent Foreground Notification Action Button** (`"Tap to Talk"`). **No always-listening mobile wake word.**
- **Technical & Product Justification**:
  1. **OEM Battery & Process Termination**: Modern Android OEM distributions (ColorOS/Realme, MIUI/HyperOS, Samsung OneUI) aggressively terminate background processes holding microphone wake-locks. Continuous background audio capture causes severe battery drain (12–18% per day) and frequent ungraceful kills by Android's `ActivityManager`.
  2. **Licensing Constraints**: High-accuracy local wake word engines (such as Picovoice Porcupine) require proprietary, commercial per-device license keys that violate OneBridge's strict 100% free and open-source requirement. Fully open-source wake word models for Android (e.g. openWakeWord via TFLite) require high idle CPU utilization and produce high false-positive rates on mobile hardware without dedicated DSP offloading.
  3. **Privacy Transparency**: Continuous background microphone listening on a mobile device requires persistent microphone indicators in the Android 12+ status bar, creating substantial user anxiety. Push-to-Talk guarantees that the microphone hardware is energized **only when the user explicitly taps**.

### Desktop Voice Activation & Hotkey Strategy
- **Default Global Hotkey**: Proposed default is **`Win + Alt + B`** (or `Ctrl + Alt + V`).
  - *Collision Warning*: `Ctrl + Space` is heavily used by Windows IME input method switching on multilingual/Asian keyboards and code completion in developer IDEs (VS Code, Android Studio). To eliminate out-of-the-box conflicts while keeping single-hand usability, OneBridge defaults to `Win + Alt + B`.
  - *Conflict Detection*: OneBridge inspects the return value of Electron's `globalShortcut.register(...)`. If any user-customized hotkey conflicts with another application, OneBridge falls back to `CommandOrControl + Shift + Space` and surfaces an explanatory warning.
- **Desktop Audio Capture Implementation**:
  - `onebridge_desktop/voice/audio_capture.js` is a Node.js `EventEmitter` module running in the main process (`class AudioCapture extends EventEmitter`) that emits 16 kHz 16-bit mono PCM audio chunks via `'data'` events (`pushChunk()`).
  - Streaming microphone audio from the Electron renderer's Web Audio API (`navigator.mediaDevices.getUserMedia(...)`) via an `AudioWorkletNode` over IPC into `audio_capture.js` is **[PROPOSED]**.
  - Audio chunks stream over WebSocket directly to the Hub `/voice` endpoint.

---

## 8. Number Masking & Redaction Specification

1. **Voice Synthesis Rule**:
   - The Text-to-Speech engine **never** synthesizes or speaks a complete phone number.
   - If contact name is known: synthesizes contact name plus the last 4 digits only:
     *Format*: `"[Contact Name] (ending in [Last 4 Digits])"`
     *Example*: *"Send SMS to Mom (ending in 4321)..."*
   - If contact name is unknown: synthesizes last 4 digits only:
     *Format*: `"number ending in [Last 4 Digits]"`
     *Example*: *"Send SMS to number ending in 4321..."*
   - Code producing confirmation prompts — `hub/confirm.py:32-45`:
     ```python
     elif skill_name == "send_sms":
         from hub.skills.sms import format_last4
         label = params.get("recipient_label") or params.get("recipient") or "contact"
         number = params.get("number") or ""
         last4 = format_last4(number)
         text = params.get("text") or ""
         target_str = (
             f"{label} (ending in {last4})"
             if label and label != number
             else f"number ending in {last4}"
         )
         if intent.confirmation_level == "soft":
             return f'Send SMS to {target_str}: "{text}". Confirm, or say cancel within 3 seconds.'
         return f'Confirm sending SMS to {target_str}: "{text}"?'
     ```
   - `hub/skills/sms.py:96-100`:
     ```python
     def format_last4(number: str) -> str:
         digits = extract_digits(number)
         if len(digits) >= 4:
             return digits[-4:]
         return digits or "unknown"
     ```
   - `hub/dialog.py:257-266` (disambiguation):
     ```python
     f"Did you mean {c['name']} (ending in {format_last4(c['number'])})? Say yes or no."
     ```
2. **Visual Display Rule**:
   - UI cards (Call Overlay, SMS Confirmation, Activity List) mask the country code and prefix:
     *Format*: `"[Contact Name] • +91 ••••• 4321"` or `"+91 ••••• 4321"`
   - Full number display is strictly gated behind the user preference `call_show_number` (toggled in Settings -> Calls & SMS, default `false`).
3. **Backend Log Rule**:
   - Hub logs use `format_last4()`: all logs record numbers strictly as `•••••1234`. Full numbers are never logged in plaintext.

---

## 9. Design System: Warm Palette, Role Mappings & Contrast Ratios

### Source of Truth Palette (Exact Hex)
- `#1A120E` **Espresso** (deepest background canvas)
- `#3A2418` **Dark Chocolate** (base container / card surface)
- `#6B4A2E` **Saddle Brown** (secondary accent / pressed fills)
- `#A88462` **Caramel** (primary warm accent / active indicator)
- `#D5C4AE` **Sand** (high-contrast text)
- `#4A4A46` **Warm Graphite** (borders / dividers)

### WCAG 2.1 Contrast Formula

Relative luminance: `L = 0.2126 × R_lin + 0.7152 × G_lin + 0.0722 × B_lin`

where for each channel C (0–1): `C_lin = C/12.92` if `C ≤ 0.04045`, else `C_lin = ((C + 0.055) / 1.055) ^ 2.4`

Contrast ratio: `CR = (L1 + 0.05) / (L2 + 0.05)` where `L1 > L2`

### Comprehensive Measured Contrast Ratio Table

| Foreground Token | Background Token | Ratio | Target | WCAG AA Status | Permitted Usage |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Sand `#D5C4AE`** | **Espresso `#1A120E`** | **10.85:1** | ≥ 4.5:1 | **PASS (AAA)** | Primary body text on canvas |
| **Sand `#D5C4AE`** | **Dark Choc `#3A2418`** | **8.53:1** | ≥ 4.5:1 | **PASS (AAA)** | Primary text on cards & surfaces |
| **Sand `#D5C4AE`** | **Elevated `#48372D`** | **6.63:1** | ≥ 4.5:1 | **PASS (AA)** | Text on elevated containers `[DERIVED]` |
| **Sand `#D5C4AE`** | **Warm Graphite `#4A4A46`** | **5.23:1** | ≥ 4.5:1 | **PASS (AA)** | Text on graphite containers / chips |
| **Sand `#D5C4AE`** | **Saddle Brown `#6B4A2E`** | **4.67:1** | ≥ 4.5:1 | **PASS (AA)** | On-accent text on saddle brown |
| **Sec Text `#B8A28A`** | **Espresso `#1A120E`** | **7.54:1** | ≥ 4.5:1 | **PASS (AAA)** | Secondary text on canvas `[DERIVED]` |
| **Sec Text `#B8A28A`** | **Dark Choc `#3A2418`** | **5.93:1** | ≥ 4.5:1 | **PASS (AA)** | Secondary text on surface `[DERIVED]` |
| **Muted Text `#8C7662`** | **Dark Choc `#3A2418`** | **3.38:1** | ≥ 3.0:1 | **PASS (AA Large)** | Timestamps, large captions `[DERIVED]` |
| **Caramel `#A88462`** | **Espresso `#1A120E`** | **5.40:1** | ≥ 4.5:1 | **PASS (AA)** | Accent text & active links on canvas |
| **Caramel `#A88462`** | **Dark Choc `#3A2418`** | **4.25:1** | ≥ 3.0:1 | **PASS (AA UI)** | Large text (≥ 18pt) & icons only |
| **Espresso `#1A120E`** | **Caramel `#A88462`** | **5.40:1** | ≥ 4.5:1 | **PASS (AA)** | Dark on-accent text on caramel pill |
| **Sage `#78A36E`** | **Dark Choc `#3A2418`** | **5.02:1** | ≥ 4.5:1 | **PASS (AA)** | Success status badge `[DERIVED]` |
| **Amber `#DE8F3A`** | **Dark Choc `#3A2418`** | **5.60:1** | ≥ 4.5:1 | **PASS (AA)** | Warning status badge `[DERIVED]` |
| **Terracotta `#DE725B`** | **Dark Choc `#3A2418`** | **4.61:1** | ≥ 4.5:1 | **PASS (AA)** | Danger / error status badge `[DERIVED]` |
| **Saddle Brown `#6B4A2E`** | **Espresso `#1A120E`** | **2.33:1** | < 3.0:1 | **FAIL (Text)** | **Decoration & pressed fills only** |
| **Warm Graphite `#4A4A46`** | **Espresso `#1A120E`** | **2.08:1** | < 3.0:1 | **FAIL (Text)** | **Borders & subtle dividers only** |
| **Caramel `#A88462`** | **Sand `#D5C4AE`** | **2.01:1** | < 3.0:1 | **FAIL (Text)** | **NEVER pair together** |
| **Orb Idle `#A88462`** | **Dark Choc `#3A2418`** | **4.25:1** | ≥ 3.0:1 | **PASS (AA UI)** | Idle ring on surface |
| **Orb Idle `#A88462`** | **Espresso `#1A120E`** | **5.40:1** | ≥ 4.5:1 | **PASS (AA)** | Idle ring on canvas |
| **Orb Listening `#A88462`** | **Dark Choc `#3A2418`** | **4.25:1** | ≥ 3.0:1 | **PASS (AA UI)** | Listening ring on surface |
| **Orb Transcribing `#D5C4AE`** | **Dark Choc `#3A2418`** | **8.53:1** | ≥ 4.5:1 | **PASS (AAA)** | Transcribing ripple on surface |
| **Orb Thinking `#D5C4AE`** | **Dark Choc `#3A2418`** | **8.53:1** | ≥ 4.5:1 | **PASS (AAA)** | Thinking orbital dots on surface |
| **Orb Confirming `#DE8F3A`** | **Dark Choc `#3A2418`** | **5.60:1** | ≥ 4.5:1 | **PASS (AA)** | Confirming ring on surface |
| **Orb Executing `#78A36E`** | **Dark Choc `#3A2418`** | **5.02:1** | ≥ 4.5:1 | **PASS (AA)** | Executing check on surface |
| **Orb Speaking `#A88462`** | **Dark Choc `#3A2418`** | **4.25:1** | ≥ 3.0:1 | **PASS (AA UI)** | Speaking bars on surface |
| **Orb Error `#DE725B`** | **Dark Choc `#3A2418`** | **4.61:1** | ≥ 4.5:1 | **PASS (AA)** | Error shake & alert on surface |
| **Orb Disabled `#8C7662`** | **Dark Choc `#3A2418`** | **3.38:1** | ≥ 3.0:1 | **PASS (AA UI)** | Disabled slash on surface |
| **Light Prim `#1A120E`** | **Light Canvas `#F3EBDD`** | **15.60:1** | ≥ 4.5:1 | **PASS (AAA)** | Primary dark text on light canvas |
| **Light Prim `#1A120E`** | **Light Surf `#FAF6F0`** | **17.16:1** | ≥ 4.5:1 | **PASS (AAA)** | Primary dark text on light surface |
| **Light Sec `#3A2418`** | **Light Surf `#FAF6F0`** | **13.49:1** | ≥ 4.5:1 | **PASS (AAA)** | Secondary text on light surface |
| **Light Muted `#6B4A2E`** | **Light Surf `#FAF6F0`** | **7.38:1** | ≥ 4.5:1 | **PASS (AAA)** | Muted text on light surface |
| **Light Sage `#2E6126`** | **Light Surf `#FAF6F0`** | **6.83:1** | ≥ 4.5:1 | **PASS (AA)** | Light success badge `[DERIVED]` |
| **Light Amber `#8A4D07`** | **Light Surf `#FAF6F0`** | **6.20:1** | ≥ 4.5:1 | **PASS (AA)** | Light warning badge `[DERIVED]` |
| **Light Terra `#9C2C1D`** | **Light Surf `#FAF6F0`** | **6.99:1** | ≥ 4.5:1 | **PASS (AA)** | Light error badge `[DERIVED]` |
| **Light Orb Idle `#6B4A2E`** | **Light Surf `#FAF6F0`** | **7.38:1** | ≥ 4.5:1 | **PASS (AAA)** | Light orb idle ring on surface |
| **Light Orb Thinking `#3A2418`** | **Light Surf `#FAF6F0`** | **13.49:1** | ≥ 4.5:1 | **PASS (AAA)** | Light orb thinking dots on surface |

> [!IMPORTANT]
> **Strict Usage Rule for `darkTextMuted` (`#8C7662`):**
> With a measured contrast ratio of **3.38:1** against `darkSurface` (`#3A2418`) and **4.31:1** on `darkCanvas` (`#1A120E`), `darkTextMuted` strictly satisfies WCAG 2.1 AA for **large text (≥ 18sp regular or ≥ 14sp bold)** and non-essential/incidental captions or placeholder text only.
> It is **strictly prohibited** for standard body text (`bodySmall`, `bodyMedium`, `bodyLarge`), interactive controls, or critical informational copy (which must use `darkTextPrimary` `#D5C4AE` or `darkTextSecondary` `#B8A28A`).

---

## 10. Accessibility (A11y) & Localization (i18n)

### Accessibility Standards
1. **Screen Readers**:
   - Mobile: Every interactive widget wrapped in Flutter `Semantics` with explicit labels. The voice orb dynamically updates its label across all 8 states (Section 7). Floating nav bar tabs announce `"Home, tab 1 of 4"`.
   - Desktop: All HTML controls carry valid ARIA roles (`role="button"`, `role="navigation"`, `role="status"`, `aria-live="polite"` for transcript updates).
2. **Keyboard Navigation & Desktop Focus Order**:
   - Tab progression follows logical hierarchy:
     `Skip to Command Bar` → `Command Input Field` → `Global Voice Trigger` → `Floating Sidebar Tabs` → `Primary Action Cards` → `System Status Tray`.
   - Modals and Call Overlays trap keyboard focus until dismissed or confirmed. Pressing `Escape` cancels any active voice turn or soft confirmation.
3. **Reduced Motion**:
   - When system reduced motion is active (`prefers-reduced-motion` in CSS or `MediaQuery.disableAnimations` in Flutter):
     - Voice orb breathing pulse is disabled (remains static solid circle with state icon).
     - Horizontal error shake is replaced with an instantaneous color transition and static error icon.
     - Animated progress bars render as static discrete countdown counters.
     - Floating nav bar indicator transitions instantaneously (`Duration.zero`).

### Shared Localization Key List (`app_en.arb`, `en.json`, `app_hi.arb`)

All client-facing strings are strictly externalized:

| Key | English (`app_en.arb` / `en.json`) | Starter Hindi (`app_hi.arb`) |
| :--- | :--- | :--- |
| `app_title` | OneBridge | वनब्रिज असिस्टेंट |
| `status_connected` | Connected | कनेक्टेड |
| `status_disconnected` | Disconnected | डिस्कनेक्टेड |
| `status_offline` | Offline | ऑफ़लाइन |
| `voice_tap_to_talk` | Tap to talk | बात करने के लिए टैप करें |
| `voice_listening` | Listening... | सुन रहा हूँ... |
| `voice_thinking` | Thinking... | सोच रहा हूँ... |
| `voice_error` | Could not process command | निर्देश प्रोसेस नहीं हो सका |
| `cmd_placeholder` | Type a command or ask a question... | कोई निर्देश लिखें या प्रश्न पूछें... |
| `action_confirm` | Confirm | पुष्टि करें |
| `action_cancel` | Cancel | रद्द करें |
| `action_undo` | Undo | वापस लें |
| `action_retry` | Retry | पुनः प्रयास करें |
| `action_answer` | Answer | उत्तर दें |
| `action_decline` | Decline | अस्वीकार करें |
| `action_send_sms` | Send SMS | एसएमएस भेजें |
| `sms_confirm_prompt` | Send SMS to {contact} (ending in {last4}) saying: "{message}"? | क्या आप {contact} (अंतिम {last4}) को "{message}" एसएमएस भेजना चाहते हैं? |
| `call_incoming` | Incoming Call | इनकमिंग कॉल |
| `notif_reply_placeholder` | Type reply... | उत्तर लिखें... |
| `settings_personalization` | Personalization & Memory | वैयक्तिकरण और मेमोरी |
| `settings_delete_everything` | Delete Everything | सब कुछ हटाएँ |
| `hub_unreachable_title` | Hub Unreachable | हब से संपर्क नहीं हो सका |
| `hub_unreachable_desc` | Cannot connect to Hub at {url}. Verify Wi-Fi network and firewall settings. | {url} पर हब से कनेक्ट नहीं हो सका। कृपया वाई-फ़ाई और फ़ायरवॉल जाँचें। |

---

## 11. Screen Wireframes

### Mobile Home Screen Wireframe (with Floating Stadium Navigation Bar)

```
+------------------------------------------+
|  OneBridge               [Connected ●]   |
|  (Subtle warm radial ambient glow top)   |
+------------------------------------------+
|                                          |
|            +------------------+          |
|            |                  |          |
|            |     (( ● ))      |          |
|            |    VOICE ORB     |          |
|            |   (Mic Outline)  |          |
|            |   "Tap to talk"  |          |
|            +------------------+          |
|                                          |
|  [ "Send SMS to Mom" ] [ "Lock PC" ]     |
|                                          |
|  +------------------------------------+  |
|  | Type a command...              [>] |  |
|  +------------------------------------+  |
|                                          |
|  RECENT ACTIVITY                         |
|  +------------------------------------+  |
|  | Incoming Call • Handled on Laptop  |  |
|  | WhatsApp • Replied from Laptop     |  |
|  +------------------------------------+  |
|                                          |
|  (Content scrollable with bottom padding)|
|                                          |
|   +------------------------------------+ |
|   |  ( ● Home ) [Devices] [Alerts] [=] | | <-- Floating Stadium Pill
|   +------------------------------------+ |     (16dp margin, 12dp bottom)
+------------------------------------------+
```

### Hard Confirmation Card Wireframe (SMS Read-Back)

```
+------------------------------------------+
|  CONFIRM OUTGOING SMS                    |
+------------------------------------------+
|  Recipient: Mom ••••• 4321               |
|                                          |
|  +------------------------------------+  |
|  | "I will be home by 8 PM"           |  |
|  +------------------------------------+  |
|                                          |
|  Spoken: "Send SMS to Mom (ending in     |
|  4321)? Say yes to confirm or cancel."   |
|                                          |
|  [  Cancel  ]         [  Send SMS  ]     |
|  (Secondary)          (Primary Caramel)  |
+------------------------------------------+
```

### Destination Mapping & Settings Placement (4-Tab Model)

The unified 4-tab model eliminates standalone overflow menus and keeps all features strictly structured:

1. **Tab 1: Home** (`BeruNavItem(label: 'Home', icon: Icons.mic_none)`)
   - Primary `BeruOrb` (72dp+ tap target), ambient caramel glow, state status text.
   - Text command bar with send CTA.
   - Quick voice suggestion chips.
   - Recent activity list with bottom content padding (`BeruFloatingNavBar.totalBottomPadding(context)`).

2. **Tab 2: Devices** (`BeruNavItem(label: 'Devices', icon: Icons.devices)`)
   - List of paired devices (Phone, PC, Tablet) with live connectivity badges (`online` / `offline`).
   - Cross-device action buttons: Lock PC, Ping Phone, Start Handover, Send File.
   - "Pair New Device" button (opens QR scanner / 6-digit code generator).

3. **Tab 3: Alerts** (`BeruNavItem(label: 'Alerts', icon: Icons.notifications, badgeCount: N)`)
   - Unified phone mirror: incoming call banners with remote answer/reject, mirrored Android notifications with inline reply.
   - Quick header action (gear icon) opening Notification allow-list & Phone permission manager.
   - Outbound SMS transmission status card with live safety counter summary (e.g. *"SMS Quota: 3 / 5 remaining this hour"*).

4. **Tab 4: Settings** (`BeruNavItem(label: 'Settings', icon: Icons.settings)`)
   - **Personalization & Privacy**: View and edit learned facts (`GET /personalization/facts`), user preferences, and sequence routines.
   - **Calls & SMS Settings**:
     - `call_show_number` toggle (default `false`): when disabled, all incoming and outgoing numbers are masked to last 4 digits only.
     - Call audio routing preference (Speakerphone vs Bluetooth headset).
     - Default international dialing prefix (`+91`).
   - **SMS Safety & Rate Limits**:
     - Hourly rate limit counter (X / 5 messages; `SMS_MAX_PER_HOUR = 5` in `hub/config.py`).
     - Daily rate limit counter (Y / 20 messages; `SMS_MAX_PER_DAY = 20` in `hub/config.py`).
     - Cooldown reset timer.
     - Blocked premium short codes list (`1860`, `1800`, `140`, `141`, `1900`, etc.).
   - **Hub Connection**: Server URL configuration, connection status, TLS certificates.
   - **Danger Zone**: Hard-confirmed "Delete Everything" action (`DELETE /personalization`).

### Desktop Shell Wireframe (with Floating Sidebar Panel)

```
+------------------------------------------------------------------------------------+
|  OneBridge Desktop                            [ Sanjay's Laptop ]   [ Connected ● ]|
+----------------+-------------------------------------------------------------------+
|                |                                                                   |
|  +----------+  |  COMMAND & STATUS                                                 |
|  | FLOATING |  |  +-------------------------------------------------------------+  |
|  | SIDEBAR  |  |  | > Type a command or press Ctrl+Shift+Space to speak...  [>] |  |
|  | PANEL    |  |  +-------------------------------------------------------------+  |
|  | (16px    |  |                                                                   |
|  |  margin) |  |  ONLINE DEVICES (2)                                               |
|  |          |  |  +-----------------------------+  +-----------------------------+ |
|  | (●)Voice |  |  | Realme RMX5032 (Phone)      |  | SanjayKumar (This PC)       | |
|  | [*]Devs  |  |  | Android • Battery: 85%      |  | Windows 11 • Host           | |
|  | [!]Alerts|  |  | [Lock] [Ping] [Settings]    |  | [Mute] [Disconnect]         | |
|  | [<]Files |  |  +-----------------------------+  +-----------------------------+ |
|  | [=]Prefs |  |                                                                   |
|  |          |  |  RECENT ALERTS (Phone)                                            |
|  |          |  |  +-------------------------------------------------------------+  |
|  |          |  |  | Messages • Mom (••••• 4321)                                 |  |
|  |          |  |  | "Are you coming home for dinner?"                           |  |
|  |          |  |  | [Reply: Yes, on my way!                                  ][>] |  |
|  +----------+  |  +-------------------------------------------------------------+  |
|                |                                                                   |
+----------------+-------------------------------------------------------------------+
```

---

## 12. Build Order for Stages 2–5

1. **Stage 2: Onboarding & Pairing**
   - Mobile: Multi-step onboarding wizard with OEM battery guides (ColorOS, MIUI, OneUI), network QR scanner, permission rationale cards.
   - Desktop: First-run pairing modal with QR code generation and LAN connection test.
2. **Stage 3: Mobile Experience (Voice Loop First)**
   - Wire push-to-talk voice orb with full 8-state machine, TalkBack accessibility, and ambient radial glow.
   - Wire native mic stream (`record` v5, BSD-3) and Android TTS (`flutter_tts` v4, MIT).
   - Implement bottom navigation using `BeruFloatingNavBar`: Home, Devices, Alerts, Settings.
   - Implement soft (3s countdown) and hard (`Mom ••••• 4321`) confirmation cards.
3. **Stage 4: Desktop Experience**
   - Implement floating sidebar panel shell (16px margin, collapsible, accessible focus navigation).
   - Implement Command bar + Global Hotkey floating overlay window (`Ctrl+Shift+Space` / `CommandOrControl+Shift+Space`).
   - Re-skin notification cards with inline reply, phone number redaction, and call overlay.
4. **Stage 5: Core Completeness**
   - File transfer UI (dropzone + SHA-256 verification progress).
   - Clipboard sync UI indicator & quick toggle.
   - Personalization & Privacy center integration (facts, habits, routines, `DELETE /personalization` full purge).

---

## 13. Screen Baselines & Verification Notes

- **Baseline Screenshots**: `docs/screens/baseline_old_ui_home_dark.png`, `docs/screens/baseline_old_ui_home_light.png`, and `docs/screens/baseline_old_ui_home_1.3x_keyboard.png` capture the initial pre-redesign baseline from the existing `onebridge_mobile/lib/main.dart` implementation prior to Stage 3 wiring of the new design system.
- **Golden Tests**: Golden tests for visual components are tagged with `@Tags(['golden'])`. CI runs on Linux and executes `flutter test --exclude-tags golden` to avoid false font rasterization differences across host OSes. Local regeneration command:
  ```bash
  cd onebridge_mobile && flutter test -t golden --update-goldens
  ```
