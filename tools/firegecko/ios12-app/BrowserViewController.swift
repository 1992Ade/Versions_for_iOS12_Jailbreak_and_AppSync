// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// FireGecko's light interface for iOS 12 (Firefox for iOS needs iOS 15):
/// an address bar with the green-to-yellow loading bar, the page, and a
/// toolbar with back, forward, share, tabs and a menu. Tabs are kept between
/// launches and only loaded when shown.
final class BrowserViewController: UIViewController, UITextFieldDelegate, BrowserTabDelegate {
    private let topBar = UIView()
    private let addressField = UITextField()
    private let reloadButton = UIButton(type: .system)
    private let progressView = GradientProgressView()
    private let content = UIView()
    private let toolbar = UIToolbar()
    private lazy var backItem = UIBarButtonItem(image: Icons.image(.back), style: .plain, target: self, action: #selector(goBack))
    private lazy var forwardItem = UIBarButtonItem(image: Icons.image(.forward), style: .plain, target: self, action: #selector(goForward))
    private lazy var shareItem = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(share))
    private let tabsButton = UIButton(type: .system)
    private lazy var menuItem = UIBarButtonItem(image: Icons.image(.menu), style: .plain, target: self, action: #selector(showMenu))

    private(set) var tabs: [BrowserTab] = []
    private(set) var selected: BrowserTab?
    /// Address of a restored tab, loaded when it is first shown.
    private var restoreURLs: [ObjectIdentifier: URL] = [:]
    private static let savedTabsKey = "FireGeckoTabs"
    private static let selectedTabKey = "FireGeckoSelectedTab"

    override var preferredStatusBarStyle: UIStatusBarStyle { .default }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.bar
        view.tintColor = Palette.green.darker

        topBar.backgroundColor = Palette.bar
        addressField.backgroundColor = Palette.field
        addressField.layer.cornerRadius = 10
        addressField.font = .systemFont(ofSize: 16)
        addressField.keyboardType = .webSearch
        addressField.autocapitalizationType = .none
        addressField.autocorrectionType = .no
        addressField.returnKeyType = .go
        addressField.clearButtonMode = .whileEditing
        addressField.textAlignment = .center
        addressField.placeholder = fgLocalized("Search or enter address", "Rechercher ou saisir une adresse")
        addressField.delegate = self
        addressField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        addressField.leftViewMode = .always
        reloadButton.setTitle("↻", for: .normal)
        reloadButton.titleLabel?.font = .systemFont(ofSize: 20, weight: .medium)
        reloadButton.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        reloadButton.addTarget(self, action: #selector(reloadOrStop), for: .touchUpInside)
        addressField.rightView = reloadButton
        addressField.rightViewMode = .unlessEditing

        tabsButton.setImage(Icons.image(.tabs), for: .normal)
        tabsButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .bold)
        tabsButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        tabsButton.addTarget(self, action: #selector(showTabs), for: .touchUpInside)
        let flexible = { UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil) }
        toolbar.items = [backItem, flexible(), forwardItem, flexible(), shareItem, flexible(),
                         UIBarButtonItem(customView: tabsButton), flexible(), menuItem]
        toolbar.barTintColor = Palette.bar

        for subview in [content, topBar, progressView, toolbar] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        addressField.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(addressField)
        content.backgroundColor = .white
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 52),
            addressField.leadingAnchor.constraint(equalTo: topBar.safeAreaLayoutGuide.leadingAnchor, constant: 10),
            addressField.trailingAnchor.constraint(equalTo: topBar.safeAreaLayoutGuide.trailingAnchor, constant: -10),
            addressField.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            addressField.heightAnchor.constraint(equalToConstant: 38),
            progressView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 3),
            content.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: toolbar.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        progressView.alpha = 0

        restoreTabs()
        NotificationCenter.default.addObserver(self, selector: #selector(saveTabs),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(unloadBackgroundTabs),
                                               name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    // MARK: - Tabs

    /// The open tabs, written at once on every change: the user defaults alone
    /// lost them when the app was closed from the app switcher (cfprefsd had
    /// not written them before the process ended).
    private static var tabsFile: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let bundleIdentifier = Bundle.main.bundleIdentifier else { return nil }
        let directory = caches.appendingPathComponent(bundleIdentifier, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("tabs.json")
    }
    private var lastSavedTabs: (urls: [String], selected: Int)?

    private func restoreTabs() {
        var saved = (UserDefaults.standard.stringArray(forKey: Self.savedTabsKey) ?? []).compactMap { URL(string: $0) }
        var savedSelection = UserDefaults.standard.integer(forKey: Self.selectedTabKey)
        if let file = Self.tabsFile, let data = try? Data(contentsOf: file),
           let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let urls = state["urls"] as? [String] {
            saved = urls.compactMap { URL(string: $0) }
            savedSelection = state["selected"] as? Int ?? 0
        }
        FGBreadcrumb("tabs: restoring \(saved.count)")
        for url in saved {
            let tab = makeTab()
            restoreURLs[ObjectIdentifier(tab)] = url
            tabs.append(tab)
        }
        if tabs.isEmpty {
            select(addTab(loading: nil))
            addressField.becomeFirstResponder()
        } else {
            let index = min(max(savedSelection, 0), tabs.count - 1)
            select(tabs[index])
        }
    }

    @objc func saveTabs() {
        let urls = tabs.compactMap { tab -> String? in
            (tab.currentOrRequestedURL ?? restoreURLs[ObjectIdentifier(tab)]).flatMap {
                ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0.absoluteString : nil
            }
        }
        let selection = selected.flatMap { tabs.firstIndex(of: $0) } ?? 0
        if let last = lastSavedTabs, last.urls == urls, last.selected == selection { return }
        lastSavedTabs = (urls, selection)
        if let file = Self.tabsFile,
           let data = try? JSONSerialization.data(withJSONObject: ["urls": urls, "selected": selection]) {
            try? data.write(to: file, options: .atomic)
        }
        UserDefaults.standard.set(urls, forKey: Self.savedTabsKey)
        UserDefaults.standard.set(selection, forKey: Self.selectedTabKey)
        UserDefaults.standard.synchronize()
        FGBreadcrumb("tabs: saved \(urls.count)")
    }

    /// Memory warning (iPhone 5s: 1 GB): the tabs not shown close their Gecko
    /// window and load their page again when shown, as Safari does. Several
    /// tabs with YouTube ended in a crash after a series of memory warnings.
    @objc func unloadBackgroundTabs() {
        var count = 0
        for tab in tabs where tab !== selected {
            if let url = tab.unload() {
                restoreURLs[ObjectIdentifier(tab)] = url
                count += 1
            }
        }
        FGBreadcrumb("memory: \(count) background tab(s) unloaded")
    }

    private func makeTab() -> BrowserTab {
        let tab = BrowserTab()
        tab.delegate = self
        return tab
    }

    @discardableResult
    func addTab(loading url: URL?, after parent: BrowserTab? = nil) -> BrowserTab {
        let tab = makeTab()
        if let parent, let index = tabs.firstIndex(of: parent) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        FGBreadcrumb("tabs: new tab \(tab.debugId)\(parent.map { " (opened by \($0.debugId))" } ?? ""), \(tabs.count) tabs")
        if let url { tab.load(url) }
        updateTabCount()
        return tab
    }

    func select(_ tab: BrowserTab) {
        guard selected !== tab else { return }
        FGBreadcrumb("tabs: select \(tab.debugId)\(selected.map { " (was \($0.debugId))" } ?? "")")
        selected?.takeThumbnail()
        selected?.removeFromSuperview()
        selected = tab
        tab.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tab)
        NSLayoutConstraint.activate([
            tab.topAnchor.constraint(equalTo: content.topAnchor),
            tab.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            tab.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            tab.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        if let url = restoreURLs.removeValue(forKey: ObjectIdentifier(tab)), tab.currentOrRequestedURL == nil {
            tab.load(url)
        }
        updateTabCount()
        browserTabDidChange(tab)
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(of: tab) else { return }
        FGBreadcrumb("tabs: close \(tab.debugId)")
        tabs.remove(at: index)
        restoreURLs.removeValue(forKey: ObjectIdentifier(tab))
        if selected === tab {
            tab.removeFromSuperview()
            selected = nil
            if tabs.isEmpty {
                select(addTab(loading: nil))
                addressField.becomeFirstResponder()
            } else {
                select(tabs[min(index, tabs.count - 1)])
            }
        }
        updateTabCount()
        saveTabs()
    }

    func openInNewTab(_ url: URL) {
        select(addTab(loading: url, after: selected))
    }

    private func updateTabCount() {
        tabsButton.setTitle(tabs.count > 1 ? "\(tabs.count)" : nil, for: .normal)
    }

    // MARK: - Address bar

    func textFieldDidBeginEditing(_ textField: UITextField) {
        textField.textAlignment = .left
        textField.text = selected?.url.flatMap { $0.absoluteString == "about:blank" ? nil : $0.absoluteString }
        textField.selectAll(nil)
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        textField.textAlignment = .center
        updateAddress()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let text = (textField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        textField.resignFirstResponder()
        guard !text.isEmpty, let url = Self.url(forInput: text) else { return true }
        if selected == nil { select(addTab(loading: nil)) }
        selected?.load(url)
        return true
    }

    /// An address, or a Google search for anything else.
    static func url(forInput text: String) -> URL? {
        if text.contains("://"), let url = URL(string: text) { return url }
        let looksLikeAddress = !text.contains(" ") && (text.contains(".") || text.hasPrefix("localhost"))
        if looksLikeAddress, let url = URL(string: "https://" + text) { return url }
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "client", value: "firefox-b-m"), URLQueryItem(name: "q", value: text)]
        return components?.url
    }

    private func updateAddress() {
        guard !addressField.isEditing else { return }
        guard let url = selected?.url, url.absoluteString != "about:blank" else {
            addressField.text = nil
            return
        }
        // The host, as Safari shows it; the full address while editing.
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        addressField.text = host
    }

    // MARK: - Toolbar

    @objc private func goBack() { selected?.goBack() }
    @objc private func goForward() { selected?.goForward() }

    @objc private func reloadOrStop() {
        guard let tab = selected else { return }
        tab.isLoading ? tab.stopLoading() : tab.reload()
    }

    @objc private func share() {
        guard let url = selected?.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: [AddToHomeScreenActivity(browser: self)])
        sheet.popoverPresentationController?.barButtonItem = shareItem
        present(sheet, animated: true)
    }

    @objc private func showTabs() {
        selected?.takeThumbnail()
        let list = TabListViewController(browser: self)
        let navigation = UINavigationController(rootViewController: list)
        navigation.modalPresentationStyle = .fullScreen
        present(navigation, animated: true)
    }

    @objc private func showMenu() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: fgLocalized("New Tab", "Nouvel onglet"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.select(self.addTab(loading: nil, after: self.selected))
            self.addressField.becomeFirstResponder()
        })
        if let tab = selected, tab.url.map({ ["http", "https"].contains($0.scheme?.lowercased() ?? "") }) == true {
            let desktopTitle = tab.prefersDesktopSite
                ? fgLocalized("Request Mobile Site", "Version mobile du site")
                : fgLocalized("Request Desktop Site", "Version ordinateur du site")
            sheet.addAction(UIAlertAction(title: desktopTitle, style: .default) { _ in
                tab.setDesktopSite(!tab.prefersDesktopSite)
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Add to Home Screen", "Sur l’écran d’accueil"), style: .default) { [weak self] _ in
                self?.addToHomeScreen()
            })
        }
        sheet.addAction(UIAlertAction(title: fgLocalized("Diagnostic Journal", "Journal de diagnostic"), style: .default) { [weak self] _ in
            let navigation = UINavigationController(rootViewController: DiagnosticsViewController())
            self?.present(navigation, animated: true)
        })
        sheet.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = menuItem
        present(sheet, animated: true)
    }

    // MARK: - Web apps

    func addToHomeScreen() {
        guard let tab = selected else { return }
        Task { @MainActor in
            guard let made = await WebAppMetadata.make(for: tab) else { return }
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
                self?.install(app, icon: icon)
            })
            topPresented.present(alert, animated: true)
        }
    }

    private func install(_ app: WebApp, icon: UIImage) {
        WebAppStore.shared.save(app)
        // The web app starts with the browser's cookies for its site (signed
        // in, and with the clearance bot protections gave the browser).
        if let host = app.startURL.host {
            let contextId = app.contextId
            Task { _ = try? await GeckoStorageController.copySiteCookies(host: host, toSessionContextId: contextId) }
        }
        let installed = WebAppInstaller.installWebClip(for: app, icon: icon)
        GeckoDiagnostics.log("webapp", "\(app.name) \(app.startURL) installed=\(installed)")
        let alert = UIAlertController(
            title: installed ? fgLocalized("Added", "Ajouté") : fgLocalized("Not added", "Non ajouté"),
            message: installed
                ? fgLocalized("“\(app.name)” is on your Home Screen.", "« \(app.name) » est sur votre écran d’accueil.")
                : fgLocalized("iOS refused to add the icon.", "iOS a refusé d’ajouter l’icône."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        topPresented.present(alert, animated: true)
    }

    /// From the Home Screen icon (`firegecko-webapp://open?id=…`).
    func openWebApp(id: String) {
        guard let app = WebAppStore.shared.apps[id] else { return }
        if let current = presentedViewController as? WebAppViewController {
            if current.app.id == id { return }
            current.dismiss(animated: false)
        } else if presentedViewController != nil {
            dismiss(animated: false)
        }
        let controller = WebAppViewController(app: app)
        controller.browser = self
        present(controller, animated: false)
    }

    // MARK: - BrowserTabDelegate

    func browserTabDidChange(_ tab: BrowserTab) {
        guard tab === selected else { return }
        updateAddress()
        backItem.isEnabled = tab.canGoBack
        forwardItem.isEnabled = tab.canGoForward
        reloadButton.setTitle(tab.isLoading ? "✕" : "↻", for: .normal)
        progressView.set(progress: CGFloat(tab.progress), loading: tab.isLoading)
        saveTabs()
    }

    private static let geckoSchemes: Set<String> = [
        "http", "https", "about", "data", "blob", "file", "view-source", "moz-extension", "javascript",
    ]

    func browserTab(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        if Self.geckoSchemes.contains(scheme) {
            // A tap on a t.me link with Telegram installed: offer Telegram.
            if isUserGesture || opensNewWindow, let appURL = GeckoExternalApps.telegramAppURL(for: url),
               await GeckoExternalApps.askToOpenInstead(appURL, from: self) {
                return false
            }
            return true
        }
        switch scheme {
        case "resource", "chrome", "moz-icon":
            break
        case "mailto", "tel", "sms", "facetime", "facetime-audio":
            FGBreadcrumb("leaving for another app: \(scheme): link (no question)")
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        default:
            await GeckoExternalApps.open(url, from: self) { tab.load($0) }
        }
        return false
    }

    func browserTab(_ tab: BrowserTab, createTabFor url: URL, background: Bool) -> BrowserTab? {
        let child = addTab(loading: nil, after: tab)
        if !background { select(child) }
        return child
    }

    func browserTabDidClose(_ tab: BrowserTab) {
        close(tab)
    }

    func presenter(for tab: BrowserTab) -> UIViewController? { self }
}

private extension UIColor {
    /// The gecko's green, a little darker for icons on a light bar.
    var darker: UIColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return UIColor(hue: hue, saturation: saturation, brightness: brightness * 0.75, alpha: alpha)
    }
}

/// "Add to Home Screen" in the share sheet.
private final class AddToHomeScreenActivity: UIActivity {
    private weak var browser: BrowserViewController?

    init(browser: BrowserViewController) {
        self.browser = browser
        super.init()
    }

    override var activityTitle: String? { fgLocalized("Add to Home Screen", "Sur l’écran d’accueil") }
    override var activityImage: UIImage? { Icons.image(.plus, size: 30) }
    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("com.1992ade.firegecko.addtohome") }
    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { true }

    override func perform() {
        let browser = self.browser
        activityDidFinish(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated { browser?.addToHomeScreen() }
        }
    }
}

/// The open tabs, with a picture of each page.
final class TabListViewController: UITableViewController {
    private weak var browser: BrowserViewController?

    init(browser: BrowserViewController) {
        self.browser = browser
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = fgLocalized("Tabs", "Onglets")
        tableView.rowHeight = 76
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "tab")
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: Icons.image(.plus), style: .plain, target: self, action: #selector(newTab))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        navigationController?.navigationBar.tintColor = Palette.green
    }

    @objc private func newTab() {
        guard let browser else { return }
        browser.select(browser.addTab(loading: nil))
        dismiss(animated: true)
    }

    @objc private func done() {
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        browser?.tabs.count ?? 0
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "tab")
        guard let tab = browser?.tabs[indexPath.row] else { return cell }
        let address = tab.url?.absoluteString == "about:blank" ? nil : tab.url?.host
        cell.textLabel?.text = tab.title?.isEmpty == false ? tab.title : (address ?? fgLocalized("New Tab", "Nouvel onglet"))
        cell.detailTextLabel?.text = address
        cell.detailTextLabel?.textColor = Palette.secondaryText
        cell.imageView?.image = tab.thumbnail.map { Self.square($0) }
        cell.accessoryType = tab === browser?.selected ? .checkmark : .none
        cell.tintColor = Palette.green
        return cell
    }

    private static func square(_ image: UIImage) -> UIImage {
        let side: CGFloat = 60
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let ratio = side / max(image.size.width, 1)
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: image.size.height * ratio))
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let browser else { return }
        browser.select(browser.tabs[indexPath.row])
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, let browser else { return }
        browser.close(browser.tabs[indexPath.row])
        tableView.reloadData()
    }
}

extension BrowserViewController: WebAppHost {
    func webApp(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool {
        await browserTab(tab, decidePolicyFor: url, isUserGesture: isUserGesture, opensNewWindow: opensNewWindow)
    }
}
