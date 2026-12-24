// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import MobileCoreServices
import UIKit

/// Files that Gecko hands over instead of showing them (attachments, unknown
/// types). Reynard's DownloadsCoordinator / DownloadManager reduced to the
/// iOS 12 app: ask (unless Gecko says not to), copy the response's stream into
/// /var/mobile/Documents/FireGecko/Downloads (the app has no container on
/// iOS 12, so Files can't see its own folder; Filza can), then offer the file
/// in the share sheet. Without this, Gecko's download never got its data read
/// and its progress bar stopped.
@MainActor
final class FireGeckoDownloads {
    static let shared = FireGeckoDownloads()

    /// Unsandboxed: a folder Filza shows at once; otherwise Documents/Downloads.
    static var directory: URL {
        let shared = URL(fileURLWithPath: "/var/mobile/Documents/FireGecko/Downloads", isDirectory: true)
        if (try? FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)) != nil,
           FileManager.default.isWritableFile(atPath: shared.path) {
            return shared
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        return documents
    }

    func start(_ response: WebResponse, from presenter: UIViewController) {
        guard let source = URL(string: response.uri) else {
            response.body?.close()
            return
        }
        let name = Self.fileName(for: response, source: source)
        GeckoDiagnostics.log("downloads", "request \(GeckoDiagnostics.short(source)) → \(name)")
        guard !response.skipConfirmation else {
            download(response, name: name, from: presenter)
            return
        }
        var message = name
        if let length = response.contentLength {
            message += "\n" + ByteCountFormatter.string(fromByteCount: length, countStyle: .file)
        }
        let alert = UIAlertController(title: fgLocalized("Download this file?", "Télécharger ce fichier ?"),
                                      message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel) { _ in
            response.body?.close()
        })
        alert.addAction(UIAlertAction(title: fgLocalized("Download", "Télécharger"), style: .default) { [weak self, weak presenter] _ in
            guard let self, let presenter else {
                response.body?.close()
                return
            }
            self.download(response, name: name, from: presenter)
        })
        presenter.present(alert, animated: true)
    }

    // MARK: - Copy

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }
            return cancelled
        }
        func cancel() {
            lock.lock(); cancelled = true; lock.unlock()
        }
    }

    private func download(_ response: WebResponse, name: String, from presenter: UIViewController) {
        let destination = Self.uniqueURL(in: Self.directory, name: name)
        let total = response.contentLength
        let state = State()
        let progress = UIAlertController(title: fgLocalized("Downloading…", "Téléchargement…"),
                                         message: name, preferredStyle: .alert)
        progress.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel) { _ in
            state.cancel()
        })
        presenter.present(progress, animated: true)
        FGBreadcrumb("download: \(name)")

        nonisolated(unsafe) let input = response.body ?? InputStream(data: Data())
        DispatchQueue.global(qos: .userInitiated).async {
            var written: Int64 = 0
            var lastShown: Int64 = 0
            var succeeded = false
            if let output = OutputStream(url: destination, append: false) {
                input.open()
                output.open()
                var buffer = [UInt8](repeating: 0, count: 32 * 1024)
                succeeded = true
                while !state.isCancelled {
                    let count = input.read(&buffer, maxLength: buffer.count)
                    if count < 0 { succeeded = false; break }
                    if count == 0 { break }
                    guard output.write(buffer, maxLength: count) == count else { succeeded = false; break }
                    written += Int64(count)
                    if written - lastShown >= 256 * 1024 {
                        lastShown = written
                        let text = Self.progressText(name: name, written: written, total: total)
                        DispatchQueue.main.async { MainActor.assumeIsolated { progress.message = text } }
                    }
                }
                input.close()
                output.close()
            } else {
                input.close()
            }
            let cancelled = state.isCancelled
            let complete = succeeded && !cancelled && (total == nil || written >= total!)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if !complete { try? FileManager.default.removeItem(at: destination) }
                GeckoDiagnostics.log("downloads", "\(name): \(complete ? "done" : cancelled ? "cancelled" : "failed") (\(written) bytes)")
                FGBreadcrumb("download: \(complete ? "done" : cancelled ? "cancelled" : "failed") (\(written) bytes)")
                progress.dismiss(animated: true) {
                    if complete {
                        Self.announce(destination, from: presenter)
                    } else if !cancelled {
                        let failure = UIAlertController(title: fgLocalized("Download failed", "Échec du téléchargement"),
                                                        message: name, preferredStyle: .alert)
                        failure.addAction(UIAlertAction(title: "OK", style: .default))
                        presenter.present(failure, animated: true)
                    }
                }
            } }
        }
    }

    /// Saved: say where, with sharing on offer (not opened by itself, which
    /// looked like a question of where to save the file).
    private static func announce(_ file: URL, from presenter: UIViewController) {
        let folder = file.deletingLastPathComponent().path
        let alert = UIAlertController(title: fgLocalized("Downloaded", "Téléchargé"),
                                      message: file.lastPathComponent + "\n" + fgLocalized("Saved in ", "Enregistré dans ") + folder,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: fgLocalized("Share…", "Partager…"), style: .default) { _ in
            share(file, from: presenter)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        presenter.present(alert, animated: true)
    }

    private static func share(_ file: URL, from presenter: UIViewController) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = presenter.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                                 y: presenter.view.bounds.maxY, width: 0, height: 0)
        presenter.present(sheet, animated: true)
    }

    nonisolated private static func progressText(name: String, written: Int64, total: Int64?) -> String {
        let done = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
        guard let total, total > 0 else { return "\(name)\n\(done)" }
        let percent = Int(Double(written) / Double(total) * 100)
        return "\(name)\n\(percent) % (\(done) / \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file)))"
    }

    // MARK: - File name

    private static func fileName(for response: WebResponse, source: URL) -> String {
        var name = response.suggestedFileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty {
            name = source.lastPathComponent.removingPercentEncoding ?? source.lastPathComponent
        }
        name = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        if name.isEmpty || name == "_" { name = "download" }
        if (name as NSString).pathExtension.isEmpty, let mime = response.mimeType,
           let uti = UTTypeCreatePreferredIdentifierForTag(kUTTagClassMIMEType, mime as CFString, nil)?.takeRetainedValue(),
           let ext = UTTypeCopyPreferredTagWithClass(uti, kUTTagClassFilenameExtension)?.takeRetainedValue() {
            name += "." + (ext as String)
        }
        return name
    }

    private static func uniqueURL(in directory: URL, name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)")
            index += 1
        }
        return candidate
    }
}
