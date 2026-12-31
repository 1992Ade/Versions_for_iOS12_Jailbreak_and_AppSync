// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Darwin
import Foundation

/// Notes in the diagnostic journal how much memory a page's process held when
/// it died, and iOS's limit for it: close to the limit, iOS stopped it; far
/// from it, something else did. iOS 12 left no report of these.
@MainActor
final class PageMemory: NSObject {
    static let shared = PageMemory()

    private struct Use { var last = 0, highest = 0, limit = "?", started = Date() }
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
              (notification.userInfo?["processType"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tab" else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { PageMemory.shared.watch(pid) }
        }
    }

    private func watch(_ pid: Int32) {
        pages[pid] = Use()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(sample),
                                     userInfo: nil, repeats: true)
    }

    @objc private func sample() {
        for (pid, use) in pages {
            if let megabytes = footprint(pid) {
                pages[pid]?.last = megabytes
                pages[pid]?.limit = limit(pid) ?? "?"
                pages[pid]?.highest = max(use.highest, megabytes)
            } else {
                pages[pid] = nil
                let seconds = Int(Date().timeIntervalSince(use.started))
                GeckoDiagnostics.log("memory", "page process \(pid) gone after \(seconds) s: \(use.last) MB "
                    + "(highest \(use.highest), limit \(use.limit)), app \(footprint(getpid()) ?? 0) MB, "
                    + "device \(ProcessInfo.processInfo.physicalMemory / 1_048_576) MB")
            }
        }
        if pages.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    /// The limits iOS set, in MB, in front and in the background (-1: none).
    private func limit(_ pid: Int32) -> String? {
        guard let control else { return nil }
        // MEMORYSTATUS_CMD_GET_MEMLIMIT_PROPERTIES: active limit, attributes,
        // inactive limit, attributes (32 bits each). Read only.
        var values: [Int32] = [0, 0, 0, 0]
        let result = values.withUnsafeMutableBytes { control(8, pid, 0, $0.baseAddress!, $0.count) }
        return result == 0 ? "\(values[0])/\(values[2])" : nil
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
