// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

// FireGecko for iOS 12: crash diagnostics that survive a crash at launch.
//
// - Every Objective-C exception thrown is written at once (name, reason,
//   stack as image + offset + UUID) to Caches/FireGeckoCrash/, and to
//   /var/mobile/Documents/FireGecko/ when the app runs unsandboxed (Filza).
// - Breadcrumbs: the last steps of the launch, written as they happen.
// - At the next launch, a report on the previous run (exception, or a launch
//   that stopped without reaching the background) is handed to the app before
//   the browser starts, so it can be read and copied even if the browser
//   crashes again.

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

/// Installs the exception handlers. Call first in main, before Gecko.
void FGCrashCatcherInstall(void);

/// Records a step (kept in a file, written at once).
void FGBreadcrumb(NSString *step);

/// The run reached a clean point (background or termination).
void FGCrashCatcherMarkCleanExit(void);

/// The report on the previous run, if it crashed; nil otherwise. Returned
/// once (the report is then kept as FireGeckoCrash-last.txt).
NSString *_Nullable FGCrashCatcherTakePendingReport(void);

/// iOS 12: gives Gecko a value for the camera types iOS 13 added (Ultra Wide,
/// Dual Wide, Triple). Its list of cameras reads them without checking, and a
/// page asking for the list (navigator.mediaDevices.enumerateDevices(), which
/// DataDome's check does: BlaBlaCar, Leboncoin...) stopped the app on a NULL
/// read. Call before Gecko starts. Returns how many were missing.
int FGFillMissingCameraTypes(void);

NS_ASSUME_NONNULL_END
