import Foundation
import MetricKit

/// Why the app last closed by itself, as iOS tells it at a later launch:
/// a crash, a freeze, or too much memory (which leaves no crash file in the
/// phone's Analytics list). Kept on the phone only; Settings > Developer
/// shows it, with a way to share the report.
final class CrashNotes: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashNotes()
    static let key = "lastCloseReason"
    static var report: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("last-crash.json")
    }

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            let crash = payload.crashDiagnostics?.last, hang = payload.hangDiagnostics?.last
            guard crash != nil || hang != nil else { continue }
            let why = crash.map { "Crash" + ($0.terminationReason.map { ": \($0)" } ?? $0.signal.map { ": signal \($0)" } ?? "") } ?? "Freeze"
            note(why, at: payload.timeStampEnd)
            // One report is kept, the last; a huge one isn't worth the room.
            let report = payload.jsonRepresentation()
            if report.count < 5_000_000 { try? report.write(to: Self.report, options: .atomic) }
        }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            guard let exits = payload.applicationExitMetrics else { continue }
            let front = exits.foregroundExitData, back = exits.backgroundExitData
            let why = Self.reason(memory: front.cumulativeMemoryResourceLimitExitCount + back.cumulativeMemoryResourceLimitExitCount,
                                  frozen: front.cumulativeAppWatchdogExitCount + back.cumulativeAppWatchdogExitCount,
                                  cpu: back.cumulativeCPUResourceLimitExitCount)
            if let why { note(why, at: payload.timeStampEnd) }
        }
    }

    static func reason(memory: Int, frozen: Int, cpu: Int) -> String? {
        if memory > 0 { return "Closed by iOS: too much memory" }
        if frozen > 0 { return "Closed by iOS: frozen" }
        if cpu > 0 { return "Closed by iOS: too much work in the background" }
        return nil
    }

    private func note(_ why: String, at date: Date) {
        DayLog.note("iOS says about \(date.formatted(date: .abbreviated, time: .shortened))", String(why.prefix(160)))
        UserDefaults.standard.set("\(date.formatted(date: .abbreviated, time: .shortened)): \(String(why.prefix(160)))", forKey: Self.key)
    }
}
