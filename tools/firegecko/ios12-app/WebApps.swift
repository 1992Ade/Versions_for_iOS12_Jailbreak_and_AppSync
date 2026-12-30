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
    /// This version's own address, for its icons on iOS 14 and later, where
    /// FireGecko 15+ may be installed too and answers to the one above.
    static let ownScheme = "firegecko-legacy-webapp"
    static func isWebAppScheme(_ scheme: String?) -> Bool {
        [urlScheme, ownScheme].contains(scheme?.lowercased() ?? "")
    }
    /// Why the last icon wasn't added, for the message shown.
    private(set) static var lastFailure: String?

    /// Build 54 wrote scheme approvals in iOS's preferences to avoid the
    /// question "Open in FireGecko?": it had no effect. Removes them.
    static func forgetApprovals() {
        let domain = "com.apple.launchservices.schemeapproval" as CFString
        let written = (CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? [])
            .filter { $0.hasSuffix("-->\(urlScheme)") }
        guard !written.isEmpty else { return }
        for key in written {
            CFPreferencesSetValue(key as CFString, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        GeckoDiagnostics.log("webapp", "scheme approvals removed: \(written.joined(separator: " "))")
    }

    /// Installs the Home Screen web clip through MCProfileConnection, as a
    /// device management would (needs `com.apple.managedconfiguration.profiled-access`).
    static func installWebClip(for app: WebApp, icon: UIImage) -> Bool {
        lastFailure = "web clip: not available on this iOS"
        let besideOther = GeckoOS.isAtLeast(14)
        let scheme = besideOther && Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes").map { "\($0)".contains(ownScheme) } == true
            ? ownScheme : urlScheme
        let profileIdentifier = besideOther ? "com.1992ade.firegecko.legacy.webapp.\(app.id)" : app.profileIdentifier
        guard let iconData = icon.pngData(),
              let url = URL(string: "\(scheme)://open?id=\(app.id)"),
              dlopen("/System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration", RTLD_NOW) != nil,
              let connectionClass = NSClassFromString("MCProfileConnection") as? NSObject.Type else { return false }
        let clip: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": "\(profileIdentifier).clip",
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
            "PayloadIdentifier": profileIdentifier,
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
        lastFailure = error.map { "\($0.localizedDescription) (\($0.domain) \($0.code))" } ?? (identifier == nil ? "web clip: no answer from iOS" : nil)
        if let lastFailure { GeckoDiagnostics.log("webapp", "install refused: \(lastFailure)") }
        return identifier != nil && error == nil
    }
}

/// Name and icon for a new web app, found as FireGecko 15+ does: the page's
/// own `apple-touch-icon` (made for Home Screens), the site's standard one,
/// the manifest's icons, the favicon, then a letter.
@MainActor
enum WebAppMetadata {
    static func make(for tab: BrowserTab) async -> (WebApp, UIImage)? {
        guard let pageURL = tab.url else { return nil }
        return await make(pageURL: pageURL, title: tab.title, manifest: tab.webAppManifest, desktop: tab.prefersDesktopSite)
    }

    static func make(pageURL: URL, title: String?, manifest geckoManifest: [String: Any]?, desktop: Bool = false) async -> (WebApp, UIImage)? {
        guard ["http", "https"].contains(pageURL.scheme?.lowercased() ?? "") else { return nil }
        // The page's <head>, asked through Gecko: its cookies, identity and
        // network stack are those of the page on screen. Sites with a bot
        // protection refuse the same request made by iOS.
        let html = await geckoDownload(pageURL, desktop: desktop).flatMap { String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .isoLatin1) } ?? ""
        let page = HTMLHead(html: html, baseURL: pageURL)
        var manifest = geckoManifest
        if manifest == nil, let manifestURL = page.manifestURL, let data = await geckoDownload(manifestURL, desktop: desktop),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            manifest = resolve(json, relativeTo: manifestURL)
        }

        let name = ((manifest?["short_name"] as? String) ?? (manifest?["name"] as? String) ?? page.appleTitle
            ?? title ?? page.title ?? pageURL.host ?? "Web App")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let startURL = (manifest?["start_url"] as? String).flatMap { URL(string: $0) } ?? pageURL
        let scope = (manifest?["scope"] as? String).flatMap { URL(string: $0) }
        let theme = (manifest?["theme_color"] as? String) ?? page.themeColor
        let background = manifest?["background_color"] as? String

        var candidates = page.touchIcons.map { $0.with(bonus: 4000) }
        candidates += manifestIcons(manifest).map { $0.with(bonus: $0.maskable ? 1000 : 0) }
        candidates += page.icons
        if let host = pageURL.host, let scheme = pageURL.scheme {
            for file in ["apple-touch-icon.png", "apple-touch-icon-precomposed.png"] {
                if let url = URL(string: "\(scheme)://\(host)/\(file)") {
                    candidates.append(WebAppIconCandidate(url: url, size: 180, maskable: false, bonus: 2000))
                }
            }
            if let url = URL(string: "\(scheme)://\(host)/favicon.ico") {
                candidates.append(WebAppIconCandidate(url: url, size: 16, maskable: false))
            }
        }
        var icon: UIImage?
        for candidate in candidates.sorted(by: { $0.score > $1.score }).prefix(8) {
            if let image = await image(at: candidate.url, desktop: desktop) {
                GeckoDiagnostics.log("webapp", "icon \(Int(image.size.width))x\(Int(image.size.height)) \(candidate.url.absoluteString.prefix(160))")
                icon = homeScreenIcon(from: image, maskable: candidate.maskable, background: background ?? theme)
                break
            }
        }
        if icon == nil { GeckoDiagnostics.log("webapp", "no icon among \(candidates.count) address(es), page read: \(!html.isEmpty)") }
        let app = WebApp(id: WebApp.makeId(for: startURL), name: name.isEmpty ? (pageURL.host ?? "Web App") : name,
                         startURL: startURL, scope: scope, themeColor: theme, backgroundColor: background,
                         lastURL: nil)
        return (app, icon ?? letterIcon(for: app.name, color: theme))
    }

    // MARK: - Icons

    /// Through Gecko first; some large icons came incomplete that way, so a
    /// file that isn't an image is asked again through iOS.
    private static func image(at url: URL, desktop: Bool) async -> UIImage? {
        if let data = await geckoDownload(url, desktop: desktop), let image = UIImage(data: data), image.size.width >= 16 { return image }
        if let data = await download(url), let image = UIImage(data: data), image.size.width >= 16 { return image }
        return nil
    }

    private static func manifestIcons(_ manifest: [String: Any]?) -> [WebAppIconCandidate] {
        guard let icons = manifest?["icons"] as? [[String: Any]] else { return [] }
        return icons.compactMap { icon in
            guard let src = icon["src"] as? String, let url = URL(string: src) else { return nil }
            let sizes: [String]
            if let list = icon["sizes"] as? [String] {
                sizes = list
            } else if let string = icon["sizes"] as? String {
                sizes = string.split(separator: " ").map(String.init)
            } else {
                sizes = []
            }
            let size = sizes.compactMap { Int($0.lowercased().split(separator: "x").first ?? "") }.max()
                ?? (sizes.contains("any") ? 512 : 192)
            let purpose: [String]
            if let list = icon["purpose"] as? [String] {
                purpose = list
            } else {
                purpose = (icon["purpose"] as? String ?? "any").split(separator: " ").map(String.init)
            }
            guard purpose.contains("any") || purpose.contains("maskable") else { return nil }
            return WebAppIconCandidate(url: url, size: size, maskable: !purpose.contains("any"))
        }
    }

    /// An opaque square icon: iOS shows transparent pixels in black.
    private static func homeScreenIcon(from image: UIImage, maskable: Bool, background: String?) -> UIImage {
        let side: CGFloat = 180
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(cssHex: background) ?? .white
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            fill.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            let small = image.size.width * image.scale < 96
            // Round or transparent logos (common in manifests) get a margin,
            // as Safari does, instead of touching the icon's edges.
            let inset: CGFloat = maskable ? 0 : (small ? side * 0.22 : (Self.hasTransparentCorners(image) ? side * 0.12 : 0))
            let box = CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
            let ratio = min(box.width / image.size.width, box.height / image.size.height)
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            image.draw(in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                                  width: size.width, height: size.height))
        }
    }

    private static func hasTransparentCorners(_ image: UIImage) -> Bool {
        guard let cgImage = image.cgImage, cgImage.alphaInfo != .none, cgImage.alphaInfo != .noneSkipLast,
              cgImage.alphaInfo != .noneSkipFirst else { return false }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        let corners = [0, side - 1, side * (side - 1), side * side - 1]
        return corners.contains { pixels[$0 * 4 + 3] < 128 }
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

    // MARK: - Requests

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

    /// A request by Gecko, with the browser's cookies and the identity the
    /// site already sees; nil after 10 s.
    private static func geckoDownload(_ url: URL, desktop: Bool) async -> Data? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            let answer = SingleAnswer(continuation)
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { answer.give(nil) }
            Task { @MainActor in
                var request = WebRequest(uri: url.absoluteString)
                if let agent = GeckoWebsiteMode.setting(for: url, desktop: desktop).userAgentOverride {
                    request.header("User-Agent", agent)
                }
                guard let response = try? await GeckoWebExecutor.fetch(request), response.statusCode < 400,
                      let body = response.body else {
                    answer.give(nil)
                    return
                }
                response.setReadTimeout(10)
                nonisolated(unsafe) let input = body
                DispatchQueue.global(qos: .userInitiated).async {
                    input.open()
                    defer { input.close() }
                    var data = Data()
                    var buffer = [UInt8](repeating: 0, count: 32768)
                    while data.count < 6_000_000 {
                        let count = input.read(&buffer, maxLength: buffer.count)
                        if count <= 0 { break }
                        data.append(contentsOf: buffer[0..<count])
                    }
                    answer.give(data.isEmpty ? nil : data)
                }
            }
        }
    }

    private static func resolve(_ manifest: [String: Any], relativeTo base: URL) -> [String: Any] {
        var result = manifest
        for key in ["start_url", "scope"] {
            if let value = manifest[key] as? String, let url = URL(string: value, relativeTo: base) {
                result[key] = url.absoluteString
            }
        }
        if let icons = manifest["icons"] as? [[String: Any]] {
            result["icons"] = icons.map { icon -> [String: Any] in
                var icon = icon
                if let src = icon["src"] as? String, let url = URL(string: src, relativeTo: base) {
                    icon["src"] = url.absoluteString
                }
                return icon
            }
        }
        return result
    }
}

/// Resumes a continuation with the first answer only.
private final class SingleAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Never>?

    init(_ continuation: CheckedContinuation<Data?, Never>) { self.continuation = continuation }

    func give(_ data: Data?) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: data)
    }
}

struct WebAppIconCandidate {
    let url: URL
    let size: Int
    let maskable: Bool
    var bonus = 0

    func with(bonus: Int) -> WebAppIconCandidate {
        var copy = self
        copy.bonus = bonus
        return copy
    }

    /// Large icons first; very large ones lose a little so a 512 px icon
    /// is preferred over a 2000 px one.
    var score: Int {
        let fitted = size >= 180 ? 1000 - min(size - 180, 800) / 10 : size
        return fitted + bonus
    }
}

/// The few `<head>` tags a web app needs, read with regular expressions (no
/// HTML parser is available without a web view).
struct HTMLHead {
    var title: String?
    var appleTitle: String?
    var themeColor: String?
    var manifestURL: URL?
    var touchIcons: [WebAppIconCandidate] = []
    var icons: [WebAppIconCandidate] = []

    init(html: String, baseURL: URL) {
        let head = html.range(of: "</head>", options: .caseInsensitive).map { String(html[..<$0.lowerBound]) } ?? html
        if let range = head.range(of: "<title[^>]*>([^<]*)</title>", options: [.regularExpression, .caseInsensitive]) {
            let tag = String(head[range])
            title = tag.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .decodingBasicEntities
        }
        for tag in Self.tags(named: "meta", in: head) {
            let name = tag["name"]?.lowercased()
            if name == "apple-mobile-web-app-title", let value = tag["content"], !value.isEmpty {
                appleTitle = value.decodingBasicEntities
            } else if name == "theme-color", themeColor == nil, tag["media"] == nil || tag["media"]?.contains("light") == true {
                themeColor = tag["content"]
            }
        }
        for tag in Self.tags(named: "link", in: head) {
            guard let rel = tag["rel"]?.lowercased(), let href = tag["href"],
                  let url = URL(string: href.decodingBasicEntities, relativeTo: baseURL)?.absoluteURL else { continue }
            let size = (tag["sizes"] ?? "").split(separator: " ")
                .compactMap { Int($0.lowercased().split(separator: "x").first ?? "") }.max()
            if rel.contains("manifest") {
                manifestURL = url
            } else if rel.contains("apple-touch-icon") {
                touchIcons.append(.init(url: url, size: size ?? 180, maskable: false))
            } else if rel.split(separator: " ").contains("icon") {
                icons.append(.init(url: url, size: size ?? (url.pathExtension.lowercased() == "svg" ? 0 : 32), maskable: false))
            }
        }
    }

    private static func tags(named name: String, in html: String) -> [[String: String]] {
        guard let tagRegex = try? NSRegularExpression(pattern: "<\(name)\\b[^>]*>", options: .caseInsensitive),
              let attributeRegex = try? NSRegularExpression(
                  pattern: "([a-zA-Z_:-]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))") else { return [] }
        let ns = html as NSString
        return tagRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { match in
            let tag = ns.substring(with: match.range)
            let tagNS = tag as NSString
            var attributes: [String: String] = [:]
            for attribute in attributeRegex.matches(in: tag, range: NSRange(location: 0, length: tagNS.length)) {
                let key = tagNS.substring(with: attribute.range(at: 1)).lowercased()
                for group in 2...4 where attribute.range(at: group).location != NSNotFound {
                    attributes[key] = tagNS.substring(with: attribute.range(at: group))
                }
            }
            return attributes
        }
    }
}

private extension String {
    var decodingBasicEntities: String {
        replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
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
