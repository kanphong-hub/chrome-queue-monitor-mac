import SwiftUI

/// Screen 1: what to open, and where.
@MainActor
struct SetupView: View {
    @ObservedObject var model: MonitorModel

    var body: some View {
        HSplitView {
            profileList
                .frame(minWidth: 300)
            options
                .frame(minWidth: 320)
        }
    }

    // MARK: Profiles

    private var profileList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chrome profiles").font(.headline)
                Spacer()
                Text("\(model.selectedProfiles.count) selected")
                    .font(.caption).foregroundStyle(Color.secondary)
            }
            TextField("Search profiles", text: $model.profileSearch)
                .textFieldStyle(.roundedBorder)

            if model.profiles.isEmpty {
                emptyProfiles
            } else {
                List(model.filteredProfiles) { profile in
                    Toggle(isOn: binding(for: profile)) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(profile.name.isEmpty ? profile.directory : profile.name)
                            Text(profile.directory)
                                .font(.caption).foregroundStyle(Color.secondary)
                        }
                    }
                }
                .listStyle(.inset)
            }

            HStack {
                Button("Select all") { selectAllVisible(true) }
                Button("Clear") { selectAllVisible(false) }
                Spacer()
            }
            .font(.callout)
        }
        .padding(14)
    }

    private var emptyProfiles: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No Chrome profiles found").bold()
            Text("Queue Monitor reads Chrome's own profile list from "
                 + "~/Library/Application Support/Google/Chrome/Local State. "
                 + "If Chrome is installed but has never been opened on this Mac, open it once first.")
                .font(.callout).foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func binding(for profile: ChromeProfile) -> Binding<Bool> {
        Binding(
            get: { model.selectedProfiles.contains(profile.directory) },
            set: { on in
                if on { model.selectedProfiles.insert(profile.directory) }
                else { model.selectedProfiles.remove(profile.directory) }
            }
        )
    }

    private func selectAllVisible(_ on: Bool) {
        for profile in model.filteredProfiles {
            if on { model.selectedProfiles.insert(profile.directory) }
            else { model.selectedProfiles.remove(profile.directory) }
        }
    }

    // MARK: Options

    private var options: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Where to go").font(.headline)
                TextField("Queue URL", text: $model.settings.queueURL)
                    .textFieldStyle(.roundedBorder)

                Divider()
                Text("How to open").font(.headline)
                Toggle("Keep logins (off = every window opens in Incognito)",
                       isOn: $model.settings.keepLogins)

                HStack {
                    Text("Stop launching below")
                    TextField("", value: $model.settings.freeRamFloorMB, format: .number)
                        .frame(width: 70)
                        .textFieldStyle(.roundedBorder)
                    Text("MB free")
                }
                Text(memoryAdvice)
                    .font(.callout).foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()
                // Grouped so this ViewBuilder block stays under the 10-child
                // limit — the variadic buildBlock that lifts it is macOS 15+.
                Group {
                    Text("Start").font(.headline)
                    HStack {
                        Button("START") { model.startLaunch() }
                            .keyboardShortcut(.defaultAction)
                        Button("Watch windows I opened myself") { model.skipToDashboard() }
                    }
                    Text("Profiles open one at a time. Each new window is matched to the "
                         + "profile that had just been launched — that is how the dashboard "
                         + "knows which window is which.")
                        .font(.callout).foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var memoryAdvice: String {
        let total = SystemMemory.physicalMegabytes()
        return "This Mac has \(total) MB of RAM and about \(model.availableMB) MB available "
             + "right now. A queue window costs roughly 120–230 MB, so expect room for about "
             + "\(model.roomForMoreWindows) more before the floor stops the launcher. Turning "
             + "off Chrome extensions is the single biggest saving — they load once per profile."
    }
}

/// Screen 2: opening the profiles, one at a time.
@MainActor
struct LaunchingView: View {
    @ObservedObject var model: MonitorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.launchFinished ? "Finished opening profiles" : "Opening profiles")
                .font(.title3).bold()

            ProgressView(value: Double(model.launchAttempted),
                         total: Double(max(1, model.launchTotal))) {
                Text("\(model.launchAttempted) of \(model.launchTotal) tried · "
                     + "\(model.launchOpened) window\(model.launchOpened == 1 ? "" : "s") opened")
            }

            if let error = model.scanError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !model.launchProblems.isEmpty {
                problemBox
            }

            List(Array(model.launchLines.enumerated()), id: \.offset) { item in
                Text(item.element)
                    .font(.callout.monospaced())
                    .lineLimit(2)
            }
            .listStyle(.inset)

            HStack {
                if model.launchFinished {
                    Button("Continue to the dashboard") { model.continueToDashboard() }
                        .keyboardShortcut(.defaultAction)
                    Button("Back to setup") { model.backToSetup() }
                } else {
                    Text("Leave this window alone while it works. Each profile waits for its "
                         + "own window to appear before the next one starts.")
                        .font(.callout).foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Problems are shown on THIS screen and the screen does not advance past
    /// them on its own. An earlier version auto-advanced one millisecond after
    /// writing "STOPPED — only 900 MB available", so the only explanation the
    /// user would ever get was destroyed before it could be read.
    private var problemBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Read this before continuing", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.bold())
                .foregroundStyle(Color.orange)
            ForEach(Array(model.launchProblems.enumerated()), id: \.offset) { item in
                Text("• " + item.element)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }
}
