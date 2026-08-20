import SwiftUI
import Combine
import CoreGraphics

/// Screen 3: the live board. One tile per Chrome window, click a tile to raise
/// it, and the arrange controls along the top.
@MainActor
struct DashboardView: View {
    @ObservedObject var model: MonitorModel
    /// Drives the flash countdown — SwiftUI has no reason to redraw when a
    /// `Date` in a dictionary passes, so the tick provides one.
    @State private var tick = Date()

    private let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if !model.launchProblems.isEmpty {
                Label(model.launchProblems.joined(separator: "  ·  "),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
            if let error = model.scanError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
            tiles
        }
        .onReceive(ticker) { tick = $0 }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(ArrangeMode.allCases, id: \.self) { mode in
                    Button(mode.label) {
                        model.arrangeMode = mode
                        model.arrange()
                    }
                    .buttonStyle(.bordered)
                    .tint(model.arrangeMode == mode ? Color.accentColor : Color.secondary)
                }
                Divider().frame(height: 18)
                Button("Arrange") { model.arrange() }
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button("◀") { model.previousPage() }
                    .disabled(model.pageCount <= 1)
                Text(pageText)
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.secondary)
                Button("▶") { model.nextPage() }
                    .disabled(model.pageCount <= 1)
            }

            HStack(spacing: 10) {
                queueTitleChip
                Button("Re-learn") { model.relearnQueueTitle() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                Spacer()
            }

            HStack(spacing: 10) {
                Text("Overlap")
                Slider(value: $model.overlap, in: 0...0.9)
                    .frame(width: 200)
                    .disabled(model.arrangeMode == .grid)
                Text("\(Int(model.overlap * 100))%")
                    .font(.caption.monospaced())
                    .frame(width: 38, alignment: .leading)
                Text(model.arrangeMode == .grid
                     ? "Grid never overlaps — pick L→R, R→L, T→B or Both to use this."
                     : "More overlap means BIGGER windows: the same strip of screen spans fewer visible steps.")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    /// The learned queue title, shown permanently. When detection is silent
    /// this is the first thing to look at — "not learned yet" and "learned the
    /// wrong page" look identical from the outside otherwise.
    private var queueTitleChip: some View {
        Group {
            if let title = model.queueTitle {
                Text("Queue title: \(title)")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("Queue title not learned yet — needs \(BreakthroughDetector.minimumCrowd)+ windows showing the same page")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var pageText: String {
        "page \(model.page + 1)/\(max(1, model.pageCount))"
    }

    // MARK: Tiles

    private var tiles: some View {
        Group {
            if model.windows.isEmpty {
                VStack(spacing: 8) {
                    Text("No Chrome windows").font(.title3).foregroundStyle(Color.secondary)
                    Text("Open some from Setup, or open them yourself — the list refreshes about once a second.")
                        .font(.callout).foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                        ForEach(model.orderedWindows) { window in
                            TileView(model: model, window: window, now: tick)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }
}

/// One window's tile.
@MainActor
struct TileView: View {
    @ObservedObject var model: MonitorModel
    let window: ChromeWindow
    let now: Date

    private var isThrough: Bool { model.breakthroughs.contains(window.id) }
    private var isFlashing: Bool { model.isFlashing(window.id) }

    private var scale: CGFloat { CGFloat(model.settings.textScalePercent) / 100.0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(model.label(for: window))
                    .font(.system(size: 13 * scale, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isThrough {
                    Text("THROUGH")
                        .font(.system(size: 9 * scale, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.green.opacity(0.22), in: Capsule())
                        .foregroundStyle(Color.green)
                }
            }

            Text(window.hasTitle ? window.title : "(no title — Screen Recording not active)")
                .font(.system(size: 11 * scale))
                .foregroundStyle(window.hasTitle ? Color.secondary : Color.orange)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Text("#\(window.id)")
                    .font(.system(size: 9 * scale).monospaced())
                    .foregroundStyle(Color.secondary)
                Text(window.sizeText)
                    .font(.system(size: 9 * scale).monospaced())
                    .foregroundStyle(Color.secondary)
                Spacer()
                Button("Close") { model.close(window) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10 * scale))
                    .foregroundStyle(Color.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tileBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isThrough ? Color.green : Color.gray.opacity(0.25),
                              lineWidth: isThrough ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture { model.raise(window) }
        .help("Click to bring this window to the front")
    }

    private var tileBackground: Color {
        if isFlashing { return Color.green.opacity(0.30) }
        if isThrough  { return Color.green.opacity(0.12) }
        return Color.gray.opacity(0.08)
    }
}
