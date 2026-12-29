import Darwin
import SwiftUI

/// What the app is using right now: memory (as iOS counts it against the app's
/// limit) and CPU. Read by the resource tests through a tiny label that exists
/// only in the demo with `-meter`; never shown in normal use.
enum ResourceUse {
    /// Megabytes of memory iOS charges to the app (what gets an app closed when too high).
    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    /// The most it has been since the app opened, however short: a jump
    /// between two looks at `memoryMB` closes the app all the same.
    static func peakMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.ledger_phys_footprint_peak) / 1_048_576 : 0
    }

    /// What is open that draws a lot, for the log: "lyrics", "queue"…
    @MainActor static var open = Set<String>()
    @MainActor private static var told = 0.0
    /// Each second: a line in the log when memory went far above where it was.
    @MainActor static func noteJump() {
        let peak = peakMB()
        guard peak > 400, peak > told + 150 else { return }
        told = peak
        DayLog.note("Memory jumped", String(format: "to %.0f MB, now %.0f MB", peak, memoryMB()) + (open.isEmpty ? "" : ", open: " + open.sorted().joined(separator: ", ")))
    }

    /// CPU in use across the app's threads, in percent of one core.
    static func cpuPercent() -> Double {
        var threads: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &threads, &count) == KERN_SUCCESS, let threads else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threads)),
                          vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        }
        var total = 0.0
        for i in 0..<Int(count) {
            var info = thread_basic_info()
            var size = mach_msg_type_number_t(THREAD_INFO_MAX)
            let ok = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
                }
            }
            if ok == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 {
                total += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100
            }
        }
        return total
    }

    static let shown = Demo.on && ProcessInfo.processInfo.arguments.contains("-meter")
}

/// The test-only label: "memory 123.4 cpu 12.0".
struct ResourceMeter: View {
    var body: some View {
        if ResourceUse.shown {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Text(String(format: "memory %.1f cpu %.1f", ResourceUse.memoryMB(), ResourceUse.cpuPercent()))
                    .accessibilityValue(String(format: "%.1f", ResourceUse.peakMB()))
                    .font(.system(size: 6)).opacity(0.02)
                    .accessibilityIdentifier("resourceMeter")
            }
            .allowsHitTesting(false)
        }
    }
}
