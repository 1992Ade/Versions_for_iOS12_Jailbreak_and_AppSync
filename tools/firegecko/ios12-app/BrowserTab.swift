// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// What a tab tells the browser (or a web app).
@MainActor
protocol BrowserTabDelegate: AnyObject {
    /// URL, title, loading state or back/forward changed.
    func browserTabDidChange(_ tab: BrowserTab)
    func browserTab(_ tab: BrowserTab, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool
    /// A page opened a new window (target=_blank, window.open).
    func browserTab(_ tab: BrowserTab, createTabFor url: URL, background: Bool) -> BrowserTab?
    func browserTabDidClose(_ tab: BrowserTab)
    /// The view controller that shows prompts and questions for this tab.
    func presenter(for tab: BrowserTab) -> UIViewController?
    /// A long press on a link or an image.
    func browserTab(_ tab: BrowserTab, showContextMenuFor element: ContextElement, at point: CGPoint)
    /// A response Gecko doesn't show (a download): its body must be read or closed.
    func browserTab(_ tab: BrowserTab, download response: WebResponse)
}

/// What a web app does with the same events: downloads are saved as in the
/// browser; long presses show nothing yet (no tabs to open a link in).
extension BrowserTabDelegate {
    func browserTab(_ tab: BrowserTab, showContextMenuFor element: ContextElement, at point: CGPoint) {}

    func browserTab(_ tab: BrowserTab, download response: WebResponse) {
        guard let presenter = presenter(for: tab) else {
            response.body?.close()
            return
        }
        FireGeckoDownloads.shared.start(response, from: presenter)
    }
}

/// One Gecko page: the iOS 12 counterpart of the iOS 15 version's
/// GeckoWebView, with the same navigation rules (identity applied before the
/// request, new windows opened at once and loaded when Gecko doesn't, links
/// to other apps, pull to refresh, edge swipe back and forward).
final class BrowserTab: UIView {
    let session: GeckoSession
    private let geckoView = GeckoView(frame: .zero)
    private var pullToRefresh: GeckoPullToRefresh?
    private var keyboardAvoidance: GeckoKeyboardAvoidance?
    private var handler: BrowserTabEventHandler?
    private lazy var prompts = PromptPresenter(presenter: { [weak self] in
        guard let self else { return nil }
        return self.delegate?.presenter(for: self)
    })
    private var pendingWindowId: String?
    /// Short id of this tab in the crash catcher's steps.
    private(set) lazy var debugId = String(UInt(bitPattern: ObjectIdentifier(self).hashValue) & 0xFFFF, radix: 16)
    private(set) var isPopup = false
    weak var delegate: BrowserTabDelegate?

    private(set) var url: URL?
    /// The page asked for while Gecko hasn't reported its location yet: kept
    /// so a tab saved or unloaded during that time doesn't lose its address.
    private(set) var requestedURL: URL?
    var currentOrRequestedURL: URL? { url ?? requestedURL }
    private(set) var title: String?
    private(set) var isLoading = false
    private(set) var progress: Double = 0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var webAppManifest: [String: Any]?
    /// Desktop site requested for this tab.
    var prefersDesktopSite = false
    /// A picture of the page for the tab list.
    var thumbnail: UIImage?

    private var gestures: [UIScreenEdgePanGestureRecognizer] = []
    private lazy var swipeIndicator = SwipeIndicator()

    /// `contextId` / `displayMode`: a web app's own storage and the
    /// `standalone` display mode; nil / browser for browser tabs.
    init(contextId: String? = nil, displayMode: GeckoDisplayMode = .browser, isPrivate: Bool = false) {
        let base = GeckoSessionSettings.default
        session = GeckoSession(
            settings: GeckoSessionSettings(
                websiteMode: base.websiteMode,
                pageZoom: base.pageZoom,
                language: base.language,
                contextId: contextId,
                displayMode: displayMode
            ),
            isPrivateMode: isPrivate
        )
        super.init(frame: .zero)
        backgroundColor = .white
        geckoView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(geckoView)
        NSLayoutConstraint.activate([
            geckoView.topAnchor.constraint(equalTo: topAnchor),
            geckoView.leadingAnchor.constraint(equalTo: leadingAnchor),
            geckoView.bottomAnchor.constraint(equalTo: bottomAnchor),
            geckoView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        keyboardAvoidance = GeckoKeyboardAvoidance(geckoView: geckoView)
        pullToRefresh = GeckoPullToRefresh(geckoView: geckoView, in: self) { [weak self] in
            self?.reload()
        }
        let handler = BrowserTabEventHandler(owner: self)
        self.handler = handler
        attachDelegates()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        for edge in [UIRectEdge.left, .right] {
            let gesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
            gesture.edges = edge
            addGestureRecognizer(gesture)
            gestures.append(gesture)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Closing a session drops its delegates: set again before it reopens.
    private func attachDelegates() {
        session.navigationDelegate = handler
        session.progressDelegate = handler
        session.contentDelegate = handler
        session.promptDelegate = prompts
    }

    /// The page's process died: its Gecko window must be opened again (see
    /// GeckoWebView.restorePage).
    private var needsRestore = false
    private var recentLosses: [Date] = []
    /// The page being opened again: the new window starts on about:blank,
    /// which must not replace it.
    private var lostURL: URL?

    @objc private func applicationDidBecomeActive() {
        if needsRestore, window != nil { restorePage() }
    }

    private func restorePage() {
        guard needsRestore, UIApplication.shared.applicationState != .background,
              let url = lostURL ?? currentOrRequestedURL else { return }
        needsRestore = false
        lostURL = url
        session.close()
        openSessionIfNeeded()
        session.setActive(window != nil)
        session.setFocused(true)
        load(url)
        GeckoDiagnostics.log("restore", GeckoDiagnostics.short(url))
    }

    deinit {
        // A closed tab closes its Gecko window too (it kept running otherwise).
        nonisolated(unsafe) let session = self.session
        DispatchQueue.main.async {
            if session.isOpen() { session.close() }
        }
    }

    /// Frees the page's memory on a memory warning: the Gecko window is
    /// closed and the tab forgets its page. Returns the page's URL, which the
    /// browser loads again when the tab is shown (nil if nothing was open).
    func unload() -> URL? {
        guard session.isOpen() else { return nil }
        let url = currentOrRequestedURL
        requestedURL = nil
        FGBreadcrumb("tab \(debugId): unloaded (memory)")
        pendingWindowId = nil
        session.close()
        self.url = nil
        isLoading = false
        progress = 0
        canGoBack = false
        canGoForward = false
        return url
    }

    func openSessionIfNeeded() {
        guard !session.isOpen() else { return }
        FGBreadcrumb("tab \(debugId): preferences")
        GeckoRuntimePreferences.applyOnce()
        FGBreadcrumb("tab \(debugId): session.open")
        attachDelegates()
        session.open(windowId: pendingWindowId)
        pendingWindowId = nil
        FGBreadcrumb("tab \(debugId): attaching the session to the view")
        geckoView.session = session
        FGBreadcrumb("tab \(debugId): session ready")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        FGBreadcrumb("tab \(debugId): didMoveToWindow (window: \(window != nil))")
        if needsRestore {
            if window != nil { restorePage() }
            return
        }
        openSessionIfNeeded()
        FGBreadcrumb("tab \(debugId): setActive(\(window != nil))")
        session.setActive(window != nil)
        if window != nil {
            FGBreadcrumb("tab \(debugId): setFocused")
            session.setFocused(true)
        }
        FGBreadcrumb("tab \(debugId): didMoveToWindow done")
    }

    // MARK: - Navigation

    private func beginLoading() {
        isLoading = true
        if progress >= 1 || progress == 0 { progress = 0.05 }
        changed()
    }

    func load(_ url: URL) {
        FGBreadcrumb("tab \(debugId): load \(url.host ?? url.scheme ?? "?")")
        requestedURL = url
        openSessionIfNeeded()
        beginLoading()
        applyWebsiteMode(for: url)
        session.load(url.absoluteString)
    }

    func reload() {
        if needsRestore { return restorePage() }
        beginLoading()
        applyWebsiteMode(for: url)
        session.reload()
    }

    func stopLoading() {
        session.stop()
    }

    func goBack() {
        guard canGoBack else { return }
        beginLoading()
        session.goBack()
    }

    func goForward() {
        guard canGoForward else { return }
        beginLoading()
        session.goForward()
    }

    /// Switches between the mobile and desktop site, and reloads.
    func setDesktopSite(_ desktop: Bool) {
        prefersDesktopSite = desktop
        applyWebsiteMode(for: url)
        reload()
    }

    func takeThumbnail() {
        guard session.isOpen(), window != nil else { return }
        session.snapshot(scale: 0.5) { [weak self] image in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.thumbnail = image }
            }
        }
    }

    /// Before the request of a link (see GeckoWebView.prepareIdentity).
    fileprivate func prepareIdentity(for url: URL) { applyWebsiteMode(for: url) }

    fileprivate func applyWebsiteMode(for url: URL?) {
        guard let url, ["http", "https", "moz-extension"].contains(url.scheme?.lowercased() ?? "") else { return }
        let mode = GeckoWebsiteMode.setting(for: url, desktop: prefersDesktopSite)
        let current = session.settings
        GeckoRuntimePreferences.matchIdentity(desktop: prefersDesktopSite)
        guard current.websiteMode != mode else { return }
        GeckoDiagnostics.log("identity", "\(url.host ?? "?") → \(mode.userAgentOverride ?? "default UA")")
        session.updateSettings(GeckoSessionSettings(
            websiteMode: mode,
            pageZoom: current.pageZoom,
            language: current.language,
            contextId: current.contextId,
            displayMode: current.displayMode
        ))
    }

    private func changed() {
        delegate?.browserTabDidChange(self)
    }

    // MARK: - Edge swipe back / forward

    @objc private func handleEdgeSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
        let isBack = gesture.edges == .left
        guard isBack ? canGoBack : canGoForward else { return }
        let distance = abs(gesture.translation(in: self).x)
        let threshold = min(bounds.width * 0.3, 120)
        switch gesture.state {
        case .began:
            swipeIndicator.attach(to: self, isBack: isBack)
        case .changed:
            swipeIndicator.update(progress: distance / threshold)
        case .ended:
            let velocity = abs(gesture.velocity(in: self).x)
            if distance >= threshold || (distance > threshold / 3 && velocity > 800) {
                isBack ? goBack() : goForward()
            }
            swipeIndicator.finish()
        default:
            swipeIndicator.finish()
        }
    }

    // MARK: - Events

    fileprivate func onLocationChange(_ string: String?) {
        guard let string, let newURL = URL(string: string) else { return }
        if lostURL != nil {
            if string == "about:blank" { return }
            lostURL = nil
        }
        if isPopup, url?.absoluteString != string { GeckoDiagnostics.log("popup", "location \(string.prefix(160))") }
        url = newURL
        requestedURL = nil
        changed()
    }

    fileprivate func onPageStart(_ string: String) {
        FGBreadcrumb("tab \(debugId): page start \(URL(string: string)?.host ?? String(string.prefix(12)))")
        webAppManifest = nil
        isLoading = true
        progress = 0.1
        // Navigations Gecko doesn't ask about still get the site's identity.
        if let url = URL(string: string) { applyWebsiteMode(for: url) }
        if isPopup { GeckoDiagnostics.log("popup", "start \(string.prefix(160))") }
        changed()
    }

    fileprivate func onPageStop(_ success: Bool) {
        FGBreadcrumb("tab \(debugId): page stop (\(success ? "ok" : "failed"))")
        progress = 1
        isLoading = false
        changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { self?.takeThumbnail() }
        }
    }

    fileprivate func onProgress(_ percent: Int) {
        progress = Double(percent) / 100
        changed()
    }

    fileprivate func onTitle(_ newTitle: String) {
        title = newTitle
        changed()
    }

    fileprivate func onCanGoBack(_ value: Bool) {
        canGoBack = value
        changed()
    }

    fileprivate func onCanGoForward(_ value: Bool) {
        canGoForward = value
        changed()
    }

    fileprivate func onManifest(_ manifest: [String: Any]?) {
        webAppManifest = manifest
    }

    fileprivate func decidePolicy(for request: LoadRequest) async -> AllowOrDeny {
        guard let url = URL(string: request.uri), let delegate else { return .allow }
        let allowed = await delegate.browserTab(
            self, decidePolicyFor: url, isUserGesture: request.hasUserGesture, opensNewWindow: request.target != .current
        )
        GeckoDiagnostics.log("load", "\(GeckoDiagnostics.short(url)) target=\(request.target) gesture=\(request.hasUserGesture) popup=\(isPopup) → \(allowed ? "allow" : "deny")")
        if allowed, request.target != .current { lastLinkToNewTab = (url.absoluteString, Date()) }
        // A new window whose first navigation went to another app (tg://…):
        // close it instead of leaving an empty tab, as Safari does.
        if !allowed, isPopup, request.target == .current,
           !["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           self.url == nil || self.url?.absoluteString == "about:blank" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.url == nil || self.url?.absoluteString == "about:blank" else { return }
                    self.delegate?.browserTabDidClose(self)
                }
            }
        }
        if allowed, request.target == .current, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            beginLoading()
            // Before the load is allowed, so the request carries the right user agent.
            applyWebsiteMode(for: url)
        }
        return allowed ? .allow : .deny
    }

    /// A link the page opened with target=_blank, just allowed: Gecko opens
    /// the new window but, on iOS, never loads the link in it.
    private var lastLinkToNewTab: (uri: String, time: Date)?

    fileprivate func newWindow(uri: String, windowId: String, target: LoadRequestTarget) -> GeckoSession? {
        GeckoDiagnostics.log("newWindow", "\(uri.isEmpty ? "(empty)" : String(uri.prefix(160))) target=\(target)")
        // window.open() without an address: the page sets the location itself.
        guard let url = uri.isEmpty ? URL(string: "about:blank") : URL(string: uri) else { return nil }
        let scheme = url.scheme?.lowercased() ?? ""
        // A new window straight to another app: ask, without an empty tab.
        if !scheme.isEmpty, !["http", "https", "about", "data", "blob", "javascript", "file"].contains(scheme) {
            if let delegate {
                Task { @MainActor in
                    _ = await delegate.browserTab(self, decidePolicyFor: url, isUserGesture: true, opensNewWindow: false)
                }
            }
            return nil
        }
        guard let child = delegate?.browserTab(self, createTabFor: url, background: target == .background) else { return nil }
        child.isPopup = true
        child.pendingWindowId = windowId
        child.prefersDesktopSite = prefersDesktopSite
        // The pop-up's identity before its window opens.
        child.applyWebsiteMode(for: url)
        // The opener waits for the new window: open it now.
        child.openSessionIfNeeded()
        // A new tab whose page never started: load it ourselves, at once for a
        // target=_blank link, after 4 s for anything else.
        let isLinkToNewTab = lastLinkToNewTab.map { $0.uri == url.absoluteString && Date().timeIntervalSince($0.time) < 2 } ?? false
        lastLinkToNewTab = nil
        if ["http", "https"].contains(scheme) {
            DispatchQueue.main.asyncAfter(deadline: .now() + (isLinkToNewTab ? 0.3 : 4)) { [weak child] in
                MainActor.assumeIsolated {
                    guard let child, !child.isLoading,
                          child.url == nil || child.url?.absoluteString == "about:blank" else { return }
                    GeckoDiagnostics.log("popup", "never started, loading \(GeckoDiagnostics.short(url))")
                    child.load(url)
                }
            }
        }
        return child.session
    }

    fileprivate func onClose() {
        FGBreadcrumb("tab \(debugId): closed by the page")
        delegate?.browserTabDidClose(self)
    }

    fileprivate func onCrash() {
        FGBreadcrumb("tab \(debugId): content process crashed")
        GeckoDiagnostics.log("crash", GeckoDiagnostics.short(url))
        isLoading = false
        changed()
        needsRestore = true
        // A page that keeps dying: stop here, a reload still opens it again.
        recentLosses = recentLosses.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        if recentLosses.count <= 3, window != nil { restorePage() }
    }

    fileprivate func onLoadError(_ error: WebRequestError) {
        // A redirect to another app ends as an unknown protocol: ask about the app.
        if let uri = error.uri, let target = URL(string: uri),
           let scheme = target.scheme?.lowercased(), !BrowserTabEventHandler.browserSchemes.contains(scheme) {
            Task { @MainActor in
                _ = await self.delegate?.browserTab(self, decidePolicyFor: target, isUserGesture: true, opensNewWindow: false)
            }
        }
    }
}

private final class BrowserTabEventHandler: NavigationDelegate, ProgressDelegate, ContentDelegate {
    weak var owner: BrowserTab?

    init(owner: BrowserTab) {
        self.owner = owner
    }

    private func onMain(_ body: @MainActor (BrowserTab) -> Void) {
        MainActor.assumeIsolated {
            guard let owner else { return }
            body(owner)
        }
    }

    static let browserSchemes: Set<String> = [
        "", "http", "https", "about", "data", "blob", "javascript", "file", "view-source",
        "moz-extension", "resource", "chrome", "moz-icon",
    ]

    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        onMain { $0.onLocationChange(url) }
    }

    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        onMain { $0.onCanGoBack(canGoBack) }
    }

    func onCanGoForward(session: GeckoSession, canGoForward: Bool) {
        onMain { $0.onCanGoForward(canGoForward) }
    }

    func onLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        guard let owner = await MainActor.run(body: { [weak self] in self?.owner }) else { return .allow }
        return await owner.decidePolicy(for: request)
    }

    /// Links to other apps (tg://, intent://…) arrive here before Gecko tries them.
    func onPreNavigation(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        let scheme = URL(string: request.uri)?.scheme?.lowercased() ?? ""
        // Asked for the page itself only, before its request leaves.
        if scheme == "http" || scheme == "https", let url = URL(string: request.uri) {
            await MainActor.run { [weak self] in self?.owner?.prepareIdentity(for: url) }
            return .allow
        }
        guard !Self.browserSchemes.contains(scheme) else { return .allow }
        guard let owner = await MainActor.run(body: { [weak self] in self?.owner }) else { return .allow }
        return await owner.decidePolicy(for: request)
    }

    /// Apps opened from a hidden iframe (`<iframe src="tg://…">`).
    func onSubframeLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        let scheme = URL(string: request.uri)?.scheme?.lowercased() ?? ""
        let frameText = String(request.uri.prefix(160))
        await MainActor.run { GeckoDiagnostics.log("subframe", frameText) }
        guard !Self.browserSchemes.contains(scheme) else { return .allow }
        guard let owner = await MainActor.run(body: { [weak self] in self?.owner }) else { return .deny }
        _ = await owner.decidePolicy(for: request)
        return .deny
    }

    func onLoadError(session: GeckoSession, error: WebRequestError) -> String? {
        let errorText = "\(error.uri?.prefix(160) ?? "?") \(error)"
        onMain { owner in
            GeckoDiagnostics.log("loadError", errorText)
            owner.onLoadError(error)
        }
        return nil
    }

    func onNewSession(session: GeckoSession, uri: String, windowId: String,
                      target: LoadRequestTarget) async -> GeckoSession? {
        await MainActor.run { [weak self] in self?.owner?.newWindow(uri: uri, windowId: windowId, target: target) }
    }

    func onPageStart(session: GeckoSession, url: String) {
        onMain { $0.onPageStart(url) }
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        onMain { $0.onPageStop(success) }
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        onMain { $0.onProgress(progress) }
    }

    func onTitleChange(session: GeckoSession, title: String) {
        onMain { $0.onTitle(title) }
    }

    func onCloseRequest(session: GeckoSession) {
        onMain { $0.onClose() }
    }

    func onCrash(session: GeckoSession) {
        onMain { $0.onCrash() }
    }

    func onKill(session: GeckoSession) {
        onMain { $0.onCrash() }
    }

    func onWebAppManifest(session: GeckoSession, manifest: Any) {
        onMain { $0.onManifest(manifest as? [String: Any]) }
    }

    func onContextMenu(session: GeckoSession, screenX: Int, screenY: Int, element: ContextElement) {
        onMain { tab in
            tab.delegate?.browserTab(tab, showContextMenuFor: element, at: CGPoint(x: screenX, y: screenY))
        }
    }

    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        onMain { tab in
            FGBreadcrumb("tab \(tab.debugId): download \(URL(string: response.uri)?.host ?? "?")")
            guard let delegate = tab.delegate else {
                response.body?.close()
                return
            }
            delegate.browserTab(tab, download: response)
        }
    }
}

/// Arrow that slides in from the screen edge while swiping back or forward.
private final class SwipeIndicator: UIImageView {
    private var isBack = true
    private var didReachThreshold = false
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    init() {
        super.init(image: UIImage.fireGeckoGradientSymbol("chevron.backward.circle.fill", pointSize: 34, edgeAt: .leading))
        alpha = 0
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach(to view: UIView, isBack: Bool) {
        self.isBack = isBack
        didReachThreshold = false
        transform = isBack ? .identity : CGAffineTransform(scaleX: -1, y: 1)
        sizeToFit()
        view.addSubview(self)
        center = CGPoint(x: isBack ? -bounds.width / 2 : view.bounds.width + bounds.width / 2, y: view.bounds.midY)
        feedback.prepare()
    }

    func update(progress: CGFloat) {
        guard let view = superview else { return }
        let clamped = min(max(progress, 0), 1)
        let offset = (bounds.width + 16) * clamped
        center.x = isBack ? -bounds.width / 2 + offset : view.bounds.width + bounds.width / 2 - offset
        alpha = 0.3 + 0.7 * clamped
        if clamped >= 1, !didReachThreshold {
            didReachThreshold = true
            feedback.impactOccurred()
        } else if clamped < 1 {
            didReachThreshold = false
        }
    }

    func finish() {
        UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }, completion: { _ in self.removeFromSuperview() })
    }
}
