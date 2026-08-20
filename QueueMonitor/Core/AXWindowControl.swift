import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import Darwin

/// Moving, resizing, raising and closing other apps' windows through the
/// Accessibility API. Everything here needs the Accessibility grant and returns
/// `false`/`nil` without it — never a crash, never a silent success.
///
/// Coordinates are CoreGraphics/Accessibility: origin top-left of the primary
/// display, y increasing downward. That matches `SCWindow.frame`, so a frame
/// read from the scanner can be handed straight back here. It does NOT match
/// AppKit — see `ScreenGeometry`.
enum AXWindowControl {

    // MARK: Window id ↔ AX element

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    /// `_AXUIElementGetWindow` is the private-but-universal way to get a
    /// window's `CGWindowID` from its AX element — every macOS window manager
    /// uses it. It is resolved with `dlsym` rather than linked directly on
    /// purpose: if Apple ever removes the symbol, this returns nil and the
    /// frame-matching fallback below takes over. Linking it directly would turn
    /// the same event into an app that will not start at all.
    private static let getWindowID: GetWindowFn? = {
        guard let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2),
              let symbol = dlsym(defaultHandle, "_AXUIElementGetWindow")
        else { return nil }
        return unsafeBitCast(symbol, to: GetWindowFn.self)
    }()

    static var canResolveWindowIDsDirectly: Bool { getWindowID != nil }

    // MARK: Reading

    static func windows(forPID pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement]
        else { return [] }
        return list
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let fn = getWindowID else { return nil }
        var id: CGWindowID = 0
        guard fn(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    private static func axValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let raw = value,
              CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        // Bit-cast rather than `as!`: a conditional cast from CFTypeRef to a CF
        // type has bitten Swift before, and a wrong guess here would crash.
        return unsafeBitCast(raw, to: AXValue.self)
    }

    static func position(of element: AXUIElement) -> CGPoint? {
        guard let value = axValue(element, kAXPositionAttribute as String) else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    static func size(of element: AXUIElement) -> CGSize? {
        guard let value = axValue(element, kAXSizeAttribute as String) else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        guard let origin = position(of: element), let size = size(of: element) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    // MARK: Finding the element for a scanned window

    /// Tolerance when falling back to frame matching. Chrome reports its frame
    /// through two different subsystems and they can disagree by a point.
    static let frameMatchTolerance: CGFloat = 3

    static func matchesFrame(_ a: CGRect, _ b: CGRect,
                             tolerance: CGFloat = AXWindowControl.frameMatchTolerance) -> Bool {
        abs(a.origin.x - b.origin.x) <= tolerance &&
        abs(a.origin.y - b.origin.y) <= tolerance &&
        abs(a.size.width - b.size.width) <= tolerance &&
        abs(a.size.height - b.size.height) <= tolerance
    }

    static func element(for window: ChromeWindow) -> AXUIElement? {
        let candidates = windows(forPID: window.pid)
        guard !candidates.isEmpty else { return nil }

        for candidate in candidates where windowID(of: candidate) == window.id {
            return candidate
        }

        // Fallback: match on frame. Reliable in practice because the app sets
        // the frames itself, so no two windows share one — but ambiguous if
        // two windows genuinely overlap exactly, hence "first match wins" and
        // never a guess beyond that.
        for candidate in candidates {
            if let f = frame(of: candidate), matchesFrame(f, window.bounds) { return candidate }
        }
        return nil
    }

    // MARK: Acting

    @discardableResult
    static func setFrame(_ rect: CGRect, on element: AXUIElement) -> Bool {
        var origin = rect.origin
        var size = rect.size
        var ok = true

        // Size first, then position: moving a window that is still too large
        // for its destination lets macOS shove it back inside the screen, and
        // the position we asked for is quietly lost.
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            ok = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue) == .success && ok
        } else { ok = false }

        if let positionValue = AXValueCreate(.cgPoint, &origin) {
            ok = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, positionValue) == .success && ok
        } else { ok = false }

        // Chrome may clamp to its own minimum size; re-apply the size once so
        // the final geometry is as close as the app will allow.
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            _ = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
        }
        return ok
    }

    /// Bring a window to the front. Both halves are needed: `AXRaise` lifts the
    /// window within its app, `activate()` brings the app itself forward.
    @discardableResult
    static func raise(_ element: AXUIElement, pid: pid_t) -> Bool {
        let raised = AXUIElementPerformAction(element, kAXRaiseAction as CFString) == .success
        NSRunningApplication(processIdentifier: pid)?.activate()
        return raised
    }

    /// Lift a window above its siblings WITHOUT bringing the app forward.
    /// Used to restack an overlapping arrangement: calling `activate()` a dozen
    /// times in a row would fight the window server and flicker.
    @discardableResult
    static func raiseWithinApp(_ element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString) == .success
    }

    /// Cooperative close — presses the window's own red button, exactly as a
    /// person would. The process is never killed: force-quitting Chrome to shut
    /// one queue window would take every other window with it.
    @discardableResult
    static func close(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &value) == .success,
              let raw = value
        else { return false }
        let button = unsafeBitCast(raw, to: AXUIElement.self)
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }
}
