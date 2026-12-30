#!/usr/bin/env python3
"""FireGecko's changes to Firefox 36's sources, applied by build-ff36.sh after
the gecko-patches. Every replacement must match exactly once, or the build
stops: a fix can't be silently skipped.

Usage: firegecko-fixes.py <firefox-ios source folder>
"""
import re
import sys

SRC = sys.argv[1]


def edit(path, *changes):
    full = f"{SRC}/{path}"
    text = open(full, encoding="utf-8").read()
    for old, new in changes:
        found = text.count(old)
        if found != 1:
            sys.exit(f"error: {path}: expected once, found {found} times:\n{old}")
        text = text.replace(old, new)
    open(full, "w", encoding="utf-8").write(text)
    print(f"FireGecko fixes: {path} ({len(changes)})")


def cut(path, start, end, new=""):
    """Replaces from `start` up to (not including) `end`."""
    full = f"{SRC}/{path}"
    text = open(full, encoding="utf-8").read()
    if text.count(start) != 1:
        sys.exit(f"error: {path}: start found {text.count(start)} times:\n{start}")
    a = text.index(start)
    b = text.find(end, a + len(start))
    if b < 0:
        sys.exit(f"error: {path}: end not found:\n{end}")
    open(full, "w", encoding="utf-8").write(text[:a] + new + text[b:])
    print(f"FireGecko fixes: {path} (cut)")


# --- Share: crash on every page.
# The 1Password extension asserts that the page is a WKWebView; with Gecko it
# is not, and the exception stopped the app before the share sheet showed.
# The print renderer needs WebKit's print formatter too.
SHARE = "Client/Frontend/Share/ShareExtensionHelper.swift"
edit(SHARE,
     ("import OnePasswordExtension\n", "import MobileCoreServices\nimport UIKit\n"),
     ("    fileprivate var onePasswordExtensionItem: NSExtensionItem!\n", ""),
     ("""        if let tab = selectedTab {
            activityItems.append(TabPrintPageRenderer(tab: tab))
        }

""", ""),
     ("""        // This needs to be ready by the time the share menu has been displayed and
        // activityViewController(activityViewController:, activityType:) is called,
        // which is after the user taps the button. So a million cycles away.
        findLoginExtensionItem()

""", ""),
     ("""            if self.isPasswordManager(activityType: activityType) {
                if let logins = returnedItems {
                    self.fillPasswords(logins as [AnyObject])
                }
            }

""", ""),
     ("""        if isPasswordManager(activityType: activityType) {
            return onePasswordExtensionItem
        } else if isOpenByCopy""", """        if isOpenByCopy"""),
     ("""        if isPasswordManager(activityType: activityType) {
            return browserFillIdentifier
        } else if isOpenByCopy""", """        if isOpenByCopy"""),
     ("        return activityType == nil ? browserFillIdentifier : kUTTypeURL as String", "        return kUTTypeURL as String"),
     ("""    fileprivate let browserFillIdentifier = "org.appextension.fill-browser-action"\n""", ""))
cut(SHARE, "    private func isPasswordManager(", "    private func isOpenByCopy(")
text = open(f"{SRC}/{SHARE}", encoding="utf-8").read()
text = text[:text.index("private extension ShareExtensionHelper {")].rstrip() + "\n"
for leftover in ("OnePassword", "isPasswordManager", "findLogin", "fillPasswords", "browserFill"):
    if leftover in text:
        sys.exit(f"error: {SHARE}: {leftover} is still used")
open(f"{SRC}/{SHARE}", "w", encoding="utf-8").write(text)

# --- Tour: shown again. "Seen" was Firefox's own pref, kept in
# /var/mobile/Library/Preferences (no app container on a jailbreak): already
# set by older builds, and kept when the app is deleted.
BVC = "Client/Frontend/Browser/BrowserViewController.swift"
edit(BVC,
     ("    fileprivate var shouldShowIntroScreen: Bool { profile.prefs.intForKey(PrefsKeys.IntroSeen) == nil }",
      "    fileprivate var shouldShowIntroScreen: Bool { FireGeckoTour.shouldShow }"),
     ("            self.profile.prefs.setInt(1, forKey: PrefsKeys.IntroSeen)\n",
      "            self.profile.prefs.setInt(1, forKey: PrefsKeys.IntroSeen)\n            FireGeckoTour.markSeen()\n"))

WELCOME = "Client/Frontend/Intro/IntroScreenWelcomeView.swift"
edit(WELCOME,
     ("""        let imgView = UIImageView(image: UIImage(named: "tour-Welcome"))
        imgView.contentMode = .center
        imgView.clipsToBounds = true
""", """        // FireGecko's icon (the launch screen's), in place of Firefox's logo.
        let imgView = UIImageView(image: UIImage(named: "splash"))
        imgView.contentMode = .scaleAspectFit
        imgView.clipsToBounds = true
"""),
     ("        label.text = Strings.CardTitleWelcome", '        label.text = fgLocalized("Welcome to FireGecko", "Bienvenue dans FireGecko")'),
     ("        label.numberOfLines = 2", "        label.numberOfLines = 0"),
     ("""        titleImageViewPage1.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }""", """        titleImageViewPage1.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(150)
        }"""))
SYNC = "Client/Frontend/Intro/IntroScreenSyncView.swift"
edit(SYNC,
     ('UIImageView(image: #imageLiteral(resourceName: "tour-sync-v2"))', 'UIImageView(image: UIImage(named: "splash"))'),
     ("        label.font = UIFont.systemFont(ofSize: 22, weight: .regular)", "        label.font = UIFont.systemFont(ofSize: 17, weight: .regular)"),
     ("        let titleLabelHeight = 100", "        let titleLabelHeight = 60"),
     ("        let descriptionLabelHeight = 100", "        let descriptionLabelHeight = 130"),
     ("        let titleImageHeight = screenSize.height > 600 ? 300 : 200", "        let titleImageHeight = screenSize.height > 600 ? 180 : 120"),
     # iOS 12 has no system-wide dark mode to follow: Light or Dark only.
     ("""        let control = UISegmentedControl(items: [
            fgLocalized("Light", "Clair"),
            fgLocalized("Dark", "Sombre"),
            fgLocalized("Auto", "Auto"),
        ])
        if ThemeManager.instance.systemThemeIsOn {""",
      """        var choices = [fgLocalized("Light", "Clair"), fgLocalized("Dark", "Sombre")]
        if GeckoOS.isAtLeast(13) { choices.append("Auto") }
        let control = UISegmentedControl(items: choices)
        if GeckoOS.isAtLeast(13), ThemeManager.instance.systemThemeIsOn {"""))

# --- Firefox account: the last ways in ("Send to Device").
edit("Client/Frontend/Widgets/PhotonActionSheet/PageActionMenu.swift",
     ("section3.insert(contentsOf: [copyURL, sendToDevice], at: 0)", "section3.insert(contentsOf: [copyURL], at: 0)"))
cut("Client/Frontend/Widgets/PhotonActionSheet/PageActionMenu.swift",
    "        let sendToDevice = PhotonActionSheetItem(", "        let sharePage = PhotonActionSheetItem(")
MORE = "Client/Frontend/Browser/Tabs/TabMoreMenuViewController.swift"
edit(MORE,
     ("""                                        Strings.ShareContextMenuTitle,
                                        Strings.SendToDeviceTitle]""", """                                        Strings.ShareContextMenuTitle]"""),
     ("""                                                 UIImageView(image: UIImage.templateImageNamed("menu-Send")),
                                                 UIImageView(image: UIImage.templateImageNamed("menu-Send-to-Device"))]""",
      """                                                 UIImageView(image: UIImage.templateImageNamed("menu-Send"))]"""),
     ("        if section == 0 { return 3 }", "        if section == 0 { return 2 }"),
     ("""            case 2:
                dismissMenu()
                chronTabsTrayDelegate?.closeTabTray()
                viewModel.sendToDevice()
""", ""))
edit("Client/Frontend/Browser/TabPeekViewController.swift",
     ("            self.hasRemoteClients = !clientGUIDs.isEmpty", "            self.hasRemoteClients = false // FireGecko: no Firefox account"))
edit("Extensions/ShareTo/ShareViewController.swift",
     ("""            makeSeparator(addTo: stackView)
            makeActionRow(addTo: stackView, label: Strings.ShareSendToDevice, imageName: "menu-Send-to-Device", action: #selector(actionSendToDevice), hasNavigation: true)
""", ""))

# --- Texts: FireGecko, not Firefox, wherever Firefox names itself.
edit("Client/Frontend/Strings.swift",
     ("    return NSLocalizedString(key, tableName: tableName, bundle: Strings.bundle, value: value, comment: comment)",
      """    return NSLocalizedString(key, tableName: tableName, bundle: Strings.bundle, value: value, comment: comment)
        .replacingOccurrences(of: "Firefox", with: "FireGecko")"""))

# --- Clearing: two screens still cleared WebKit's data, that is nothing.
# Gecko's data for the browser only; each web app keeps its own.
CLEAR = """Task {
                try? await GeckoStorageController.clearData(
                    flags: GeckoStorageClearFlags.cookies | GeckoStorageClearFlags.authSessions
                        | GeckoStorageClearFlags.domStorages | GeckoStorageClearFlags.allCaches,
                    defaultContextOnly: true)
            }"""
edit("Client/Frontend/Library/HistoryPanel.swift",
     ("import WebKit\n", "import WebKit\nimport GeckoView\n"),
     ("            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast, completionHandler: {})",
      "            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast, completionHandler: {})\n            " + CLEAR))
edit("Client/Frontend/Settings/WebsiteDataManagementViewController.swift",
     ("import WebKit\n", "import WebKit\nimport GeckoView\n"),
     ("        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in",
      "        " + CLEAR + "\n        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in"))

# --- Licenses page: FireGecko first, then what it is made from.
edit("Client/Assets/About/Licenses.html",
     ("""<h2>Firefox for iOS</h2>
<p class="link"><a href="https://github.com/mozilla/firefox-ios">github.com/mozilla/firefox-ios</a></p>
""", """<h2>FireGecko</h2>
<p class="link"><a href="https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync">github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync</a></p>
<p>FireGecko is an independent project, not made or endorsed by Mozilla. It is built from the projects below; the text of the Mozilla Public License 2.0, which covers Firefox and Gecko, follows.</p>
<ul>
<li>the interface of Firefox for iOS 36, by Mozilla (MPL 2.0): <a href="https://github.com/mozilla-mobile/firefox-ios">github.com/mozilla-mobile/firefox-ios</a></li>
<li>the Gecko engine, by Mozilla (MPL 2.0): <a href="https://github.com/mozilla-firefox/firefox">github.com/mozilla-firefox/firefox</a></li>
<li>Reynard, the port of Gecko to iOS, by Minh Ton (under its own licence, in its repository): <a href="https://github.com/minh-ton/reynard-browser">github.com/minh-ton/reynard-browser</a></li>
</ul>
<p>Firefox and Mozilla are trademarks of the Mozilla Foundation.</p>
"""))

# --- Web apps: this version's own address too (WebAppInstaller.ownScheme).
edit("Client/Info.plist",
     ("\t\t\t\t<string>firegecko-webapp</string>\n",
      "\t\t\t\t<string>firegecko-webapp</string>\n\t\t\t\t<string>firegecko-legacy-webapp</string>\n"))

# --- Tour: the web app tutorial (FireGeckoWebAppCard), between the welcome
# card and the theme card.
edit("Client/Frontend/Intro/IntroViewController.swift",
     ("    // Closure delegate\n    var didFinishClosure",
      "    private lazy var webAppCard = FireGeckoWebAppCard()\n    // Closure delegate\n    var didFinishClosure"),
     ("        view.addSubview(syncCard)\n        view.addSubview(welcomeCard)\n",
      """        view.addSubview(syncCard)
        view.addSubview(webAppCard)
        view.addSubview(welcomeCard)
        webAppCard.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        webAppCard.nextClosure = { [weak self] in
            UIView.animate(withDuration: 0.3, animations: {
                self?.webAppCard.alpha = 0
            }) { _ in
                self?.webAppCard.isHidden = true
            }
        }
"""))
