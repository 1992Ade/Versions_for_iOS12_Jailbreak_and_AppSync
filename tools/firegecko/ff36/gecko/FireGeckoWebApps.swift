// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import Shared
import UIKit

/// FireGecko's web apps and share-sheet actions in Firefox 36. The web app
/// itself (its full-screen window, storage, store and Home Screen icon) is
/// the light iOS 12 app's code (WebApps.swift, BrowserTab.swift), shared
/// as is; this file connects it to Firefox 36's browser and share sheet.
extension BrowserViewController: WebAppHost {
    func openInNewTab(_ url: URL) {
        openURLInNewTab(url)
    }

    func webApp(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool {
        switch url.scheme?.lowercased() ?? "" {
        case "http", "https", "about", "data", "blob", "javascript", "resource", "chrome", "moz-icon":
            return true
        case "mailto", "tel", "sms", "facetime", "facetime-audio":
            FGBreadcrumb("web app leaving for another app: \(url.scheme ?? "")")
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            return false
        default:
            await GeckoExternalApps.open(url, from: presentedViewController ?? self) { tab.load($0) }
            return false
        }
    }

    /// The top view controller to show questions and alerts from.
    fileprivate var fireGeckoPresenter: UIViewController {
        var top: UIViewController = self
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    /// Share → Add to Home Screen: the page as a web app (its own window,
    /// storage and sign-ins), with an icon on the Home Screen.
    func addWebApp(for tab: Tab) {
        guard let webView = tab.webView, let pageURL = webView.url else { return }
        let title = webView.title
        let manifest = webView.webAppManifest
        let desktop = webView.prefersDesktopSite
        Task { @MainActor in
            guard let made = await WebAppMetadata.make(pageURL: pageURL, title: title, manifest: manifest, desktop: desktop) else { return }
            let (app, icon) = made
            let alert = UIAlertController(title: fgLocalized("Add to Home Screen", "Sur l’écran d’accueil"),
                                          message: fgLocalized("The site will open full screen, with its own sign-ins.",
                                                               "Le site s’ouvrira en plein écran, avec ses propres connexions."),
                                          preferredStyle: .alert)
            alert.addTextField { $0.text = app.name }
            alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
            alert.addAction(UIAlertAction(title: fgLocalized("Add", "Ajouter"), style: .default) { [weak self] _ in
                var app = app
                let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
                if !name.isEmpty { app.name = name }
                self?.installWebApp(app, icon: icon)
            })
            fireGeckoPresenter.present(alert, animated: true)
        }
    }

    private func installWebApp(_ app: WebApp, icon: UIImage) {
        // Added again (a new icon or name): the web app keeps its place, its
        // cookies and its sign-ins.
        let existing = WebAppStore.shared.apps[app.id]
        var app = app
        app.lastURL = existing?.lastURL
        WebAppStore.shared.save(app)
        // The web app starts with the browser's cookies for its site (signed
        // in, and with the clearance bot protections gave the browser).
        if existing == nil, let host = app.startURL.host {
            let contextId = app.contextId
            Task { _ = try? await GeckoStorageController.copySiteCookies(host: host, toSessionContextId: contextId) }
        }
        Task { @MainActor in
            let installed = await Self.installIcon(for: app, icon: icon)
            GeckoDiagnostics.log("webapp", "\(app.name) \(app.startURL) installed=\(installed)")
            self.showInstalled(installed, name: app.name)
        }
    }

    /// The Home Screen icon: a small app that opens FireGecko on the web app
    /// without iOS's question. If iOS refuses to install it, the web clip of
    /// earlier versions (iOS 12 then asks "Open in FireGecko?").
    private static func installIcon(for app: WebApp, icon: UIImage) async -> Bool {
        // The small app needs AppSync. From iOS 14, the web clip, as FireGecko 15+.
        if GeckoOS.isAtLeast(14) { return WebAppInstaller.installWebClip(for: app, icon: icon) }
        var icons: [String: Data] = [:]
        for (file, side) in [("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180), ("AppIcon76x76@2x~ipad.png", 152)] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let size = CGSize(width: side, height: side)
            icons[file] = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
                icon.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        let files = icons
        let failure: String? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: FGInstallWebAppLauncher(
                    app.id, app.name, "\(WebAppInstaller.urlScheme)://open?id=\(app.id)", files))
            }
        }
        guard let failure else {
            // The same web app's icon from an earlier version, if any.
            FGRemoveProfile(app.profileIdentifier)
            return true
        }
        GeckoDiagnostics.log("webapp", "icon app not installed, web clip instead: \(failure)")
        return WebAppInstaller.installWebClip(for: app, icon: icon)
    }

    private func showInstalled(_ installed: Bool, name: String) {
        let alert = UIAlertController(
            title: installed ? fgLocalized("Added", "Ajouté") : fgLocalized("Not added", "Non ajouté"),
            message: installed
                ? fgLocalized("“\(name)” is on your Home Screen.", "« \(name) » est sur votre écran d’accueil.")
                : fgLocalized("iOS refused to add the icon.", "iOS a refusé d’ajouter l’icône.")
                    + "\n" + (WebAppInstaller.lastFailure ?? ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        fireGeckoPresenter.present(alert, animated: true)
    }

    /// From a web app's Home Screen icon (`firegecko-webapp://open?id=…`).
    func openWebApp(id: String) {
        guard let app = WebAppStore.shared.apps[id] else { return }
        WebAppReturn.shared.webAppOpened()
        if let current = presentedViewController as? WebAppViewController {
            if current.app.id == id { return }
            current.dismiss(animated: false)
        } else if presentedViewController != nil {
            dismiss(animated: false)
        }
        let controller = WebAppReturn.shared.takeKept(id: id) ?? WebAppViewController(app: app)
        controller.browser = self
        present(controller, animated: false)
    }

    /// `firegecko-webapp://open?id=…`; false for any other address.
    static func openFireGeckoURL(_ url: URL) -> Bool {
        guard WebAppInstaller.isWebAppScheme(url.scheme) else { return false }
        let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "id" })?.value
        if let id { BrowserViewController.foregroundBVC().openWebApp(id: id) }
        return true
    }
}

/// What FireGecko shows when it comes back after a web app, as in 15+: the web
/// app if its icon was used or the device was only locked, else the browser.
///
/// iOS shows the last picture of the app until it answers, which takes seconds
/// when it has to start again: leaving a web app, that picture is a plain one,
/// or the web app would seem to open each time instead of the browser.
@MainActor
final class WebAppReturn {
    static let shared = WebAppReturn()

    private var cover: UIView?
    private var wentToBackground = false
    private var backgroundDate = Date.distantPast
    private var locked = false
    private var lastOpen = Date.distantPast
    /// The last web app left, as it was (one only: memory).
    private var kept: WebAppViewController?

    private init() {
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { WebAppReturn.shared.deviceDidLock() }
                }
            },
            "com.apple.springboard.lockcomplete" as CFString, nil, .deliverImmediately)
    }

    private var shown: WebAppViewController? {
        BrowserViewController.foregroundBVC().presentedViewController as? WebAppViewController
    }

    private func deviceDidLock() {
        guard shown != nil else { return }
        // Locking puts the app in the background at the same moment. Later, the
        // web app had already been left (often told only on coming back).
        if wentToBackground, Date().timeIntervalSince(backgroundDate) > 2 { return }
        locked = true
    }

    func webAppOpened() {
        lastOpen = Date()
        uncover()
    }

    func takeKept(id: String) -> WebAppViewController? {
        defer { kept = nil }
        return kept?.app.id == id ? kept : nil
    }

    func memoryWarning() { kept = nil }

    /// iOS takes the picture right after this.
    func didEnterBackground() {
        guard let window = shown?.view.window else { return }
        wentToBackground = true
        backgroundDate = Date()
        uncover()
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = UIColor.theme.browser.background
        window.addSubview(cover)
        self.cover = cover
    }

    /// Only a return from the background counts: the password sheet, Control
    /// Center or a call make the app inactive without leaving it.
    func didBecomeActive() {
        guard wentToBackground else { return }
        wentToBackground = false
        // The web app's link or the end of a lock may come just after.
        DispatchQueue.main.asyncAfter(deadline: .now() + (locked ? 0 : 0.25)) {
            MainActor.assumeIsolated { self.settle() }
        }
    }

    private func settle() {
        defer {
            locked = false
            uncover()
        }
        // With a sign-in window open, the web app stays: closing it would lose
        // the sign-in (a code read in another app).
        guard !locked, Date().timeIntervalSince(lastOpen) > 1.5,
              let webApp = shown, webApp.presentedViewController == nil else { return }
        kept = webApp
        webApp.dismiss(animated: false)
    }

    private func uncover() {
        cover?.removeFromSuperview()
        cover = nil
    }
}

/// The share sheet's own actions, as in FireGecko 15+.
enum FireGeckoShareActivities {
    static func activities(for url: URL, tab: Tab?) -> [UIActivity] {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return [] }
        var activities: [UIActivity] = []
        if let tab { activities.append(AddWebAppActivity(tab: tab)) }
        if SavePageToFilesActivity.isApplicable(to: url) { activities.append(SavePageToFilesActivity(pageURL: url)) }
        return activities
    }

    /// A square with a plus, also shown in the tour.
    static var addToHomeScreenSymbol: UIImage {
        symbol { box in
            let square = UIBezierPath(roundedRect: box, cornerRadius: 6)
            square.lineWidth = 2
            square.stroke()
            let plus = UIBezierPath()
            plus.move(to: CGPoint(x: box.midX, y: box.minY + 6))
            plus.addLine(to: CGPoint(x: box.midX, y: box.maxY - 6))
            plus.move(to: CGPoint(x: box.minX + 6, y: box.midY))
            plus.addLine(to: CGPoint(x: box.maxX - 6, y: box.midY))
            plus.lineWidth = 2
            plus.stroke()
        }
    }

    /// A template symbol drawn in code (iOS 12 has no SF Symbols).
    static func symbol(_ draw: (CGRect) -> Void) -> UIImage {
        let size = CGSize(width: 30, height: 30)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.setStroke()
            draw(CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3))
        }.withRenderingMode(.alwaysTemplate)
    }
}

/// "Add to Home Screen": FireGecko's, not iOS's (which would open Safari).
final class AddWebAppActivity: UIActivity {
    private weak var tab: Tab?

    init(tab: Tab) {
        self.tab = tab
        super.init()
    }

    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("org.firegecko.add-web-app") }
    override var activityTitle: String? { fgLocalized("Add to Home Screen", "Sur l’écran d’accueil") }
    override var activityImage: UIImage? { FireGeckoShareActivities.addToHomeScreenSymbol }
    override class var activityCategory: UIActivity.Category { .action }

    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { tab != nil }

    /// The share sheet closes first, then the questions are shown.
    override func perform() {
        let tab = self.tab
        activityDidFinish(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard let tab else { return }
            BrowserViewController.foregroundBVC().addWebApp(for: tab)
        }
    }
}

/// "Save to Files", for a PDF shown in Gecko's viewer.
final class SavePageToFilesActivity: UIActivity {
    private let pageURL: URL

    init(pageURL: URL) {
        self.pageURL = pageURL
        super.init()
    }

    static func isApplicable(to url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("org.firegecko.save-to-files") }
    override var activityTitle: String? { fgLocalized("Save to Files", "Enregistrer dans Fichiers") }
    override var activityImage: UIImage? {
        UIImage(named: "download")?.withRenderingMode(.alwaysTemplate)
    }
    override class var activityCategory: UIActivity.Category { .action }

    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { true }

    /// The share sheet closes first; the download and the Files picker are
    /// then shown from the browser.
    override func perform() {
        let url = pageURL
        activityDidFinish(true)
        // Completion-handler URLSession: its async API needs iOS 15.
        URLSession.shared.downloadTask(with: url) { location, _, _ in
            guard let location else { return }
            let name = url.lastPathComponent.isEmpty ? "document.pdf" : url.lastPathComponent
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: file)
            guard (try? FileManager.default.moveItem(at: location, to: file)) != nil else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let picker = UIDocumentPickerViewController(url: file, in: .exportToService)
                    BrowserViewController.foregroundBVC().fireGeckoPresenter.present(picker, animated: true)
                }
            }
        }.resume()
    }
}
