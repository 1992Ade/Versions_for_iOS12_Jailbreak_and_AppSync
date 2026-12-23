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

    static func prepare() {
        if #available(iOS 14.0, *) {} else if getEntitlementValue("com.apple.private.security.no-sandbox") {
            configureUnsandboxedAppDataDirectories()
        }
        // JIT for content processes through the bundled ptrace helper when the
        // app runs unsandboxed; otherwise each content process runs without JIT.
        GeckoJIT.shared.start()
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            GeckoRuntime.applicationDidReceiveMemoryWarning()
        }
    }

    /// Without a sandbox (jailbreak, iOS < 14), Gecko's profile goes in Caches.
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
