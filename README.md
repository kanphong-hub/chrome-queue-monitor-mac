# Queue Monitor for macOS — Delivery 1

A native macOS rewrite of the Windows `QueueMonitor.ps1`. This is **Delivery 1 of 6**:
the project scaffold, the CI build, the two-permission gate, and a live list of open
Chrome windows. No window control and no progress-bar reading yet — those are
Deliveries 2–6.

**Target machine:** MacBook Air 13-inch M3, 8 GB, macOS Tahoe 26.
Everything is sized for that: ~12 windows, one 13.6-inch screen.
It is not, and will not be, the 60-window build the Windows laptop runs.

---

## What Delivery 1 contains

| File | What it does |
|---|---|
| `QueueMonitor/Core/WindowFilter.swift` | Decides which window-server entries are real Chrome windows. Pure — this is what CI can actually prove. |
| `QueueMonitor/Core/WindowScanner.swift` | Polls **ScreenCaptureKit** once a second for the Chrome window list. |
| `QueueMonitor/Core/Permissions.swift` | Checks and requests Screen Recording + Accessibility. |
| `QueueMonitor/Core/ScreenGeometry.swift` | The single place that knows AppKit is y-up and CoreGraphics/Accessibility are y-down. |
| `QueueMonitor/Core/Settings.swift` | `settings.json` in Application Support, decoded key-by-key so an old file never resets everything. |
| `QueueMonitor/App/ContentView.swift` | Permission gate, window list, and a state strip that always says what the app is doing. |

**Why ScreenCaptureKit and not `CGWindowListCopyWindowInfo`:** the CGWindow list API is
deprecated from macOS 15, and ScreenCaptureKit is the sanctioned path on Tahoe for both
enumeration *and* the pixel capture Delivery 5+ will need. One API, one permission story.

---

## Step 1 — push it (on the Windows laptop)

1. Create an **empty public** repo at <https://github.com/new>: owner `kanphong-hub`,
   name `chrome-queue-monitor-mac`. Tick nothing else.
2. Double-click **`PUSH-TO-GITHUB.bat`**.
3. Watch <https://github.com/kanphong-hub/chrome-queue-monitor-mac/actions>.
   - **Green** → Artifacts → download `QueueMonitor-dmg`.
   - **Red** → Artifacts → download `build-log`, send the first error back.
     A red first build is normal and costs nothing.

For later fixes, double-click **`UPDATE-AND-PUSH.bat`** instead.

## Step 2 — install it (on the Mac)

1. Open `QueueMonitor.dmg`, drag **QueueMonitor** to Applications.
2. First launch: Gatekeeper blocks it (the app is ad-hoc signed, not notarized —
   no $99 Apple membership). Go to **System Settings → Privacy & Security → Open Anyway**.
3. The app opens on the **permission panel**.

## Step 3 — grant the two permissions

- **Screen Recording** — press *Grant…*, toggle **QueueMonitor** on.
  **Then quit the app with ⌘Q and open it again.** macOS does not apply this grant to a
  running process; this is macOS behaviour, not a bug.
- **Accessibility** — press *Grant…*, toggle **QueueMonitor** on. Takes effect immediately.
- Press **Recheck**.

---

## Acceptance checks — Delivery 1 is done when all five pass

Only you can run these. CI compiles the app and runs 27 unit tests; it cannot prove a
single one of the checks below, because Accessibility and Screen Recording can only be
granted by a human and the permission database is SIP-protected.

1. **Neither permission granted:** both rows show a red ✕, and each *Grant…* button
   opens System Settings at the right pane.
2. **Accessibility only:** the state strip shows `SCREEN REC OFF`, and the app stays on
   the permission panel rather than showing an empty list.
3. **Both granted, app restarted:** every open Chrome window appears with its **real
   title**, its size, and a `#id`.
4. **Live:** open a new Chrome window, or switch its tab — the list updates within
   about a second. Close one — it disappears.
5. **Nothing else leaks in:** Safari, Finder, Mail and Notes windows do **not** appear.

If check 3 shows windows but every title is blank, the state strip will say
`TITLES BLANK — RESTART THE APP`. That is the Screen Recording restart, not a bug.

Send back: whether it built, which of the five passed, and the exact Xcode/CI error
text for anything that failed.

---

## What is NOT in this delivery

Window raising, arranging, profile launching, the breakthrough alarm, and progress-bar
capture. Deliveries 2–6, in that order, each gated on the previous one passing its
checks on the real Mac.

Boundaries carried over from the Windows build and not up for negotiation: no
synthesized clicks across windows, no auto-pressing "Yes, I'm here", cooperative window
close only, and no automation-masking flags.
