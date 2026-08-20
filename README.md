# Queue Monitor for macOS

A native macOS rewrite of the Windows `QueueMonitor.ps1`. Complete and ready to
install — **but never run once.** Nothing below has been tested on a Mac; CI proves
it compiles and that 96 unit tests pass, and that is all CI can ever prove for an
app whose real work needs two human-granted permissions.

**Built for:** MacBook Air 13-inch M3 (2024), 8 GB RAM, macOS Tahoe 26, one
1512 × 982-point screen. Every default is sized for that machine — about a dozen
windows, not the sixty the Windows laptop runs.

---

## What it does

1. **Setup** — pick Chrome profiles from Chrome's own list, set the queue URL,
   set a free-RAM floor, choose whether to keep logins or run Incognito.
2. **Launch** — opens the profiles **one at a time**, waiting for each window to
   appear so it knows which window belongs to which profile. Stops when free RAM
   drops below the floor.
3. **Dashboard** — a tile per window. Click a tile to bring that window forward.
   Five arrange modes (Grid, L→R, R→L, T→B, Both) with an overlap slider and
   paging. When a window's title stops matching the queue, its tile flashes green
   and the window is raised.

**Not included, on purpose:** progress-bar pixel reading. It is the highest-risk
piece (60 occluded ScreenCaptureKit captures a second is unproven) and it is
currently broken on the Windows build too. It comes after this one is proven.

**Boundaries carried over from Windows, not negotiable:** no synthesized clicks,
no auto-pressing "Yes, I'm here", cooperative window close only (it presses the
window's own red button, never kills Chrome), and no automation-masking flags.

---

## Step 1 — push it (Windows laptop)

Already pushed once. For this version, just double-click **`UPDATE-AND-PUSH.bat`**.

Watch <https://github.com/kanphong-hub/chrome-queue-monitor-mac/actions>.

- **Green** → open the run → Artifacts → download **`QueueMonitor-dmg`**.
- **Red** → Artifacts → download **`build-log`**, send me the first error.

## Step 2 — install (Mac)

1. Open `QueueMonitor.dmg`, drag **QueueMonitor** into Applications.
2. First launch, Gatekeeper blocks it — the app is ad-hoc signed, not notarized
   (no $99 Apple membership). **System Settings → Privacy & Security → Open Anyway.**

## Step 3 — the two permissions

- **Screen Recording** → *Grant…* → toggle QueueMonitor on → **quit with ⌘Q and
  reopen**. macOS does not apply this grant to a running process. This is macOS,
  not a bug.
- **Accessibility** → *Grant…* → toggle on. Takes effect immediately.
- Press **Recheck permissions**.

Without Screen Recording, every window title is blank. Without Accessibility,
nothing can be raised, moved or closed — and the app will say so in words rather
than doing nothing.

---

## Saturday runbook — 12 checks, in order

Do them in this order; each builds on the last. Note the check number and what
you saw for anything that fails.

**Permissions**

1. With neither granted, both rows show a red ✕ and each *Grant…* opens the right
   System Settings pane.
2. With both granted and the app restarted, the state strip reads
   `SCREEN REC ON` and `ACCESSIBILITY ON`.

**Setup**

3. The profile list shows your real Chrome profiles, sorted so *Profile 2* comes
   before *Profile 10*. Thai names are readable, not boxes.
4. The memory line names a plausible amount of free RAM and a sane number of
   windows. Compare it against Activity Monitor → Memory.

**Launch** — start with **three** profiles, not twelve.

5. Press START. Each profile opens one window and the log line reads
   `opened Profile N → window #1234`. **This is the check that matters most:**
   confirm profile 2 and profile 3 really opened *their own* profiles, not three
   copies of the first. (Chrome's `--profile-directory` is silently dropped by
   the wrong launch API — that exact bug shipped in Profile Maker.)
6. Set the RAM floor absurdly high (say 90000) and press START again. It must
   stop on the first profile and show an orange `STOPPED — only … MB available`
   box, and it must **not** jump to the dashboard on its own.

**Dashboard**

7. Each tile carries the right profile name. Click one — that window comes to the
   front.
8. Press **Arrange** in Grid. The windows tile the screen with no gaps and none
   escapes off an edge.
9. Switch to **R→L** and drag the overlap slider up. Windows should get *bigger*
   as overlap increases, the first window should sit against the right edge, and
   the first window should end up on top.
10. Open twelve windows. The page label should read `page 1/2` **before** you
    press Arrange, and ◀ ▶ should move between the two pages.

**Detection** — the whole point.

11. With three or more windows on the same page, the toolbar should show
    `Queue title: …` naming that page. Navigate ONE window somewhere else by
    hand: its tile turns green, `THROUGH` appears, and the window is raised.
12. Now navigate *most* of them away, so the majority is off the queue page. The
    windows still on the original page must **stay grey**. (Getting this wrong
    inverts the whole board mid-drop — it is the single worst bug this version
    fixes.)

**If something is wrong, send me `queue-log.txt`.** It is at
`~/Library/Application Support/QueueMonitor/queue-log.txt` — in Finder, press
⇧⌘G and paste that path. It records the refusals as well as the actions, so a
step that silently did nothing still leaves a line saying why.

---

## What CI proves, and what it does not

The 96 unit tests cover the layout arithmetic, breakthrough detection, the
settings format, the Chrome profile parser, the launch argument list, the memory
maths and the state machine. They run on every push.

They cannot prove a single thing about raising, moving, capturing or titling a
real window, because Accessibility and Screen Recording can only be granted by a
person and the permission database is SIP-protected. That is what the runbook
above is for.
