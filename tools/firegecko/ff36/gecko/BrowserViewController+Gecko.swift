// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import Shared
import UIKit
import WebKit

/// Gecko counterpart of Firefox 36's WKNavigationDelegate / WKUIDelegate
/// (BrowserViewController+WebViewDelegates.swift and TabManager's), ported
/// from FireGecko for iOS 15 (app/GeckoEngine/BrowserViewController+Gecko.swift).
/// Page state (URL, title, progress, back/forward) reaches the BVC through
/// KVO on TabWebView, as with WebKit.
extension BrowserViewController: GeckoWebViewNavigationDelegate {
    private static let geckoSchemes: Set<String> = [
        "http", "https", "about", "data", "blob", "file", "view-source", "moz-extension", "javascript",
    ]

    func geckoWebView(_ webView: GeckoWebView, decidePolicyFor url: URL, isUserGesture: Bool,
                      opensNewWindow: Bool) async -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        if Self.geckoSchemes.contains(scheme) {
            // A tap on a t.me link with Telegram installed: ask to open the
            // channel in Telegram (as Safari does); otherwise show the page.
            if isUserGesture || opensNewWindow, let appURL = GeckoExternalApps.telegramAppURL(for: url),
               await GeckoExternalApps.askToOpenInstead(appURL, from: self) {
                return false
            }
            if !opensNewWindow, scheme == "http" || scheme == "https", let tab = tabManager[webView] {
                tab.changedUserAgent = Tab.ChangeUserAgent.contains(url: url)
            }
            return true
        }

        switch scheme {
        case "internal", "resource", "chrome", "moz-icon":
            // Firefox's own pages (the home page is drawn over Gecko): never another app.
            break
        default:
            await GeckoExternalApps.open(url, from: self) { webView.load(URLRequest(url: $0)) }
        }
        return false
    }

    func geckoWebView(_ webView: GeckoWebView, didStartLoading url: URL?) {
        guard let tab = tabManager[webView] else { return }
        tab.contentBlocker?.clearPageStats()
        guard tabManager.selectedTab === tab else { return }
        updateFindInPageVisibility(visible: false)
        // Reader mode isn't available on Gecko pages.
        urlBar.updateReaderModeState(ReaderModeState.unavailable)
        if let url, !url.isReaderModeURL {
            hideReaderModeBar(animated: false)
        }
    }

    func geckoWebView(_ webView: GeckoWebView, didCommit url: URL) {
        guard let tab = tabManager[webView] else { return }
        let previous = tab.url
        let wasBlank = previous == nil || previous?.absoluteString == "about:blank"
        let wasHome = previous.flatMap { InternalURL($0)?.isAboutHomeURL } ?? false
        let isHome = InternalURL(url)?.isAboutHomeURL ?? false
        tab.url = url
        tab.contentBlocker?.notifyContentBlockingChanged()
        scrollController.resetZoomState()
        guard tab === tabManager.selectedTab else { return }
        let isBlank = url.absoluteString == "about:blank"
        // From the home page to a page (or back), or from a new window's
        // about:blank to its page: swap the native home panel for the page and
        // show the page's address as soon as it commits (with Gecko, the home
        // panel otherwise covered a loaded page until the screen was redrawn).
        if wasHome != isHome || (wasBlank && !isBlank) || !isHome {
            updateUIForReaderHomeStateForTab(tab, focusUrlBar: wasHome != isHome)
        }
    }

    func geckoWebView(_ webView: GeckoWebView, didFinishLoading success: Bool) {
        guard let tab = tabManager[webView] else { return }
        navigateInTab(tab: tab, to: nil, webViewStatus: .finishedNavigation)
        if tab.consecutiveCrashes > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(5)) {
                if tab.consecutiveCrashes > 0 { tab.consecutiveCrashes = 0 }
            }
        }
    }

    func geckoWebView(_ webView: GeckoWebView, didFailWith error: NSError) {
        // Gecko shows its own error page inside the content (about:neterror / about:certerror).
    }

    func geckoWebView(_ webView: GeckoWebView, createWebViewFor url: URL, background: Bool) -> GeckoWebView? {
        guard let parentTab = tabManager[webView] else { return nil }
        if let currentTab = tabManager.selectedTab {
            screenshotHelper.takeScreenshot(currentTab)
            tabManager.storeScreenshot(tab: currentTab)
        }
        // TabManager selects the new tab a moment later, as with WebKit.
        let newTab = tabManager.addPopupForParentTab(bvc: self, parentTab: parentTab,
                                                     configuration: WKWebViewConfiguration())
        newTab.url = URL(string: "about:blank")
        return newTab.webView
    }

    func geckoWebViewDidClose(_ webView: GeckoWebView) {
        guard let tab = tabManager[webView] else { return }
        tabManager.removeTabAndUpdateSelectedIndex(tab)
    }

    func geckoWebViewContentProcessDidTerminate(_ webView: GeckoWebView) {
        guard let tab = tabManager.selectedTab, tab.webView === webView else { return }
        tab.consecutiveCrashes += 1
        if tab.consecutiveCrashes < 3 {
            _ = webView.reload()
        } else {
            tab.consecutiveCrashes = 0
        }
    }

    /// Long press on a link or an image: the light app's menu (the actions of
    /// FireGecko 15+), with Firefox's private tabs.
    func geckoWebView(_ webView: GeckoWebView, contextMenuFor element: ContextElement, at point: CGPoint) {
        guard let tab = tabManager[webView] else { return }
        func url(_ value: String?) -> URL? {
            value.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        }
        let image = element.type == .image ? url(element.srcUri) : nil
        let link = url(element.linkUri)
        guard image != nil || link != nil else { return }
        FGBreadcrumb("context menu (\(image != nil ? "image" : "link"))")

        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if let link {
            sheet.addAction(UIAlertAction(title: Strings.ContextMenuOpenInNewTab, style: .default) { [weak self] _ in
                self?.tabManager.addTab(URLRequest(url: link), afterTab: tab, isPrivate: tab.isPrivate)
            })
            if !tab.isPrivate {
                sheet.addAction(UIAlertAction(title: Strings.ContextMenuOpenInNewPrivateTab, style: .default) { [weak self] _ in
                    self?.tabManager.addTab(URLRequest(url: link), afterTab: tab, isPrivate: true)
                })
            }
            sheet.addAction(UIAlertAction(title: Strings.ContextMenuCopyLink, style: .default) { _ in
                UIPasteboard.general.url = link
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Share Link", "Partager le lien"), style: .default) { [weak self] _ in
                self?.shareFromContextMenu([link], webView: webView, at: point)
            })
        }
        if let image {
            sheet.addAction(UIAlertAction(title: fgLocalized("Open Image in New Tab", "Ouvrir l'image dans un nouvel onglet"), style: .default) { [weak self] _ in
                self?.tabManager.addTab(URLRequest(url: image), afterTab: tab, isPrivate: tab.isPrivate)
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Save to Photos", "Enregistrer dans Photos"), style: .default) { _ in
                Self.fetchContextImage(image) { UIImageWriteToSavedPhotosAlbum($0, nil, nil, nil) }
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Copy Image", "Copier l'image"), style: .default) { _ in
                Self.fetchContextImage(image) { UIPasteboard.general.image = $0 }
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Copy Image Address", "Copier l'adresse de l'image"), style: .default) { _ in
                UIPasteboard.general.url = image
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Share Image", "Partager l'image"), style: .default) { [weak self] _ in
                Self.fetchContextImage(image) { self?.shareFromContextMenu([$0], webView: webView, at: point) }
            })
        }
        sheet.addAction(UIAlertAction(title: Strings.CancelString, style: .cancel))
        sheet.popoverPresentationController?.sourceView = webView
        sheet.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
        present(sheet, animated: true)
    }

    private func shareFromContextMenu(_ items: [Any], webView: UIView, at point: CGPoint) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = webView
        sheet.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
        present(sheet, animated: true)
    }

    /// The image's data (iOS 12: completion-handler URLSession).
    private static func fetchContextImage(_ url: URL, then use: @escaping @MainActor (UIImage) -> Void) {
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { use(image) } }
        }.resume()
    }

    /// A file Gecko doesn't show: the light app's downloads (ask, copy the
    /// stream with progress into /var/mobile/Documents/FireGecko/Downloads,
    /// then say where it is, with Share…).
    func geckoWebView(_ webView: GeckoWebView, didReceiveDownload response: WebResponse) {
        GeckoDiagnostics.log("download", String(response.uri.prefix(160)))
        FireGeckoDownloads.shared.start(response, from: presentedViewController ?? self)
    }

    // A page (a <video>, or any element) entered or left DOM fullscreen.
    // Firefox 36 never did this with Gecko, so the content stayed boxed inside
    // the toolbars and its zoom ran away. Give Gecko the whole screen while
    // fullscreen, and put the chrome back on exit.
    func geckoWebView(_ webView: GeckoWebView, didChangeFullScreen fullScreen: Bool) {
        guard tabManager[webView] === tabManager.selectedTab else { return }
        setGeckoFullScreen(fullScreen)
        if fullScreen {
            let button = GeckoFullScreenExitButton.show(over: webView, in: view)
            webView.onTouch = { [weak button] in button?.appear() }
        } else {
            GeckoFullScreenExitButton.remove(from: view)
            webView.onTouch = nil
        }
        // The sizes once laid out: a video of the wrong size shows here.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak webView] in
            MainActor.assumeIsolated {
                guard let self, let webView else { return }
                GeckoDiagnostics.log("fullscreen", "\(fullScreen ? "enter" : "exit") \(webView.url?.host ?? "?") screen \(self.view.bounds.size) page view \(webView.frame) in \(self.webViewContainer.frame)")
            }
        }
    }

    /// Hides the toolbars and status bar and lets the content fill the screen
    /// while a page is in fullscreen (a fullscreen <video>), and restores the
    /// chrome and the page's zoom on exit.
    func setGeckoFullScreen(_ on: Bool) {
        guard isGeckoFullScreen != on else { return }
        isGeckoFullScreen = on
        if on {
            // The toolbars must be fully shown (not mid-scroll) before we hide
            // them, or their saved frames are wrong when they come back.
            scrollController.showToolbars(animated: false)
        }
        header.isHidden = on
        footer.isHidden = on
        statusBarOverlay.isHidden = on
        // The home panel, if any, must not sit over a fullscreen video.
        firefoxHomeViewController?.view.isHidden = on
        setNeedsStatusBarAppearanceUpdate()
        view.setNeedsUpdateConstraints()
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        if !on {
            // Return any runaway pinch zoom to the page's own scale.
            scrollController.resetZoomState()
        }
    }
}

extension BrowserViewController {
    /// Called from didReceiveMemoryWarning: the tabs not shown free their page.
    func unloadHiddenGeckoTabs() {
        let count = tabManager.tabs.compactMap { $0.webView }.filter { $0.unloadIfHidden() }.count
        FGBreadcrumb("memory: \(count) background tab(s) unloaded")
    }
}

/// ✕ over a fullscreen page: leaves fullscreen whatever the page shows (its
/// own button can be off screen). Fades out; a touch brings it back.
final class GeckoFullScreenExitButton: UIButton {
    private weak var webView: GeckoWebView?
    private var hideTimer: Timer?

    static func show(over webView: GeckoWebView, in view: UIView) -> GeckoFullScreenExitButton {
        remove(from: view)
        let button = GeckoFullScreenExitButton(type: .custom)
        button.webView = webView
        button.setTitle("✕", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 20, weight: .semibold)
        button.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        button.layer.cornerRadius = 20
        button.accessibilityLabel = fgLocalized("Exit Full Screen", "Quitter le plein écran")
        button.addTarget(button, action: #selector(leave), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 40),
            button.heightAnchor.constraint(equalToConstant: 40),
            button.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            button.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
        ])
        button.appear()
        return button
    }

    static func remove(from view: UIView) {
        for case let button as GeckoFullScreenExitButton in view.subviews {
            button.hideTimer?.invalidate()
            button.removeFromSuperview()
        }
    }

    func appear() {
        alpha = 1
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(timeInterval: 4, target: self, selector: #selector(fade), userInfo: nil, repeats: false)
    }

    @objc private func fade() {
        UIView.animate(withDuration: 0.3, delay: 0, options: .allowUserInteraction, animations: { self.alpha = 0 })
    }

    @objc private func leave() {
        webView?.geckoSession.exitFullScreen()
    }
}
