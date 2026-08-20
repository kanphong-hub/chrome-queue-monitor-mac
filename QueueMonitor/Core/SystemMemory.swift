import Foundation
import Darwin

/// How much RAM is actually available right now.
///
/// This exists because of the machine, not because it is interesting: a
/// MacBook Air with 8 GB runs out long before the profile list does. Ten
/// responsive windows beat twenty that are swapping, so the launcher stops
/// when free memory falls below the floor rather than pushing on.
enum SystemMemory {

    static func physicalMegabytes() -> Int {
        Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024))
    }

    /// Raw page counts, or nil if the kernel call fails.
    static func pageCounts() -> (wired: UInt64, active: UInt64, compressed: UInt64,
                                 free: UInt64, inactive: UInt64, pageSize: UInt64)? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result: kern_return_t = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return (UInt64(stats.wire_count),
                UInt64(stats.active_count),
                UInt64(stats.compressor_page_count),
                UInt64(stats.free_count),
                UInt64(stats.inactive_count),
                UInt64(vm_kernel_page_size))
    }

    /// Physical RAM minus wired + active + compressed, in MB.
    ///
    /// The obvious formula — free + inactive + purgeable — is WRONG on macOS
    /// and dangerously so. `inactive_count` is dominated by the file cache and
    /// stays multiple gigabytes right up to the point the machine is swapping
    /// hard, so a floor built on it never fires: the launcher would happily
    /// open every profile onto a beachballing Mac. Compressed pages are the
    /// signal that actually moves under pressure, so they are counted as USED.
    ///
    /// Returns 0 if the kernel call fails, and callers treat 0 as "unknown, do
    /// not block" — a measurement that cannot be taken must never become a
    /// silent reason nothing launches.
    static func availableMegabytes() -> Int {
        guard let p = pageCounts() else { return 0 }
        let usedBytes = (p.wired + p.active + p.compressed) * p.pageSize
        let physical = ProcessInfo.processInfo.physicalMemory
        guard physical > usedBytes else { return 1 }   // never 0: 0 means "unknown"
        return Int((physical - usedBytes) / (1024 * 1024))
    }

    /// True when there is room for another window.
    /// `floorMB <= 0` disables the check; an unreadable measurement never blocks.
    static func hasHeadroom(floorMB: Int, availableMB: Int) -> Bool {
        if floorMB <= 0 { return true }
        if availableMB <= 0 { return true }
        return availableMB >= floorMB
    }

    /// Roughly how many more queue windows will fit before the floor stops the
    /// launcher. A window costs 120–230 MB; the pessimistic end is used, because
    /// over-promising here is how the machine ends up swapping.
    static func roomForMoreWindows(availableMB: Int, floorMB: Int, costMB: Int = 230) -> Int {
        max(0, (availableMB - max(0, floorMB)) / max(1, costMB))
    }
}
