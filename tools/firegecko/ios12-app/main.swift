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
        let window = UIWindow(frame: UIScreen.main.bounds)
        let browser = BrowserViewController()
        window.rootViewController = browser
        window.makeKeyAndVisible()
        self.window = window
        self.browser = browser
        return true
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
        case WebAppInstaller.urlScheme:
            let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value
            if let id { browser.openWebApp(id: id) }
        case "http", "https":
            browser.openInNewTab(url)
        default:
            break
        }
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        browser?.saveTabs()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        browser?.saveTabs()
        GeckoRuntime.applicationWillTerminate()
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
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

if #available(iOS 14.0, *) {} else if getEntitlementValue("com.apple.private.security.no-sandbox") {
    configureUnsandboxedAppDataDirectories()
}
// JIT for content processes through the bundled ptrace helper when the app
// runs unsandboxed; otherwise each content process is told to run without JIT.
GeckoJIT.shared.start()
GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv, appDelegateClass: FireGeckoAppDelegate.self)
