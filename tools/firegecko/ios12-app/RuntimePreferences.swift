// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Darwin
import Foundation
import GeckoView
import UIKit

/// Gecko prefs set at startup: the same as FireGecko's iOS 15 version
/// (GeckoRuntimePreferences.swift), with Enhanced Tracking Protection fixed to
/// Standard (this version has no settings page for it yet).
@MainActor
enum GeckoRuntimePreferences {
    private static var isApplied = false

    static func applyOnce() {
        guard !isApplied else { return }
        isApplied = true

        var systemInfo = utsname()
        uname(&systemInfo)
        let hardware = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        // AGX driver crashes with PBO uploads on the A8X (see Reynard).
        if hardware == "iPad5,3" || hardware == "iPad5,4" {
            GeckoRuntime.setDefaultPrefs([
                "gfx.webrender.pbo-uploads": false,
                "gfx.webrender.batched-texture-uploads": true,
            ])
        }
        if hardware.hasPrefix("iPad") {
            GeckoRuntime.setDefaultPrefs(["dom.meta-viewport.enabled": false])
        }

        GeckoRuntime.setDefaultPrefs([
            "pdfjs.disabled": false,
            "browser.download.open_pdf_attachments_inline": true,
            "privacy.globalprivacycontrol.functionality.enabled": true,
            "privacy.globalprivacycontrol.pbmode.enabled": true,
        ])
        GeckoRuntime.setDefaultPrefs(mobileTuning)
        GeckoRuntime.setDefaultPrefs(webGLIdentity)
        GeckoRuntime.setDefaultPrefs(standardTrackingProtection)
    }

    /// Prefs GeckoView sets for Android phones that Reynard's iOS build does not.
    /// See docs/GECKO-TUNING.md in the main repository.
    private static let mobileTuning: [String: Any] = [
        "dom.ipc.keepProcessesAlive.web": 1,
        "dom.ipc.processPrelaunch.fission.number": 1,
        "ui.touch.radius.enabled": true,
        "ui.touch.radius.topmm": 2,
        "ui.touch.radius.rightmm": 3,
        "ui.touch.radius.bottommm": 2,
        "ui.touch.radius.leftmm": 3,
        "ui.mouse.radius.enabled": true,
        "apz.y_skate_size_multiplier": "1.5",
        "apz.y_stationary_size_multiplier": "1.5",
        "apz.zoom_animation_duration_ms": 250,
        // Older GPUs: no refusal for a slow context, no driver blocklist.
        "webgl.disable-fail-if-major-performance-caveat": true,
        "webgl.force-enabled": true,
        "gfx.webrender.low-quality-pinch-zoom": true,
        "layout.framevisibility.numscrollportwidths": 1,
        "layout.scroll_fixed_content_into_view_visually": true,
        "zoom.maxPercent": 400,
        "widget.double-click.threshold": 4,
        "widget.double-click.timeout": 500,
        "widget.double-click.min": 40,
        "layout.accessiblecaret.hapticfeedback": true,
        "layout.accessiblecaret.always_tilt": true,
        "layout.accessiblecaret.extend_selection_for_phone_number": true,
        "layout.accessiblecaret.caret_shown_when_long_tapping_on_empty_content": true,
        // Older devices have little memory: fewer cached pages per tab.
        "browser.sessionhistory.max_entries": 30,
        "browser.sessionhistory.contentViewerTimeout": 180,
        "network.buffer.cache.size": 16384,
        "network.http.largeKeepaliveFactor": 10,
        "network.http.keep-alive.timeout": 109,
        "urlclassifier.delay_prefixes_crc32_check": true,
        "dom.max_script_run_time": 20,
        "layout.css.report_errors": false,
    ]

    /// The GPU name Safari gives on iOS, "Apple GPU" by "Apple Inc.".
    private static let webGLIdentity: [String: Any] = [
        "webgl.override-unmasked-renderer": "Apple GPU",
        "webgl.override-unmasked-vendor": "Apple Inc.",
        "webgl.sanitize-unmasked-renderer": false,
    ]

    /// Firefox's Standard protection: ad, analytics and social trackers blocked
    /// in every tab, which also saves memory on these older devices.
    private static let standardTrackingProtection: [String: Any] = [
        "browser.contentblocking.category": "standard",
        "urlclassifier.trackingTable": "moztest-track-simple,ads-track-digest256,analytics-track-digest256,social-track-digest256",
        "privacy.trackingprotection.cryptomining.enabled": true,
        "urlclassifier.features.cryptomining.blacklistTables": "base-cryptomining-track-digest256",
        "privacy.trackingprotection.fingerprinting.enabled": true,
        "urlclassifier.features.fingerprinting.blacklistTables": "base-fingerprinting-track-digest256",
        "privacy.socialtracking.block_cookies.enabled": true,
        "urlclassifier.features.socialtracking.annotate.blacklistTables":
            "social-tracking-protection-facebook-digest256,social-tracking-protection-linkedin-digest256,social-tracking-protection-twitter-digest256",
        "privacy.trackingprotection.emailtracking.enabled": false,
        "urlclassifier.features.emailtracking.blocklistTables": "",
        "network.cookie.cookieBehavior": 5,
        "network.cookie.cookieBehavior.pbmode": 5,
        "privacy.trackingprotection.annotate_channels": true,
        "privacy.annotate_channels.strict_list.enabled": false,
        "privacy.purge_trackers.enabled": true,
        "privacy.trackingprotection.socialtracking.enabled": false,
        "privacy.trackingprotection.enabled": true,
        "privacy.trackingprotection.pbmode.enabled": true,
        "privacy.fingerprintingProtection": false,
        "privacy.fingerprintingProtection.pbmode": true,
        "privacy.bounceTrackingProtection.mode": 2,
        "privacy.trackingprotection.allow_list.baseline.enabled": true,
        "privacy.trackingprotection.allow_list.convenience.enabled": true,
    ]
}
