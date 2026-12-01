import AppKit
import WebKit

/// Keeps the toolbar's memory label up to date (only while it's switched on).
@MainActor
final class MemoryReadout {
    static let didToggle = Notification.Name("MyBrowserMemoryReadoutToggled")
    private static let tabsChanged = Notification.Name("MyBrowserTabsChanged")

    /// Something changed in the tabs (opened, closed, loaded, unloaded…): every window's number updates.
    static func tabsDidChange() {
        NotificationCenter.default.post(name: tabsChanged, object: nil)
    }
    private var timer: Timer?
    private var refreshPending = false
    private let label: NSTextField
    private let pages: () -> [WKWebView]

    init(label: NSTextField, pages: @escaping () -> [WKWebView]) {
        self.label = label
        self.pages = pages
        NotificationCenter.default.addObserver(forName: Self.tabsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshSoon() }
        }
    }

    func update() {
        timer?.invalidate()
        timer = nil
        label.isHidden = !Preferences.showsMemory
        guard Preferences.showsMemory else { return }
        refresh()
        // Every few seconds, and straight after any tab change. Reading the numbers costs almost nothing.
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 1
    }

    /// Updates the number a couple of seconds after a tab change (once the page has loaded).
    func refreshSoon() {
        guard Preferences.showsMemory, !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshPending = false
            self?.refresh()
        }
    }

    private func refresh() {
        let app = MemoryUse.appMegabytes()
        let views = pages()
        // Several tabs can share one page process (e.g. Google Docs tabs): count each process once.
        let pids = Set(views.compactMap(MemoryUse.processID))
        let pageSizes = pids.compactMap(MemoryUse.megabytes(ofProcess:))
        if !pids.isEmpty, pageSizes.count == pids.count {
            label.stringValue = "\(app + pageSizes.reduce(0, +)) MB"
            label.toolTip = "Browser: \(app) MB + \(views.count) open tab\(views.count == 1 ? "" : "s") in \(pids.count) page process\(pids.count == 1 ? "" : "es"): \(pageSizes.reduce(0, +)) MB (unloaded tabs use none). Click to free up memory."
        } else {
            label.stringValue = "\(app) MB · \(views.count) loaded"
            label.toolTip = "Memory used by the browser app itself, and how many tabs are loaded (unloaded tabs use none). macOS doesn't let the app measure each page's own WebKit process. Click to free up memory."
        }
    }
}

/// The optional memory readout (Settings → Show memory use).
enum MemoryUse {
    /// Hands memory the browser has finished with back to macOS. (Freed memory otherwise stays
    /// reserved for later, so the number only ever went up.)
    static func releaseFreed() {
        malloc_zone_pressure_relief(nil, 0)
    }

    /// How much memory this app itself is using, in megabytes (the same number Activity Monitor shows).
    static func appMegabytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }

    /// Memory used by one web page's separate WebKit process, if macOS lets us see it.
    static func processID(_ webView: WKWebView) -> Int32? {
        guard webView.responds(to: NSSelectorFromString("_webProcessIdentifier")),
              let pid = webView.value(forKey: "_webProcessIdentifier") as? Int32, pid > 0 else { return nil }
        return pid
    }

    static func megabytes(ofProcess pid: Int32) -> Int? {
        var usage = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? Int(usage.ri_phys_footprint / 1_048_576) : nil
    }

    /// Total CPU time a process has used so far, in seconds.
    static func cpuSeconds(ofProcess pid: Int32) -> Double? {
        var usage = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard ok == 0 else { return nil }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let ticks = Double(usage.ri_user_time + usage.ri_system_time)
        return ticks * Double(base.numer) / Double(max(base.denom, 1)) / 1_000_000_000
    }

    /// One page process and the tabs drawing from it.
    struct Usage {
        let pid: Int32
        let tabs: [Tab]
        let megabytes: Int
        let cpuPercent: Int
    }

    /// Measures every loaded tab's process over one second (memory, and how hard it's working),
    /// heaviest first.
    @MainActor
    static func measure(_ tabs: [Tab], completion: @escaping @MainActor ([Usage]) -> Void) {
        var byPID: [Int32: [Tab]] = [:]
        for tab in tabs {
            guard let view = tab.webView, let pid = processID(view) else { continue }
            byPID[pid, default: []].append(tab)
        }
        let start = byPID.keys.reduce(into: [Int32: Double]()) { $0[$1] = cpuSeconds(ofProcess: $1) }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let result = byPID.compactMap { pid, tabs -> Usage? in
                guard let mb = megabytes(ofProcess: pid) else { return nil }
                let used = (cpuSeconds(ofProcess: pid) ?? 0) - (start[pid] ?? 0)
                return Usage(pid: pid, tabs: tabs, megabytes: mb, cpuPercent: max(0, Int((used * 100).rounded())))
            }
            completion(result.sorted { ($0.cpuPercent >= 20 ? 1 : 0, $0.megabytes) > ($1.cpuPercent >= 20 ? 1 : 0, $1.megabytes) })
        }
    }

}
