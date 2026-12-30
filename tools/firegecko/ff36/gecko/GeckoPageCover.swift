// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

/// Keeps the previous page on screen until the next one has something to show.
///
/// Gecko's view is transparent. Between two pages it draws nothing (the
/// window behind it, black, shows through) or an empty white document: a
/// flash, which on an iPhone 5s can last seconds. Safari keeps the old page
/// meanwhile, so does this: a picture of it waits behind Gecko's view from the
/// start of the load, comes to the front when the new page takes over, and
/// goes away with that page's first text or image.
@MainActor
final class GeckoPageCover {
    private static let longest: TimeInterval = 4

    private weak var container: UIView?
    private weak var page: UIView?
    private var view: UIView?
    /// The page on screen has drawn something worth keeping.
    private var hasPainted = false
    private var commit: (host: String, time: Date)?
    private var generation = 0

    init(page: UIView, in container: UIView) {
        self.page = page
        self.container = container
    }

    /// A page starts loading: `picture` false when what is on screen isn't a
    /// page (home, a new tab), then the cover is plain.
    func pageStarted(picture: Bool) {
        // Covering already (a redirect, a second link): keep the first picture.
        guard commit == nil else { return }
        view?.removeFromSuperview()
        view = nil
        guard let container, let page, container.window != nil, !container.bounds.isEmpty else { return }
        let cover = UIView(frame: container.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = container.backgroundColor
        cover.isUserInteractionEnabled = false
        cover.clipsToBounds = true
        if picture, hasPainted, let snapshot = page.snapshotView(afterScreenUpdates: false) {
            snapshot.frame = cover.bounds
            cover.addSubview(snapshot)
        }
        container.insertSubview(cover, belowSubview: page)
        view = cover
    }

    /// The new page replaces the old one, which Gecko stops drawing.
    func pageCommitted(host: String) {
        guard let view, let page, commit == nil else { return }
        hasPainted = false
        commit = (host, Date())
        container?.insertSubview(view, aboveSubview: page)
        generation += 1
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longest) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == current, self.commit != nil else { return }
                self.finish("nothing drawn")
            }
        }
    }

    func pagePainted() {
        hasPainted = true
        finish("drawn")
    }

    /// The load ended (also without anything drawn), or the page crashed.
    func pageStopped() {
        finish("stopped")
    }

    /// The page's process died: nothing on screen is worth keeping.
    func pageLost() {
        finish("crashed")
        hasPainted = false
        view?.removeFromSuperview()
        view = nil
    }

    private func finish(_ reason: String) {
        // Not committed yet: the old page is still there, the new one is coming.
        guard let commit else { return }
        let milliseconds = Int(Date().timeIntervalSince(commit.time) * 1000)
        if milliseconds >= 500 { GeckoDiagnostics.log("paint", "\(commit.host): \(reason) after \(milliseconds) ms") }
        self.commit = nil
        generation += 1
        guard let view else { return }
        self.view = nil
        // Gecko says so as it paints; the picture reaches the screen a moment later.
        UIView.animate(withDuration: 0.12, delay: 0.05, options: [], animations: { view.alpha = 0 },
                       completion: { _ in view.removeFromSuperview() })
    }
}
