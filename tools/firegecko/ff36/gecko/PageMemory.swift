// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Darwin
import Foundation

/// Gives Gecko's processes the memory they need, and notes in the diagnostic
/// journal what they held when they died.
///
/// Pages are loaded in an app extension, drawn in another. Before iOS 15 they
/// get an extension's limit: 121 MB on an iPhone 5s, where iOS killed every
/// heavy page (BlaBlaCar, at 111 to 120 MB): a white flash, the page again,
/// then a white page. The limit is raised to a share of the device's memory,
/// not removed: it is a soft one, past which iOS picks them first when memory
/// runs short, before FireGecko itself.
@MainActor
final class PageMemory: NSObject {
    static let shared = PageMemory()

    private struct Use { var kind: String; var last = 0, highest = 0, limit = "?", raiseNoted = false, started = Date() }
    private typealias Usage = @convention(c) (Int32, Int32, UnsafeMutableRawPointer) -> Int32
    private typealias Control = @convention(c) (UInt32, Int32, UInt32, UnsafeMutableRawPointer, Int) -> Int32

    private var pages: [Int32: Use] = [:]
    private var timer: Timer?
    // In libSystem, but not in the iOS SDK.
    private let usage: Usage? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "proc_pid_rusage")
        .map { unsafeBitCast($0, to: Usage.self) }
    private let control: Control? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "memorystatus_control")
        .map { unsafeBitCast($0, to: Control.self) }

    func start() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(childStarted(_:)),
            name: Notification.Name("GeckoRuntime.ChildProcessDidStart"), object: nil)
    }

    // Posted from any thread.
    @objc nonisolated private func childStarted(_ notification: Notification) {
        guard let pid = (notification.userInfo?["pid"] as? NSNumber)?.int32Value, pid > 0,
              let kind = (notification.userInfo?["processType"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              ["tab", "gpu"].contains(kind) else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { PageMemory.shared.watch(pid, kind) }
        }
    }

    private func watch(_ pid: Int32, _ kind: String) {
        pages[pid] = Use(kind: kind)
        raiseLimit(pid, kind)
        // More than one start in a session: the previous one died, and nothing
        // could be drawn meanwhile.
        if kind == "gpu" { GeckoDiagnostics.log("memory", "gpu process \(pid) started") }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(sample),
                                     userInfo: nil, repeats: true)
    }

    @objc private func sample() {
        for (pid, use) in pages {
            if let megabytes = footprint(pid) {
                pages[pid]?.last = megabytes
                // iOS may set its own again when the app comes back.
                raiseLimit(pid, use.kind)
                pages[pid]?.limit = limit(pid).map { "\($0.active)/\($0.inactive)" } ?? "?"
                pages[pid]?.highest = max(use.highest, megabytes)
            } else {
                pages[pid] = nil
                let seconds = Int(Date().timeIntervalSince(use.started))
                GeckoDiagnostics.log("memory", "\(use.kind == "gpu" ? "gpu" : "page") process \(pid) gone after \(seconds) s: \(use.last) MB "
                    + "(highest \(use.highest), limit \(use.limit)), app \(footprint(getpid()) ?? 0) MB, "
                    + "device \(ProcessInfo.processInfo.physicalMemory / 1_048_576) MB")
            }
        }
        if pages.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    /// The limits of a process, in MB, in front and in the background.
    private func limit(_ pid: Int32) -> (active: Int32, inactive: Int32)? {
        guard let control else { return nil }
        // MEMORYSTATUS_CMD_GET_MEMLIMIT_PROPERTIES: active limit, attributes,
        // inactive limit, attributes (32 bits each).
        var values: [Int32] = [0, 0, 0, 0]
        let result = values.withUnsafeMutableBytes { control(8, pid, 0, $0.baseAddress!, $0.count) }
        return result == 0 ? (values[0], values[2]) : nil
    }

    private func raiseLimit(_ pid: Int32, _ kind: String) {
        guard let control, let current = limit(pid), current.active > 0 else { return }
        let device = Double(ProcessInfo.processInfo.physicalMemory / 1_048_576)
        let wanted = Int32(device * (kind == "gpu" ? 0.2 : 0.36))
        guard current.active < wanted else { return }
        // MEMORYSTATUS_CMD_SET_MEMLIMIT_PROPERTIES, same layout; attributes 0:
        // not fatal by itself.
        var values: [Int32] = [wanted, 0, current.inactive > 0 ? max(wanted, current.inactive) : current.inactive, 0]
        let result = values.withUnsafeMutableBytes { control(7, pid, 0, $0.baseAddress!, $0.count) }
        let code = errno
        guard pages[pid]?.raiseNoted == false else { return }
        pages[pid]?.raiseNoted = true
        GeckoDiagnostics.log("memory", "\(kind) process \(pid): limit \(current.active) MB, "
            + (result == 0 ? "now \(limit(pid)?.active ?? -1)" : "not raised to \(wanted) (error \(code))"))
    }

    /// What iOS counts against a process; nil once it is gone.
    private func footprint(_ pid: Int32) -> Int? {
        guard let usage else { return nil }
        // rusage_info_v2: uuid (16 bytes), then 64-bit fields, the 8th of
        // which is ri_phys_footprint.
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 512, alignment: 8)
        defer { buffer.deallocate() }
        guard usage(pid, 2, buffer) == 0 else { return nil }
        return Int(buffer.load(fromByteOffset: 16 + 7 * 8, as: UInt64.self) / 1_048_576)
    }
}
