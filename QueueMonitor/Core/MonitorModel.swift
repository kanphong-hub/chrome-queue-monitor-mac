import Foundation
import SwiftUI
import AppKit
import ApplicationServices
import CoreGraphics

/// Which screen the app is showing.
enum AppPhase: Equatable { case setup, launching, dashboard }

/// The whole application state and every action the UI can take.
///
/// One object, one actor, one place where the order of events is decided. The
/// Windows build's hardest bugs all came from state that lived in several
/// places at once — a pause flag one screen reset and another did not, a zoom
/// map keyed by a handle the OS had recycled. Everything mutable is here.
@MainActor
final class MonitorModel: ObservableObject {

    // MARK: Permissions
    @Published private(set) var hasAccessibility = false
    @Published private(set) var hasScreenRecording = false

    // MARK: Phase + setup
    @Published var phase: AppPhase = .setup
    @Published var settings: AppSettings
    @Published private(set) var profiles: [ChromeProfile] = []
    @Published var selectedProfiles: Set<String> = []
    @Published var profileSearch: String = ""

    // MARK: Launching
    /// How many profiles have been ATTEMPTED — drives the progress bar.
    @Published private(set) var launchAttempted = 0
    /// How many actually produced a window we could label. Never conflated with
    /// the above: a run where Chrome was missing must not report "12 of 12".
    @Published private(set) var launchOpened = 0
    @Published private(set) var launchTotal = 0
    @Published private(set) var launchLines: [String] = []
    @Published private(set) var launchFinished = false
    /// Lines the user must actually see — anything that STOPPED or FAILED.
    @Published private(set) var launchProblems: [String] = []

    // MARK: Live state
    @Published private(set) var windows: [ChromeWindow] = []
    @Published private(set) var scanError: String?
    @Published private(set) var scanAgeSeconds: Int = 0
    @Published private(set) var profileForWindow: [CGWindowID: String] = [:]
    @Published private(set) var breakthroughs: Set<CGWindowID> = []
    /// The queue title, learned once. Nil until a majority appears.
    @Published private(set) var queueTitle: String?
    @Published private(set) var availableMB = 0
    @Published var statusMessage: String = ""

    // MARK: Arrangement
    @Published var arrangeMode: ArrangeMode = .grid
    @Published var overlap: Double = 0
    @Published var page: Int = 0
    @Published private(set) var lastPlan = ArrangePlan()

    // MARK: Private state
    private let scanner = WindowScanner()
    private let store = SettingsStore()
    private var flashUntil: [CGWindowID: Date] = [:]
    /// pid recorded when a label was assigned. If a window id comes back under
    /// a DIFFERENT pid, macOS recycled the id and the label is a lie.
    private var labelPID: [CGWindowID: pid_t] = [:]
    /// When a labelled window vanished. Minimising a window or moving it to
    /// another Space takes it off the on-screen list; dropping its label the
    /// instant it disappears means it comes back as an anonymous "#4821".
    private var absentSince: [CGWindowID: Date] = [:]
    private var previousIDs: Set<CGWindowID> = []
    /// Ids that have shown the queue title at least once. A window can only
    /// break OUT of a queue it was seen IN.
    private var seenInQueue: Set<CGWindowID> = []
    private var memoryTick = 0
    /// Ticks once a second whatever the scanner is doing. Without it, a wedged
    /// poll publishes nothing, the state strip never redraws, and a frozen
    /// window list is indistinguishable from a quiet one.
    private var heartbeat: Timer?

    /// How long a window may be off-screen before its profile label is dropped.
    /// Long enough to cover a minimise, a Space switch or a full-screen toggle;
    /// short enough that a recycled id does not inherit a stale name.
    static let labelGraceSeconds: TimeInterval = 180

    init(settings: AppSettings? = nil) {
        let loaded = settings ?? SettingsStore().load()
        self.settings = loaded
        self.arrangeMode = ArrangeMode(rawValue: loaded.arrangeMode) ?? .grid
        self.overlap = Double(min(max(loaded.overlapPercent, 0), 90)) / 100.0
        self.selectedProfiles = Set(loaded.profileNames)
    }

    // MARK: - Lifecycle

    func onAppear() {
        refreshPermissions()
        profiles = ChromeProfileReader.load()
        availableMB = SystemMemory.availableMegabytes()
        scanner.onUpdate = { [weak self] result in self?.ingest(result) }
        scanner.start(interval: settings.pollIntervalSeconds)
        heartbeat?.invalidate()
        let beat = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.scanAgeSeconds = Int(self.scanner.secondsSinceLastScan ?? 0)
            }
        }
        RunLoop.main.add(beat, forMode: .common)
        heartbeat = beat
        log("app started — \(profiles.count) Chrome profiles, \(availableMB) MB available of \(SystemMemory.physicalMegabytes()) MB")
        if profiles.isEmpty {
            log("NOTE: no profiles found at \(ChromeProfileReader.defaultLocalStateURL().path)")
        }
        if !AXWindowControl.canResolveWindowIDsDirectly {
            log("NOTE: _AXUIElementGetWindow unavailable — falling back to frame matching")
        }
    }

    func onDisappear() {
        scanner.stop()
        heartbeat?.invalidate()
        heartbeat = nil
    }

    func refreshPermissions() {
        hasAccessibility = Permissions.hasAccessibility()
        hasScreenRecording = Permissions.hasScreenRecording()
    }

    var permissionsReady: Bool { hasAccessibility && hasScreenRecording }

    // MARK: - Settings

    func persist() {
        settings.arrangeMode = arrangeMode.rawValue
        settings.overlapPercent = Int((overlap * 100).rounded())
        settings.profileNames = profiles
            .map(\.directory)
            .filter { selectedProfiles.contains($0) }
        try? store.save(settings)
    }

    var filteredProfiles: [ChromeProfile] {
        let q = profileSearch.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return profiles }
        return profiles.filter {
            $0.directory.lowercased().contains(q) || $0.name.lowercased().contains(q)
        }
    }

    var roomForMoreWindows: Int {
        SystemMemory.roomForMoreWindows(availableMB: availableMB,
                                        floorMB: settings.freeRamFloorMB)
    }

    // MARK: - Launching

    func startLaunch() {
        let chosen = profiles.filter { selectedProfiles.contains($0.directory) }
        guard !chosen.isEmpty else {
            statusMessage = "Pick at least one profile first."
            return
        }
        persist()
        resetRunState()
        launchLines = []
        launchProblems = []
        launchAttempted = 0
        launchOpened = 0
        launchTotal = chosen.count
        launchFinished = false
        phase = .launching
        log("START — \(chosen.count) profiles, url \(settings.queueURL), keepLogins \(settings.keepLogins)")
        Task { await self.runLaunch(chosen) }
    }

    /// Skip launching and watch whatever Chrome windows are already open.
    func skipToDashboard() {
        resetRunState()
        enterDashboard()
        log("skipped launching — watching \(windows.count) existing windows")
    }

    /// Called from the Launching screen when the run stopped with problems the
    /// user needs to read first.
    func continueToDashboard() { enterDashboard() }

    private func runLaunch(_ chosen: [ChromeProfile]) async {
        // Profiles whose window has not arrived yet, oldest first. Chrome opens
        // windows in the order it was asked, so FIFO is the correct assignment —
        // and it is what stops one slow cold start relabelling every profile
        // after it by one position.
        var pending: [ChromeProfile] = []

        for profile in chosen {
            let free = SystemMemory.availableMegabytes()
            availableMB = free
            guard SystemMemory.hasHeadroom(floorMB: settings.freeRamFloorMB, availableMB: free) else {
                problem("STOPPED — only \(free) MB available, floor is \(settings.freeRamFloorMB) MB. "
                        + "\(launchOpened) of \(chosen.count) windows opened.")
                break
            }

            let snapshot = await WindowScanner.fetch()
            // If the window list cannot be read there is no point launching
            // twelve profiles and waiting ten seconds for each: every poll will
            // come back empty and the run takes three minutes to fail silently.
            if let error = snapshot.error {
                problem("STOPPED — \(error)")
                break
            }
            var known = Set(snapshot.windows.map(\.id))

            do {
                try ChromeLauncher.launch(profileDirectory: profile.directory,
                                          url: settings.queueURL,
                                          keepLogins: settings.keepLogins)
            } catch {
                problem("FAILED \(profile.directory) — \(error.localizedDescription)")
                launchAttempted += 1
                continue
            }
            launchAttempted += 1
            pending.append(profile)

            // A cold Chrome start on an 8 GB Air can take well over ten seconds,
            // so the FIRST profile is given much longer than the rest.
            let deadline = launchAttempted == 1 ? 60 : 40   // x 0.25 s
            for _ in 0..<deadline {
                try? await Task.sleep(nanoseconds: 250_000_000)
                let poll = await WindowScanner.fetch()
                claim(newWindows: poll.windows, known: &known, pending: &pending)
                if pending.isEmpty { break }
            }
            if !pending.isEmpty {
                append("\(profile.directory) — no window yet, still waiting "
                       + "(\(pending.count) outstanding)")
            }
        }

        // Drain: give late windows a last chance before giving up on them, so a
        // slow profile is labelled correctly rather than stealing the next
        // profile's window.
        if !pending.isEmpty {
            let snapshot = await WindowScanner.fetch()
            var known = Set(snapshot.windows.filter { profileForWindow[$0.id] != nil }.map(\.id))
            for _ in 0..<40 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                let poll = await WindowScanner.fetch()
                claim(newWindows: poll.windows, known: &known, pending: &pending)
                if pending.isEmpty { break }
            }
        }
        for profile in pending {
            problem("\(profile.directory) — Chrome never opened a window for it; "
                    + "its tile will be unlabelled")
        }

        append("launch finished — \(launchOpened) window(s) opened from \(launchAttempted) attempt(s) of \(chosen.count)")
        launchFinished = true

        if launchProblems.isEmpty {
            enterDashboard()
            statusMessage = "Opened \(launchOpened) of \(chosen.count)."
        }
        // Otherwise stay on the Launching screen: the problems are on it, and
        // auto-advancing would wipe the only explanation the user will ever get.
    }

    /// Assign any window we have not seen before to the oldest pending profile.
    private func claim(newWindows: [ChromeWindow],
                       known: inout Set<CGWindowID>,
                       pending: inout [ChromeProfile]) {
        for window in newWindows where !known.contains(window.id) {
            known.insert(window.id)
            guard !pending.isEmpty else {
                append("an extra window (#\(window.id)) appeared with no profile waiting for it")
                continue
            }
            let profile = pending.removeFirst()
            profileForWindow[window.id] = profile.directory
            labelPID[window.id] = window.pid
            launchOpened += 1
            append("opened \(profile.directory) → window #\(window.id)   (\(availableMB) MB available)")
        }
    }

    private func append(_ line: String) {
        launchLines.append(line)
        log(line)
    }

    private func problem(_ line: String) {
        launchProblems.append(line)
        append(line)
    }

    // MARK: - Dashboard

    /// Resets the state that belongs to ONE run.
    ///
    /// Deliberately NOT reset here: `launchLines` and `launchProblems` (the only
    /// record of what went wrong — clearing them is how a failed launch became
    /// invisible) and `profileForWindow` (the window→profile map is what the
    /// dashboard is for). Those are cleared by `resetRunState()`, which START
    /// calls before a new run.
    func enterDashboard() {
        breakthroughs = []
        seenInQueue = []
        queueTitle = nil
        flashUntil = [:]
        page = 0
        lastPlan = ArrangePlan()
        phase = .dashboard
    }

    /// Everything a NEW run must forget.
    private func resetRunState() {
        profileForWindow = [:]
        labelPID = [:]
        absentSince = [:]
        breakthroughs = []
        seenInQueue = []
        queueTitle = nil
        flashUntil = [:]
        page = 0
        lastPlan = ArrangePlan()
        statusMessage = ""
    }

    func backToSetup() {
        phase = .setup
        statusMessage = ""
    }

    /// Forget the learned queue title and learn it again from the next poll.
    /// Needed when the fleet is restarted on a different page, or when the first
    /// majority was learned while windows were still loading.
    func relearnQueueTitle() {
        queueTitle = nil
        seenInQueue = []
        breakthroughs = []
        statusMessage = "Re-learning the queue title from the next poll."
        log("queue title cleared by the user — will re-learn")
    }

    /// The windows we are watching, in a stable order: labelled profiles in the
    /// order they were chosen, then anything opened by hand.
    var orderedWindows: [ChromeWindow] {
        let order = settings.profileNames
        return windows.sorted { a, b in
            let ai = profileForWindow[a.id].flatMap { order.firstIndex(of: $0) } ?? Int.max
            let bi = profileForWindow[b.id].flatMap { order.firstIndex(of: $0) } ?? Int.max
            if ai != bi { return ai < bi }
            return a.id < b.id
        }
    }

    func label(for window: ChromeWindow) -> String {
        guard let dir = profileForWindow[window.id] else { return "#\(window.id)" }
        let name = profiles.first { $0.directory == dir }?.name ?? ""
        return name.isEmpty ? dir : name
    }

    func isFlashing(_ id: CGWindowID) -> Bool {
        guard let until = flashUntil[id] else { return false }
        return until > Date()
    }

    /// Live page count, derived from the CURRENT window list — not from the last
    /// arrangement. Reading it off `lastPlan` meant the controls said "page 1/1"
    /// for twelve windows until the first Arrange, and kept offering a page 2
    /// after five windows were closed.
    var pageCount: Int {
        let perPage = max(1, WindowArranger.capacity(area: ScreenGeometry.primaryWorkArea()).perPage)
        return max(1, Int(ceil(Double(max(1, orderedWindows.count)) / Double(perPage))))
    }

    // MARK: - Actions

    func raise(_ window: ChromeWindow) {
        guard hasAccessibility else {
            statusMessage = "Accessibility is not granted — cannot raise windows."
            log("REFUSED raise #\(window.id): Accessibility not granted")
            return
        }
        guard let element = AXWindowControl.element(for: window) else {
            statusMessage = "Could not find \(label(for: window)) through Accessibility."
            log("REFUSED raise #\(window.id): no AX element matched")
            return
        }
        if AXWindowControl.raise(element, pid: window.pid) {
            statusMessage = "Raised \(label(for: window))"
        } else {
            statusMessage = "Chrome would not bring \(label(for: window)) forward."
            log("FAILED raise #\(window.id): AXRaise returned an error")
        }
    }

    func close(_ window: ChromeWindow) {
        guard hasAccessibility else {
            statusMessage = "Accessibility is not granted — cannot close windows."
            log("REFUSED close #\(window.id): Accessibility not granted")
            return
        }
        guard let element = AXWindowControl.element(for: window) else {
            statusMessage = "Could not find \(label(for: window)) through Accessibility."
            log("REFUSED close #\(window.id): no AX element matched")
            return
        }
        // Cooperative only — presses the window's own red button.
        if AXWindowControl.close(element) {
            statusMessage = "Closed \(label(for: window))"
            log("closed \(label(for: window)) (#\(window.id))")
        } else {
            statusMessage = "Chrome refused to close \(label(for: window))."
            log("FAILED close #\(window.id): AX press on the close button failed")
        }
    }

    func arrange() {
        guard hasAccessibility else {
            statusMessage = "Accessibility is not granted — cannot move windows."
            log("REFUSED arrange: Accessibility not granted")
            return
        }
        let area = ScreenGeometry.primaryWorkArea()
        guard area.width > 0, area.height > 0 else {
            statusMessage = "Could not read the screen size."
            log("REFUSED arrange: primary work area is empty")
            return
        }
        // Snapshot ONCE. Reading `orderedWindows` again inside the loop would
        // let a poll land mid-arrange and shift every index under us.
        let list = orderedWindows
        guard !list.isEmpty else {
            statusMessage = "No Chrome windows to arrange."
            return
        }

        let plan = WindowArranger.plan(count: list.count,
                                       area: area,
                                       mode: arrangeMode,
                                       overlap: overlap,
                                       page: page)
        lastPlan = plan
        page = plan.page

        let start = plan.page * plan.perPage
        var moved = 0, failed = 0, missing = 0
        var placed: [AXUIElement] = []

        for (offset, frame) in plan.frames.enumerated() {
            let index = start + offset
            guard index < list.count else { break }
            let window = list[index]
            guard let element = AXWindowControl.element(for: window) else {
                missing += 1
                continue
            }
            if AXWindowControl.setFrame(frame, on: element) { moved += 1 } else { failed += 1 }
            placed.append(element)
        }

        // Restack so the FIRST window on the page ends on top — raise in
        // reverse, last one raised wins. This runs for EVERY mode including
        // grid: with more windows than fit a page, the off-page windows are
        // still in front and a grid that is completely hidden behind them looks
        // exactly like an Arrange button that does nothing.
        for element in placed.reversed() {
            AXWindowControl.raiseWithinApp(element)
        }

        var summary = "\(arrangeMode.label) · page \(plan.page + 1) of \(plan.pageCount) · \(moved) moved"
        if failed > 0 { summary += ", \(failed) refused" }
        if missing > 0 { summary += ", \(missing) not found" }
        if list.count > plan.perPage {
            summary += " · \(list.count - plan.frames.count) on other pages"
        }
        statusMessage = summary
        log("arrange \(arrangeMode.rawValue) overlap \(Int(overlap * 100))% "
            + "page \(plan.page + 1)/\(plan.pageCount) grid \(plan.columns)x\(plan.rows): "
            + "\(moved) moved, \(failed) refused, \(missing) not found, \(list.count) windows total")
        persist()
    }

    func nextPage() {
        page = (page + 1) % max(1, pageCount)
        arrange()
    }

    func previousPage() {
        let total = max(1, pageCount)
        page = (page - 1 + total) % total
        arrange()
    }

    // MARK: - Polling

    private func ingest(_ result: ScanResult) {
        windows = result.windows
        scanError = result.error
        scanAgeSeconds = Int(scanner.secondsSinceLastScan ?? 0)

        let now = Date()
        let live = Set(result.windows.map(\.id))
        let pidByID = Dictionary(result.windows.map { ($0.id, $0.pid) },
                                 uniquingKeysWith: { first, _ in first })

        // A window that vanished may be minimised or on another Space, not
        // closed — so its label is kept for a grace period rather than dropped
        // on the first poll that misses it.
        for id in previousIDs.subtracting(live) where absentSince[id] == nil {
            absentSince[id] = now
        }
        for id in live {
            if let since = absentSince[id] {
                if now.timeIntervalSince(since) > MonitorModel.labelGraceSeconds {
                    forget(id)
                }
                absentSince[id] = nil
            }
            // macOS recycles window ids. If an id comes back under a different
            // process, it is a different window and the old label is a lie.
            if let recorded = labelPID[id], let current = pidByID[id], recorded != current {
                log("window #\(id) reappeared under pid \(current) (was \(recorded)) — label dropped")
                forget(id)
            }
        }
        let expired = absentSince
            .filter { now.timeIntervalSince($0.value) > MonitorModel.labelGraceSeconds }
            .map(\.key)
        for id in expired {
            forget(id)
            absentSince[id] = nil
        }
        previousIDs = live
        flashUntil = flashUntil.filter { $0.value > now }

        if page >= pageCount { page = max(0, pageCount - 1) }

        memoryTick += 1
        if memoryTick % 10 == 0 { availableMB = SystemMemory.availableMegabytes() }

        guard phase == .dashboard else { return }

        // Learn the queue title ONCE. See BreakthroughDetector for why this is
        // latched rather than recomputed each poll.
        if queueTitle == nil, let learned = BreakthroughDetector.crowdTitle(result.windows.map(\.title)) {
            queueTitle = learned
            log("queue title learned: \(learned)")
        }

        seenInQueue.formUnion(BreakthroughDetector.idsShowingQueueTitle(result.windows,
                                                                       queueTitle: queueTitle))
        seenInQueue = seenInQueue.intersection(live)

        let current = BreakthroughDetector.breakthroughIDs(from: result.windows,
                                                           queueTitle: queueTitle,
                                                           seenInQueue: seenInQueue)
        let fresh = current.subtracting(breakthroughs)
        breakthroughs = current

        for id in fresh {
            guard let window = result.windows.first(where: { $0.id == id }) else { continue }
            flashUntil[id] = now.addingTimeInterval(4)
            log("THROUGH — \(label(for: window)) — \(window.title)")
            statusMessage = "\(label(for: window)) is through."
            raiseOnBreakthrough(window)
        }
    }

    /// Raising on a breakthrough is the whole point of the app, so every way it
    /// can fail says so out loud rather than leaving a green tile and a screen
    /// that never moved.
    private func raiseOnBreakthrough(_ window: ChromeWindow) {
        guard hasAccessibility else {
            statusMessage = "\(label(for: window)) is through — but Accessibility is off, so it was not raised."
            log("REFUSED auto-raise #\(window.id): Accessibility not granted")
            return
        }
        guard let element = AXWindowControl.element(for: window) else {
            statusMessage = "\(label(for: window)) is through — but it could not be found to raise."
            log("FAILED auto-raise #\(window.id): no AX element matched")
            return
        }
        if !AXWindowControl.raise(element, pid: window.pid) {
            log("FAILED auto-raise #\(window.id): AXRaise returned an error")
        }
    }

    private func forget(_ id: CGWindowID) {
        profileForWindow[id] = nil
        labelPID[id] = nil
        flashUntil[id] = nil
        seenInQueue.remove(id)
        breakthroughs.remove(id)
    }

    func log(_ message: String) { AppLog.shared.write(message) }

    // MARK: - Test seams
    //
    // Deliberately NOT wrapped in a Debug-only conditional: the test target
    // happens to be excluded from the Release build today, and if that ever
    // changes, a Debug-only seam turns into six compile errors for no benefit.
    // They are four lines and touch nothing at runtime.
    func _testIngest(_ result: ScanResult) { ingest(result) }
    func _testAssignLabel(_ profile: String, to id: CGWindowID, pid: pid_t) {
        profileForWindow[id] = profile
        labelPID[id] = pid
    }
    func _testSetProfiles(_ list: [ChromeProfile]) { profiles = list }
    var _testSeenInQueue: Set<CGWindowID> { seenInQueue }
}
