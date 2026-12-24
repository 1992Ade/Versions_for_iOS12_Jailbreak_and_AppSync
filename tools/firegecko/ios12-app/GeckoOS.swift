// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// The running iOS version, checked at run time.
///
/// `#available` can't be used in this app: it is built with
/// `-disable-availability-checking` (build-ios12-app.sh, so the Swift fits
/// iOS 12's runtime), which makes every `#available` true. Code for a newer
/// iOS then ran on iOS 12 (crash in the pull-to-refresh bounce, iOS 15's
/// CAFrameRateRange). The build refuses `#available` in this Swift.
enum GeckoOS {
    static func isAtLeast(_ major: Int, _ minor: Int = 0) -> Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
    }
}
