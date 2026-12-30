// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

// FireGecko for iOS 12 (jailbreak + AppSync): Gecko starts before UIKit and
// runs UIApplicationMain itself with FireGecko's app delegate.

import Darwin
import Foundation
import GeckoView
import UIKit

@objc(FireGeckoAppDelegate)
final class FireGeckoAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var browser: BrowserViewController?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        FGBreadcrumb("didFinishLaunching")
        let window = UIWindow(frame: UIScreen.main.bounds)
        self.window = window
        // The report on a crashed previous run comes before the browser, so it
        // can be read and copied even if the browser crashes again at launch.
        if let report = FGCrashCatcherTakePendingReport() {
            FGBreadcrumb("showing the previous run's crash report")
            GeckoDiagnostics.log("crash", "previous run: " + (report.split(separator: "\n").dropFirst().first.map(String.init) ?? "?"))
            window.rootViewController = CrashReportViewController(report: report) { [weak self] in
                self?.startBrowser()
            }
            window.makeKeyAndVisible()
        } else {
            startBrowser()
        }
        return true
    }

    private func startBrowser() {
        guard let window else { return }
        FGBreadcrumb("browser: creating")
        let browser = BrowserViewController()
        window.rootViewController = browser
        self.browser = browser
        FGBreadcrumb("browser: showing the window")
        window.makeKeyAndVisible()
        FGBreadcrumb("browser: on screen")
    }

    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        // Also called right after launch from an icon: wait until the browser
        // is on screen (a web app is presented over it).
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.handle(url) }
        }
        return true
    }

    private func handle(_ url: URL) {
        guard let browser else { return }
        switch url.scheme?.lowercased() {
        case WebAppInstaller.urlScheme, WebAppInstaller.ownScheme:
            let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value
            if let id { browser.openWebApp(id: id) }
        case "http", "https":
            browser.openInNewTab(url)
        default:
            break
        }
    }

    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func applicationWillResignActive(_ application: UIApplication) {
        FGBreadcrumb("resign active (home button, app switcher, alert, call or another app)")
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        FGBreadcrumb("background")
        // Time for Gecko to finish its writes before the suspension, as the
        // TrollStore app (Reynard's SessionManager) does.
        if backgroundTask == .invalid {
            backgroundTask = application.beginBackgroundTask(withName: "Gecko state") { [weak self] in
                FGBreadcrumb("background time over: suspended")
                self?.endBackgroundTask()
            }
        }
        browser?.saveTabs()
        FGCrashCatcherMarkCleanExit()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        endBackgroundTask()
        FGBreadcrumb("foreground")
    }

    func applicationWillTerminate(_ application: UIApplication) {
        browser?.saveTabs()
        GeckoRuntime.applicationWillTerminate()
        // Closing the app from the app switcher ended in a crash (signal 11)
        // after this point, in the process's own teardown. Gecko has saved
        // what it needs: leave now, without the static destructors. The
        // clean-exit mark must be the last step, or the next launch reports
        // a crash.
        FGBreadcrumb("terminate: Gecko notified, exiting")
        FGCrashCatcherMarkCleanExit()
        _exit(0)
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        FGBreadcrumb("memory warning")
        GeckoRuntime.applicationDidReceiveMemoryWarning()
    }
}

/// Without a sandbox (jailbreak, iOS < 14), Gecko's profile goes in Caches.
private func configureUnsandboxedAppDataDirectories() {
    guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
          let bundleIdentifier = Bundle.main.bundleIdentifier else { return }
    let appData = caches
        .appendingPathComponent(bundleIdentifier, isDirectory: true)
        .appendingPathComponent(".mozilla/firefox", isDirectory: true)
    try? FileManager.default.createDirectory(at: appData, withIntermediateDirectories: true)
    setenv("MOZ_APP_DATA", appData.path, 1)
    setenv("MOZ_LOCAL_APP_DATA", appData.path, 1)
}

// First: exceptions and the launch steps are recorded from here on.
FGCrashCatcherInstall()

// Below iOS 14 an unsandboxed app's home is /var/mobile: Gecko's profile
// goes to Caches/<bundle id>/.mozilla/firefox, as in Reynard. (This never ran
// before: the iOS 14 availability check was always true, see GeckoOS.)
if !GeckoOS.isAtLeast(14), getEntitlementValue("com.apple.private.security.no-sandbox") {
    configureUnsandboxedAppDataDirectories()
    FGBreadcrumb("profile: \(ProcessInfo.processInfo.environment["MOZ_APP_DATA"] ?? "-")")
}
// JIT for content processes through the bundled ptrace helper when the app
// runs unsandboxed; otherwise each content process is told to run without JIT.
FGBreadcrumb("GeckoJIT: starting")
GeckoJIT.shared.start()
FGBreadcrumb("GeckoRuntime.main")
GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv, appDelegateClass: FireGeckoAppDelegate.self)
