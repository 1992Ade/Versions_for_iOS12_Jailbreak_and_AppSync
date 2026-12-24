// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// A site added to the Home Screen, as in FireGecko's iOS 15 version: a web
/// clip pointing at `firegecko-webapp://open?id=…`, installed through a
/// configuration profile, that opens the site full screen in its own Gecko
/// session context (its own cookies, storage and sign-ins).
struct WebApp: Codable, Equatable {
    let id: String
    var name: String
    var startURL: URL
    var scope: URL?
    var themeColor: String?
    var backgroundColor: String?
    var lastURL: URL?

    var contextId: String { "webapp-\(id)" }
    var profileIdentifier: String { "com.1992ade.firegecko.webapp.\(id)" }

    /// A short stable id (FNV-1a; CryptoKit needs iOS 13).
    static func makeId(for startURL: URL) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in startURL.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "%012llx", hash & 0xffffffffffff)
    }

    func isInScope(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let base = scope ?? startURL
        guard host == base.host?.lowercased() else { return false }
        return scope.map { url.path.hasPrefix($0.path) } ?? true
    }
}

/// The browser a web app sends links to (the light app's or Firefox 36's).
@MainActor
protocol WebAppHost: AnyObject {
    /// A link outside the web app's site, opened in a browser tab.
    func openInNewTab(_ url: URL)
    /// What the browser does with a link that isn't a web page (another
    /// app, mail, phone…): false when the browser handled it.
    func webApp(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool
}

@MainActor
final class WebAppStore {
    static let shared = WebAppStore()

    private(set) var apps: [String: WebApp] = [:]
    private let directory: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("WebApps", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let list = try? JSONDecoder().decode([WebApp].self, from: data) {
            apps = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        }
    }

    private var indexURL: URL { directory.appendingPathComponent("webapps.json") }

    func save(_ app: WebApp) {
        apps[app.id] = app
        persist()
    }

    func updateLastURL(_ url: URL, for id: String) {
        guard var app = apps[id], app.lastURL != url else { return }
        app.lastURL = url
        apps[id] = app
        persist()
    }

    private func persist() {
        let list = apps.values.sorted { $0.name < $1.name }
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: indexURL, options: .atomic) }
    }
}

@MainActor
enum WebAppInstaller {
    static let urlScheme = "firegecko-webapp"

    /// Installs the Home Screen web clip through MCProfileConnection, as a
    /// device management would (needs `com.apple.managedconfiguration.profiled-access`).
    static func installWebClip(for app: WebApp, icon: UIImage) -> Bool {
        guard let iconData = icon.pngData(),
              let url = URL(string: "\(urlScheme)://open?id=\(app.id)"),
              dlopen("/System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration", RTLD_NOW) != nil,
              let connectionClass = NSClassFromString("MCProfileConnection") as? NSObject.Type else { return false }
        let clip: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": "\(app.profileIdentifier).clip",
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": app.name,
            "Label": app.name,
            "URL": url.absoluteString,
            "Icon": iconData,
            "IsRemovable": true,
            "Precomposed": true,
            "FullScreen": false,
        ]
        let profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": app.profileIdentifier,
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "FireGecko – \(app.name)",
            "PayloadDescription": fgLocalized("Home Screen icon for a FireGecko web app.",
                                              "Icône d’écran d’accueil d’une web app FireGecko."),
            "PayloadRemovalDisallowed": false,
            "PayloadContent": [clip],
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0) else {
            return false
        }
        let sharedSelector = NSSelectorFromString("sharedConnection")
        let installSelector = NSSelectorFromString("installProfileData:outError:")
        guard connectionClass.responds(to: sharedSelector),
              let connection = connectionClass.perform(sharedSelector)?.takeUnretainedValue() as? NSObject,
              connection.responds(to: installSelector) else { return false }
        typealias Install = @convention(c) (NSObject, Selector, NSData, UnsafeMutablePointer<NSError?>?) -> NSString?
        let install = unsafeBitCast(connection.method(for: installSelector), to: Install.self)
        var error: NSError?
        let identifier = install(connection, installSelector, data as NSData, &error)
        if let error { GeckoDiagnostics.log("webapp", "install refused: \(error.localizedDescription)") }
        return identifier != nil && error == nil
    }
}

/// Name and icon for a new web app: the site's `apple-touch-icon` (made for
/// Home Screens), then the manifest's icons, then a letter.
@MainActor
enum WebAppMetadata {
    static func make(for tab: BrowserTab) async -> (WebApp, UIImage)? {
        guard let pageURL = tab.url else { return nil }
        return await make(pageURL: pageURL, title: tab.title, manifest: tab.webAppManifest)
    }

    static func make(pageURL: URL, title: String?, manifest: [String: Any]?) async -> (WebApp, UIImage)? {
        guard ["http", "https"].contains(pageURL.scheme?.lowercased() ?? "") else { return nil }
        let name = ((manifest?["short_name"] as? String) ?? (manifest?["name"] as? String) ?? title ?? pageURL.host ?? "Web App")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let startURL = (manifest?["start_url"] as? String).flatMap { URL(string: $0) } ?? pageURL
        let scope = (manifest?["scope"] as? String).flatMap { URL(string: $0) }
        let theme = manifest?["theme_color"] as? String
        let background = manifest?["background_color"] as? String

        var candidates: [URL] = []
        if let host = pageURL.host, let scheme = pageURL.scheme {
            for name in ["apple-touch-icon.png", "apple-touch-icon-precomposed.png"] {
                if let url = URL(string: "\(scheme)://\(host)/\(name)") { candidates.append(url) }
            }
        }
        if let icons = manifest?["icons"] as? [[String: Any]] {
            let sorted = icons.sorted { size(of: $0) > size(of: $1) }
            candidates += sorted.compactMap { ($0["src"] as? String).flatMap { URL(string: $0) } }
        }
        var icon: UIImage?
        for url in candidates {
            if let data = await download(url), let image = UIImage(data: data), image.size.width >= 16 {
                icon = homeScreenIcon(from: image, background: background ?? theme)
                break
            }
        }
        let app = WebApp(id: WebApp.makeId(for: startURL), name: name.isEmpty ? (pageURL.host ?? "Web App") : name,
                         startURL: startURL, scope: scope, themeColor: theme, backgroundColor: background,
                         lastURL: nil)
        return (app, icon ?? letterIcon(for: app.name, color: theme))
    }

    private static func size(of icon: [String: Any]) -> Int {
        let sizes = (icon["sizes"] as? String) ?? ""
        return sizes.split(separator: " ").compactMap { Int($0.split(separator: "x").first ?? "") }.max() ?? 0
    }

    /// Completion-handler URLSession (its async API needs iOS 15).
    private static func download(_ url: URL) async -> Data? {
        await withCheckedContinuation { continuation in
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.setValue(Locale.preferredLanguages.prefix(3).joined(separator: ","), forHTTPHeaderField: "Accept-Language")
            URLSession.shared.dataTask(with: request) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                continuation.resume(returning: status < 400 ? data : nil)
            }.resume()
        }
    }

    /// An opaque square icon: iOS shows transparent pixels in black.
    private static func homeScreenIcon(from image: UIImage, background: String?) -> UIImage {
        let side: CGFloat = 180
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(cssHex: background) ?? .white
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            fill.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            let small = image.size.width * image.scale < 96
            let inset: CGFloat = small ? side * 0.22 : 0
            let box = CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
            let ratio = min(box.width / image.size.width, box.height / image.size.height)
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            image.draw(in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                                  width: size.width, height: size.height))
        }
    }

    private static func letterIcon(for name: String, color: String?) -> UIImage {
        let side: CGFloat = 180
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(cssHex: color) ?? Palette.green
        let letter = name.first.map { String($0).uppercased() } ?? "?"
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            fill.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 96, weight: .semibold),
                .foregroundColor: fill.isLight ? UIColor.black : UIColor.white,
            ]
            let size = letter.size(withAttributes: attributes)
            letter.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attributes)
        }
    }
}

/// A web app, full screen: no address bar, `standalone` display mode, its own
/// storage, back where it was left. Links outside its site open in the browser.
final class WebAppViewController: UIViewController, BrowserTabDelegate {
    let app: WebApp
    private let browserTab: BrowserTab
    private let progress = GradientProgressView()
    weak var browser: WebAppHost?

    init(app: WebApp) {
        self.app = app
        browserTab = BrowserTab(contextId: app.contextId, displayMode: .standalone)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(cssHex: app.backgroundColor) ?? .white
        browserTab.delegate = self
        browserTab.translatesAutoresizingMaskIntoConstraints = false
        progress.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(browserTab)
        view.addSubview(progress)
        NSLayoutConstraint.activate([
            browserTab.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            browserTab.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browserTab.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browserTab.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2),
        ])
        // A long press with two fingers leaves the web app.
        let leave = UILongPressGestureRecognizer(target: self, action: #selector(leaveGesture(_:)))
        leave.numberOfTouchesRequired = 2
        view.addGestureRecognizer(leave)
        browserTab.load(app.lastURL ?? app.startURL)
    }

    @objc private func leaveGesture(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let sheet = UIAlertController(title: app.name, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: fgLocalized("Reload", "Recharger"), style: .default) { [weak self] _ in
            self?.browserTab.reload()
        })
        sheet.addAction(UIAlertAction(title: fgLocalized("Back to the browser", "Revenir au navigateur"), style: .default) { [weak self] _ in
            self?.dismiss(animated: true)
        })
        sheet.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(sheet, animated: true)
    }

    // MARK: - BrowserTabDelegate

    func browserTabDidChange(_ tab: BrowserTab) {
        progress.set(progress: CGFloat(tab.progress), loading: tab.isLoading)
        if let url = tab.url, app.isInScope(url) { WebAppStore.shared.updateLastURL(url, for: app.id) }
    }

    func browserTab(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        guard ["http", "https"].contains(scheme) else {
            return await browser?.webApp(tab, decidePolicyFor: url, isUserGesture: isUserGesture,
                                         opensNewWindow: opensNewWindow) ?? false
        }
        // Sign-in pages and the site itself stay in the web app; a link the
        // user taps to another site opens in the browser.
        if isUserGesture, !opensNewWindow, !app.isInScope(url), let browser {
            dismiss(animated: true) { browser.openInNewTab(url) }
            return false
        }
        return true
    }

    func browserTab(_ tab: BrowserTab, createTabFor url: URL, background: Bool) -> BrowserTab? {
        // Pop-ups (sign-in windows) stay in the web app's storage, over it.
        let popup = BrowserTab(contextId: app.contextId, displayMode: .standalone)
        let controller = WebAppPopupViewController(tab: popup)
        popup.delegate = controller
        controller.parentDelegate = self
        // Full screen: a sheet (iOS 13 and 14) takes every vertical drag, so
        // the page in it could not be scrolled.
        controller.modalPresentationStyle = .fullScreen
        present(controller, animated: true)
        return popup
    }

    func browserTabDidClose(_ tab: BrowserTab) {}

    func presenter(for tab: BrowserTab) -> UIViewController? { self }
}

/// A web app's pop-up (sign-in window), with a Done button.
private final class WebAppPopupViewController: UIViewController, BrowserTabDelegate {
    private let browserTab: BrowserTab
    weak var parentDelegate: WebAppViewController?

    init(tab: BrowserTab) {
        self.browserTab = tab
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        let bar = UINavigationBar()
        let item = UINavigationItem(title: "")
        item.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        bar.items = [item]
        bar.translatesAutoresizingMaskIntoConstraints = false
        browserTab.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        view.addSubview(browserTab)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browserTab.topAnchor.constraint(equalTo: bar.bottomAnchor),
            browserTab.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browserTab.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browserTab.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    func browserTabDidChange(_ tab: BrowserTab) {}

    func browserTab(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool {
        await parentDelegate?.browserTab(tab, decidePolicyFor: url, isUserGesture: false, opensNewWindow: opensNewWindow) ?? true
    }

    func browserTab(_ tab: BrowserTab, createTabFor url: URL, background: Bool) -> BrowserTab? { nil }

    func browserTabDidClose(_ tab: BrowserTab) {
        dismiss(animated: true)
    }

    func presenter(for tab: BrowserTab) -> UIViewController? { self }
}
