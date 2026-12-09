import Foundation
import Darwin

/// Checks the device and process for states that make a banking app easier
/// to inspect or tamper with. Read once at launch; the app warns, the user decides.
///
/// iOS has no public API for the Settings "Developer Mode" switch, so what we
/// can see is its effect: a debugger (Xcode, lldb, a hooking tool) attached
/// to this process.
public struct SecurityMonitor: Sendable {
    public enum Risk: Hashable, Sendable {
        /// A debugger is attached to Kosh right now.
        case debuggerAttached
    }

    private let isDebuggerAttached: @Sendable () -> Bool

    /// Pass a closure in tests; the default asks the kernel.
    public init(isDebuggerAttached: @escaping @Sendable () -> Bool = SecurityMonitor.processIsTraced) {
        self.isDebuggerAttached = isDebuggerAttached
    }

    public func currentRisks() -> Set<Risk> {
        var risks: Set<Risk> = []
        if isDebuggerAttached() { risks.insert(.debuggerAttached) }
        return risks
    }

    /// True when the kernel marks this process as traced (`P_TRACED`),
    /// which is what attaching a debugger does.
    @Sendable
    public static func processIsTraced() -> Bool {
        var info = kinfo_proc()
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return false }
        return (info.kp_proc.p_flag & P_TRACED) != 0
    }
}
