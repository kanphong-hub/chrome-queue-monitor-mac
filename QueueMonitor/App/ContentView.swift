import SwiftUI

/// Delivery 1 UI: a permission gate, a live Chrome window list, and a state
/// strip that always says what the app is actually doing.
///
/// The state strip is not decoration. On the Windows build a whole feature sat
/// dark for weeks because a gate was closed and nothing on screen said so. Any
/// condition that can stop the app working gets a visible chip.
@MainActor
struct ContentView: View {

    @StateObject private var scanner = WindowScanner()
    @State private var hasAX = false
    @State private var hasSR = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                if hasAX && hasSR {
                    windowList
                } else {
                    permissionPanel
                }
            }
            Divider()
            stateStrip
        }
        .frame(minWidth: 520, minHeight: 400)
        .onAppear {
            refreshPermissions()
            scanner.start()
        }
        .onDisappear { scanner.stop() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Text("Queue Monitor").font(.headline)
            Text("Delivery 1 — window list")
                .font(.caption)
                .foregroundStyle(Color.secondary)
            Spacer()
            Button("Recheck") {
                refreshPermissions()
                scanner.scan()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: Permission gate

    private var permissionPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Two permissions are needed")
                .font(.title3).bold()

            Text("Queue Monitor cannot see another app's windows until you turn "
                 + "these on in System Settings → Privacy & Security.")
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)

            permissionRow(
                granted: hasSR,
                title: "Screen Recording",
                detail: "Reads each Chrome window's title — how a breakthrough is detected."
            ) {
                Permissions.requestScreenRecording()
                Permissions.openScreenRecordingSettings()
            }

            permissionRow(
                granted: hasAX,
                title: "Accessibility",
                detail: "Raises, moves and resizes windows. Used from Delivery 2."
            ) {
                Permissions.requestAccessibility()
                Permissions.openAccessibilitySettings()
            }

            Label("Screen Recording only takes effect after you QUIT the app "
                  + "(⌘Q) and open it again. Then press Recheck.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Color.orange)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func permissionRow(granted: Bool,
                               title: String,
                               detail: String,
                               grant: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Color.red)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted {
                Button("Grant…", action: grant)
            }
        }
    }

    // MARK: Window list

    private var windowList: some View {
        VStack(spacing: 0) {
            if let error = scanner.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }

            if scanner.windows.isEmpty {
                VStack(spacing: 8) {
                    Text("No Chrome windows found")
                        .font(.title3)
                        .foregroundStyle(Color.secondary)
                    Text("Open Chrome — the list refreshes about once a second.")
                        .font(.callout)
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(scanner.windows) { w in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(w.hasTitle ? w.title : "(no title — Screen Recording not active yet)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(w.hasTitle ? Color.primary : Color.secondary)
                        Spacer(minLength: 12)
                        Text(w.sizeText)
                            .font(.caption.monospaced())
                            .foregroundStyle(Color.secondary)
                        Text("#\(w.id)")
                            .font(.caption.monospaced())
                            .foregroundStyle(Color.secondary)
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    // MARK: State strip — always visible, never lies

    private var stateStrip: some View {
        HStack(spacing: 8) {
            chip("\(scanner.windows.count) window\(scanner.windows.count == 1 ? "" : "s")",
                 color: Color.blue)
            chip(hasSR ? "SCREEN REC ON" : "SCREEN REC OFF",
                 color: hasSR ? Color.green : Color.red)
            chip(hasAX ? "ACCESSIBILITY ON" : "ACCESSIBILITY OFF",
                 color: hasAX ? Color.green : Color.red)
            if hasSR && !scanner.windows.isEmpty && !scanner.titlesVisible {
                chip("TITLES BLANK — RESTART THE APP", color: Color.orange)
            }
            Spacer()
            Text(lastScanText)
                .font(.caption.monospaced())
                .foregroundStyle(Color.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }

    private var lastScanText: String {
        guard let d = scanner.lastScan else { return "not scanned yet" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return "last scan \(f.string(from: d))"
    }

    private func refreshPermissions() {
        hasAX = Permissions.hasAccessibility()
        hasSR = Permissions.hasScreenRecording()
    }
}
