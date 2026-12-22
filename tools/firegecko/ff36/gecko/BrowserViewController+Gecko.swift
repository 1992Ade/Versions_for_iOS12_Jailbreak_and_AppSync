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

    func geckoWebView(_ webView: GeckoWebView, contextMenuFor element: ContextElement, at point: CGPoint) {
        guard let link = element.linkUri.flatMap(URL.init(string:)), let tab = tabManager[webView] else { return }
        let alert = UIAlertController(title: link.absoluteString, message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: Strings.ContextMenuOpenInNewTab, style: .default) { [weak self] _ in
            self?.tabManager.addTab(URLRequest(url: link), afterTab: tab, isPrivate: tab.isPrivate)
        })
        if !tab.isPrivate {
            alert.addAction(UIAlertAction(title: Strings.ContextMenuOpenInNewPrivateTab, style: .default) { [weak self] _ in
                self?.tabManager.addTab(URLRequest(url: link), afterTab: tab, isPrivate: true)
            })
        }
        alert.addAction(UIAlertAction(title: Strings.ContextMenuCopyLink, style: .default) { _ in
            UIPasteboard.general.url = link
        })
        alert.addAction(UIAlertAction(title: Strings.CancelString, style: .cancel))
        alert.popoverPresentationController?.sourceView = webView
        alert.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
        present(alert, animated: true)
    }

    func geckoWebView(_ webView: GeckoWebView, didReceiveDownload response: WebResponse) {
        // Downloads go to Firefox 36's download queue in a later step; for
        // now, the file can be opened with another app.
        GeckoDiagnostics.log("download", String(response.uri.prefix(160)))
        guard let url = URL(string: response.uri) else { return }
        let alert = UIAlertController(title: url.lastPathComponent, message: url.host, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: fgLocalized("Open in Safari", "Ouvrir dans Safari"), style: .default) { _ in
            UIApplication.shared.open(url, options: [:])
        })
        alert.addAction(UIAlertAction(title: Strings.CancelString, style: .cancel))
        present(alert, animated: true)
    }
}
