// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// Long press on a link or an image: Reynard's context menu actions
/// (ContextMenuCoordinator / LinkPreviewMenu, same titles) as an action sheet,
/// since iOS 12 has no UIContextMenuInteraction. No private tabs in this app.
extension BrowserViewController {
    func browserTab(_ tab: BrowserTab, showContextMenuFor element: ContextElement, at point: CGPoint) {
        guard tab === selected else { return }
        func url(_ value: String?) -> URL? {
            value.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        }
        let image = element.type == .image ? url(element.srcUri) : nil
        let link = url(element.linkUri)
        guard image != nil || link != nil else { return }
        FGBreadcrumb("tab \(tab.debugId): context menu (\(image != nil ? "image" : "link"))")

        let sheet = UIAlertController(title: (link ?? image)?.absoluteString, message: nil, preferredStyle: .actionSheet)
        if let link {
            sheet.addAction(UIAlertAction(title: fgLocalized("Open Link in New Tab", "Ouvrir le lien dans un nouvel onglet"), style: .default) { [weak self] _ in
                _ = self?.addTab(loading: link, after: tab)
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Copy Link", "Copier le lien"), style: .default) { _ in
                UIPasteboard.general.url = link
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Share Link", "Partager le lien"), style: .default) { [weak self] _ in
                self?.share([link], from: tab, at: point)
            })
        }
        if let image {
            sheet.addAction(UIAlertAction(title: fgLocalized("Open Image in New Tab", "Ouvrir l'image dans un nouvel onglet"), style: .default) { [weak self] _ in
                _ = self?.addTab(loading: image, after: tab)
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Save to Photos", "Enregistrer dans Photos"), style: .default) { _ in
                Self.fetchImage(image) { UIImageWriteToSavedPhotosAlbum($0, nil, nil, nil) }
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Copy Image", "Copier l'image"), style: .default) { _ in
                Self.fetchImage(image) { UIPasteboard.general.image = $0 }
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Copy Image Address", "Copier l'adresse de l'image"), style: .default) { _ in
                UIPasteboard.general.url = image
            })
            sheet.addAction(UIAlertAction(title: fgLocalized("Share Image", "Partager l'image"), style: .default) { [weak self] _ in
                Self.fetchImage(image) { self?.share([$0], from: tab, at: point) }
            })
        }
        sheet.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = tab
        sheet.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
        present(sheet, animated: true)
    }

    func browserTab(_ tab: BrowserTab, download response: WebResponse) {
        FireGeckoDownloads.shared.start(response, from: presenter(for: tab) ?? self)
    }

    private func share(_ items: [Any], from tab: BrowserTab, at point: CGPoint) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = tab
        sheet.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
        present(sheet, animated: true)
    }

    /// The image's data (iOS 12: completion-handler URLSession, no async API).
    private static func fetchImage(_ url: URL, then use: @escaping @MainActor (UIImage) -> Void) {
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { use(image) } }
        }.resume()
    }
}
