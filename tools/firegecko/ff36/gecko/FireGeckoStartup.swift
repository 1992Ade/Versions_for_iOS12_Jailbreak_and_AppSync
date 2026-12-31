// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Darwin
import Foundation
import GeckoView
import UIKit

/// What FireGecko for iOS 12 does before Gecko starts (main.swift), as in
/// tools/firegecko/ios12-app/main.swift.
enum FireGeckoStartup {
    private static var memoryObserver: NSObjectProtocol?

    private static var lifecycleObservers: [NSObjectProtocol] = []

    static func prepare() {
        // Crash diagnostics and launch breadcrumbs, as in the light app:
        // /var/mobile/Documents/FireGecko/breadcrumbs.txt (Filza).
        FGCrashCatcherInstall()
        FGBreadcrumb("startup: FireGecko \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "?"))")
        observeLifecycle()
        FGBreadcrumb("camera types missing on this iOS, filled: \(FGFillMissingCameraTypes())")
        if #available(iOS 14.0, *) {} else if getEntitlementValue("com.apple.private.security.no-sandbox") {
            configureUnsandboxedAppDataDirectories()
        }
        // JIT for content processes through the bundled ptrace helper when the
        // app runs unsandboxed; otherwise each content process runs without JIT.
        GeckoJIT.shared.start()
        MainActor.assumeIsolated { PageMemory.shared.start() }
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            GeckoRuntime.applicationDidReceiveMemoryWarning()
            MainActor.assumeIsolated { WebAppReturn.shared.memoryWarning() }
        }
    }

    /// Launch steps and what is on screen, to find why nothing shows.
    private static func observeLifecycle() {
        let center = NotificationCenter.default
        let steps: [(Notification.Name, String)] = [
            (UIApplication.didFinishLaunchingNotification, "app: did finish launching"),
            (UIApplication.didBecomeActiveNotification, "app: active"),
            (UIApplication.willResignActiveNotification, "app: will resign active"),
            (UIApplication.didEnterBackgroundNotification, "app: background"),
            (UIApplication.willEnterForegroundNotification, "app: foreground"),
            (UIApplication.willTerminateNotification, "app: will terminate"),
        ]
        for (name, step) in steps {
            lifecycleObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                FGBreadcrumb(step)
                if name == UIApplication.didFinishLaunchingNotification {
                    MainActor.assumeIsolated { WebAppInstaller.forgetApprovals() }
                    for delay in [0.5, 3.0, 10.0] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { logScreen("after \(delay) s") }
                    }
                }
                if name == UIApplication.didBecomeActiveNotification {
                    logScreen("active")
                    MainActor.assumeIsolated { WebAppReturn.shared.didBecomeActive() }
                }
                if name == UIApplication.didEnterBackgroundNotification {
                    MainActor.assumeIsolated { WebAppReturn.shared.didEnterBackground() }
                    releaseProfileLock()
                    FGCrashCatcherMarkCleanExit()
                }
            })
        }
    }

    private static func describe(_ controller: UIViewController?) -> String {
        guard let controller else { return "nil" }
        var text = String(describing: type(of: controller))
        text += controller.isViewLoaded ? " (view \(controller.view.bounds.size), \(controller.view.subviews.count) subviews)" : " (view not loaded)"
        if let presented = controller.presentedViewController { text += " presenting " + describe(presented) }
        if !controller.children.isEmpty { text += " children [" + controller.children.map { String(describing: type(of: $0)) }.joined(separator: ", ") + "]" }
        return text
    }

    private static func logScreen(_ when: String) {
        let windows = UIApplication.shared.windows
        FGBreadcrumb("screen (\(when)): \(windows.count) window(s), state \(UIApplication.shared.applicationState.rawValue)")
        for window in windows {
            FGBreadcrumb("  \(type(of: window)) key=\(window.isKeyWindow) hidden=\(window.isHidden) alpha=\(window.alpha) level=\(window.windowLevel.rawValue) frame=\(window.frame) root=\(describe(window.rootViewController))")
        }
        // The views on screen, once (3 s after launch): what covers the
        // browser or why it draws nothing.
        if when == "after 3.0 s" {
            var lines = 0
            for window in windows { dumpViews(window, depth: 0, lines: &lines) }
        }
    }

    private static func dumpViews(_ view: UIView, depth: Int, lines: inout Int) {
        guard lines < 160, depth <= 7 else { return }
        lines += 1
        var color = "-"
        if let background = view.backgroundColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if background.getRed(&r, green: &g, blue: &b, alpha: &a) {
                color = String(format: "#%02X%02X%02X/%.2f", Int(r * 255), Int(g * 255), Int(b * 255), a)
            } else {
                color = "pattern"
            }
        }
        let flags = (view.isHidden ? " HIDDEN" : "") + (view.alpha < 0.01 ? " ALPHA0" : (view.alpha < 1 ? " alpha=\(view.alpha)" : ""))
        let owner = (view.next as? UIViewController).map { " <\(type(of: $0))>" } ?? ""
        FGBreadcrumb("view " + String(repeating: ". ", count: depth) + "\(type(of: view))\(owner) frame=\(view.frame.integral) bg=\(color)\(flags) subviews=\(view.subviews.count)")
        for subview in view.subviews { dumpViews(subview, depth: depth + 1, lines: &lines) }
    }

    /// Without a sandbox (jailbreak, iOS < 14), Gecko's profile goes in Caches.
    /// iOS 12 and 13: Gecko's profile is outside the app's container, and iOS
    /// kills an app suspended while it holds a lock on such a file
    /// (0xdead10cc). Gecko locks `.parentlock` for as long as it runs: each
    /// time FireGecko was left, it was killed, and started from nothing the
    /// next time. The lock only keeps a second copy off the profile, which iOS
    /// never starts. It is a POSIX lock: any descriptor of ours releases it.
    private static func releaseProfileLock() {
        guard let folder = getenv("MOZ_APP_DATA").map({ String(cString: $0) }) else { return }
        for profile in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
            let path = "\(folder)/\(profile)/.parentlock"
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let file = Darwin.open(path, O_RDWR)
            guard file >= 0 else {
                FGBreadcrumb("profile lock not released: \(errno)")
                continue
            }
            var unlock = flock()
            unlock.l_type = Int16(F_UNLCK)
            unlock.l_whence = Int16(SEEK_SET)
            let released = fcntl(file, F_SETLK, &unlock) == 0
            Darwin.close(file)
            FGBreadcrumb("profile lock released: \(released)")
        }
    }

    private static func configureUnsandboxedAppDataDirectories() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let bundleIdentifier = Bundle.main.bundleIdentifier else { return }
        let appData = caches
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent(".mozilla/firefox", isDirectory: true)
        try? FileManager.default.createDirectory(at: appData, withIntermediateDirectories: true)
        setenv("MOZ_APP_DATA", appData.path, 1)
        setenv("MOZ_LOCAL_APP_DATA", appData.path, 1)
    }
}

/// The first-run tour: shown once for each version of the tour, and again
/// when the same build is installed anew (the app's folder changes at each
/// install). Its state can't rely on the app being deleted: without an app
/// container, preferences stay in /var/mobile/Library/Preferences.
enum FireGeckoTour {
    private static let version = 3   // 3: the web app tutorial.
    private static let versionKey = "FireGeckoTourVersion"
    private static let buildKey = "FireGeckoTourBuild"
    private static let folderKey = "FireGeckoTourFolder"

    private static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }
    private static var folder: String { Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent }

    static var shouldShow: Bool {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: versionKey) >= version else { return true }
        guard defaults.string(forKey: folderKey) != folder else { return false }
        // Same build in another folder: installed again. Another build: an
        // update, whose folder is now the known one.
        if defaults.string(forKey: buildKey) == build { return true }
        noteInstall()
        return false
    }

    static func markSeen() {
        let defaults = UserDefaults.standard
        defaults.set(version, forKey: versionKey)
        noteInstall()
    }

    private static func noteInstall() {
        let defaults = UserDefaults.standard
        defaults.set(build, forKey: buildKey)
        defaults.set(folder, forKey: folderKey)
    }
}
