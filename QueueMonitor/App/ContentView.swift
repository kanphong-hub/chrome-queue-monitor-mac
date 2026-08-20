import SwiftUI

/// The shell: permission gate, the current phase, and a state strip that is
/// always visible.
@MainActor
struct ContentView: View {

    @StateObject private var model = MonitorModel()
    @State private var bypassGate = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            phaseBody(for: model.phase)
            Divider()
            StateStrip(model: model)
        }
        .frame(minWidth: 780, minHeight: 540)
        .onAppear { model.onAppear() }
        .onDisappear { model.onDisappear() }
    }

    @ViewBuilder
    private func phaseBody(for phase: AppPhase) -> some View {
        if !model.permissionsReady && !bypassGate {
            PermissionGate(model: model, bypass: $bypassGate)
        } else {
            switch phase {
            case .setup:     SetupView(model: model)
            case .launching: LaunchingView(model: model)
            case .dashboard: DashboardView(model: model)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Queue Monitor").font(.headline)
            if model.phase == .dashboard {
                Button("Setup") { model.backToSetup() }
                    .buttonStyle(.link)
            }
            Spacer()
            Button("Recheck permissions") { model.refreshPermissions() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

// MARK: - Permission gate

@MainActor
struct PermissionGate: View {
    @ObservedObject var model: MonitorModel
    @Binding var bypass: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Two permissions are needed").font(.title3).bold()
            Text("Queue Monitor cannot see or move another app's windows until you "
                 + "turn these on in System Settings → Privacy & Security.")
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)

            row(granted: model.hasScreenRecording,
                title: "Screen Recording",
                detail: "Reads each Chrome window's title — how a breakthrough is detected.") {
                Permissions.requestScreenRecording()
                Permissions.openScreenRecordingSettings()
            }

            row(granted: model.hasAccessibility,
                title: "Accessibility",
                detail: "Raises, moves, resizes and closes windows.") {
                Permissions.requestAccessibility()
                Permissions.openAccessibilitySettings()
            }

            Label("Screen Recording only takes effect after you QUIT the app (⌘Q) and "
                  + "open it again. That is macOS, not a bug. Then press Recheck.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Color.orange)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Recheck") { model.refreshPermissions() }
                    .keyboardShortcut(.defaultAction)
                Button("Continue anyway") { bypass = true }
                Spacer()
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func row(granted: Bool, title: String, detail: String,
                     grant: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Color.red)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.callout).foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted { Button("Grant…", action: grant) }
        }
    }
}

// MARK: - State strip

@MainActor
struct StateStrip: View {
    @ObservedObject var model: MonitorModel

    var body: some View {
        HStack(spacing: 7) {
            chip("\(model.windows.count) window\(model.windows.count == 1 ? "" : "s")", Color.blue)
            chip(model.hasScreenRecording ? "SCREEN REC ON" : "SCREEN REC OFF",
                 model.hasScreenRecording ? Color.green : Color.red)
            chip(model.hasAccessibility ? "ACCESSIBILITY ON" : "ACCESSIBILITY OFF",
                 model.hasAccessibility ? Color.green : Color.red)
            chip("\(model.availableMB) MB FREE",
                 model.availableMB > 0 && model.availableMB < model.settings.freeRamFloorMB
                    ? Color.orange : Color.secondary)
            if model.settings.keepLogins == false {
                chip("INCOGNITO", Color.purple)
            }
            if model.scanAgeSeconds >= 5 {
                chip("LIST \(model.scanAgeSeconds)s STALE", Color.orange)
            }
            Spacer()
            Text(model.statusMessage)
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}
