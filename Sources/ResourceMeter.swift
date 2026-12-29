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

    /// Where the memory is, as iOS counts it, in MB.
    static func split() -> String {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return "no split" }
        let parts: [(String, Double)] = [
            ("graphics", Double(info.ledger_tag_graphics_footprint)), ("video", Double(info.ledger_tag_media_footprint)),
            ("voice model", Double(info.ledger_tag_neural_footprint)), ("network", Double(info.ledger_tag_network_nonvolatile)),
            ("own", Double(info.internal)), ("packed", Double(info.compressed)),
        ]
        return parts.map { String(format: "%@ %.0f", $0.0, $0.1 / 1_048_576) }.joined(separator: ", ")
    }

    /// What is open that draws a lot, for the log: "lyrics", "video"…
    @MainActor static var open = Set<String>() { didSet { MemoryWatch.shared.open(open.sorted()) } }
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

/// Looks at the memory closely for the first seconds of a song on screen: iOS
/// closed the app for a jump to 3 GB that came and went within one. Only the
/// phone can say what it was, so the moment it climbs the log gets iOS's own
/// split (graphics, video, the voice model, the rest) and what had just happened.
final class MemoryWatch: @unchecked Sendable {
    static let shared = MemoryWatch()
    /// How often, for how long, and how far up is worth a line, in MB.
    static let every = 0.04, long = 5.0, high = 250.0
    private let lock = NSLock(), queue = DispatchQueue(label: "memory watch", qos: .userInitiated)
    private var began = Date.distantPast, first = 0.0, told = 0.0, steps: [String] = [], opened: [String] = []
    private var timer: DispatchSourceTimer?

    func open(_ now: [String]) { lock.withLock { opened = now } }

    /// A song began, with the app on screen.
    func songBegan(now: Date = Date()) {
        lock.withLock { began = now; first = ResourceUse.memoryMB(); told = first; steps = [] }
        queue.async { [self] in
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: Self.every, leeway: .milliseconds(10))
            timer.setEventHandler { [weak self] in self?.look() }
            self.timer = timer
            timer.resume()
        }
    }

    /// Something heavy happened: "video on", "52 lines of lyrics". Never names.
    func step(_ what: String, now: Date = Date()) {
        lock.withLock {
            let after = now.timeIntervalSince(began)
            guard after >= 0, after < Self.long, steps.count < 12 else { return }
            steps.append(String(format: "%@ at %.2f s", what, after))
        }
    }

    private func look() {
        let memory = ResourceUse.memoryMB(), now = Date()
        let line: String? = lock.withLock {
            let after = now.timeIntervalSince(began)
            guard after < Self.long else { return "" }
            guard Self.tells(memory, told: told) else { return nil }
            told = memory
            return String(format: "%.0f MB from %.0f, %.2f s into the song (", memory, first, after) + ResourceUse.split() + ")"
                + (opened.isEmpty ? "" : ", open: " + opened.joined(separator: ", ")) + (steps.isEmpty ? "" : "; " + steps.joined(separator: ", "))
        }
        guard let line else { return }
        if line.isEmpty { timer?.cancel(); timer = nil } else { DayLog.note("Memory climbs", line) }
    }

    /// Each step up of that much, not every look.
    static func tells(_ memory: Double, told: Double) -> Bool { memory > told + high }
}

/// Says in the log what was open, should memory climb.
struct OpenMark: View {
    let name: String
    var body: some View {
        Color.clear.allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { ResourceUse.open.insert(name) }.onDisappear { ResourceUse.open.remove(name) }
    }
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
